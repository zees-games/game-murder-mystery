extends "mm_net_bridge_events.gd"

## Joins an [MmGame] to a [GSNetManager]: the netcode seam, and the only file here that names both. The map crosses
## once in `MAP`; per tick only who is alive and what is in a hand ([MmPlayerNet]); no message carries anybody's role
## but its owner's (docs/design.md). The world ticks once per tick, in the first behaviour through ([method ensure_game_ticked]).


func _exit_tree() -> void:
	# The link and the runtime hold each other through broadcast; left, both outlive the process's exit.
	if profile_link != null:
		profile_link.release()
		profile_link = null


## [param p_game] and [param p_net], in the shape [GSGameNetcode] calls it.
func attach(p_game: Object, p_net: GSNetManager) -> GSResult:
	var world := p_game as MmGame

	if world == null or p_net == null:
		return GSResult.fail(GSError.CODE_INVALID, "A bridge needs a world and a manager.")

	if world.authoritative != p_net.is_server:
		return GSResult.fail(
			GSError.CODE_STATE,
			"The world and the manager disagree about who is authoritative.",
			"world=%s net.is_server=%s" % [world.authoritative, p_net.is_server]
		)

	game = world
	net = p_net
	# Where the other hulls stood on a mover's screen (mp_solidplayers_unlag): the game and the predicted step both ask it.
	game.hull_view = MmHullView.new(game, net, _behaviours)

	_entities = Node.new()
	_entities.name = "Entities"
	add_child(_entities)

	net.send_fn = _send

	var event := net.messages.register(
		MmEvent.NAME, MmEvent,
		GSNetMessage.Delivery.RELIABLE, GSNetMessage.Direction.TO_CLIENT
	)

	if not event.ok:
		return event

	var request := net.messages.register(
		MmRequest.NAME, MmRequest,
		GSNetMessage.Delivery.RELIABLE, GSNetMessage.Direction.TO_SERVER
	)

	if not request.ok:
		return request

	net.messages.on(MmEvent.NAME, _on_event)
	net.messages.on(MmRequest.NAME, _on_request)

	# Edited profiles reach every client, so a remote admin's panel shows what the server holds; edits themselves go through the remote workbench.
	profile_link = GSNetProfileLink.attach(net, world.ensure_runtime())

	# Both ends. The server's tick is `server_tick` and the client's is `client_tick`, which
	# simulates what it predicts and leaves the rest to interpolation. A world still running
	# its own `_physics_process` would move every player twice.
	game.external_tick = true

	# The old map's toys: the server's leave the registry before their nodes go; a client's
	# mirrors stay registered without them, and are handed the new map's when it is built.
	if net.is_server:
		game.world_clearing.connect(_release_toys)
	else:
		game.world_clearing.connect(_unpair_toys)
		game.world_rebuilt.connect(_pair_pending_toys)

	if net.is_server:
		_connect_server_signals()

	return GSResult.success(true)


func _connect_server_signals() -> void:
	game.player_added.connect(_on_player_added)
	game.player_removed.connect(_on_player_removed)
	game.world_rebuilt.connect(_on_world_rebuilt)
	game.round_began.connect(_on_round_began)
	game.round_over.connect(_on_round_over)
	game.phase_changed.connect(_on_phase_changed)
	game.player_died.connect(_on_player_died)
	game.side_changed.connect(func(id: StringName, side: int) -> void:
		_broadcast(MmEvents.Kind.TEAM, MmEvents.write_team(session_of(id), public_side(side)))
	)
	game.role_drawn.connect(func(id: StringName, _side: int, _gun: bool) -> void:
		_tell_role(session_of(id)))
	game.shot.connect(func(by: StringName, from: Vector3, to: Vector3, hit: StringName) -> void:
		_broadcast(MmEvents.Kind.SHOT, MmEvents.write_shot(session_of(by), from, to, hit != &"")))
	game.gun_dropped.connect(func(drop_id: int, at: Vector3) -> void:
		_broadcast(MmEvents.Kind.GUN, MmEvents.write_gun(drop_id, true, at)))
	game.gun_taken.connect(func(drop_id: int, _by: StringName) -> void:
		_broadcast(MmEvents.Kind.GUN, MmEvents.write_gun(drop_id, false, Vector3.ZERO)))
	game.door_used.connect(func(index: int, open: bool, flip: bool, tick: int, _by: StringName) -> void:
		_broadcast(MmEvents.Kind.DOOR, MmEvents.write_door(index, open, flip, tick)))
	# To the one who asked, never broadcast: a refusal is that person's business.
	game.refused.connect(func(id: StringName, why: String) -> void:
		var peer_id := peer_for_player(session_of(id))
		if peer_id > 0:
			notice(peer_id, why))
	if game.spectate != null:
		game.spectate.view_changed.connect(_on_spectate_changed)


## Opens the link under [param parent], whose NAME is half the RPC routing: a [GSServer] on one end and a
## [GSClientLink] on the other, both called `Server`, with this node under each. A link opened anywhere else is
## addressed by a path the other end does not have, and every message lands nowhere with no error.
func open_link(parent: Node) -> void:
	if parent == null or link != null:
		return

	link = MmNetLink.attached_to(parent, self, net != null and net.is_server)
	# Not parent.add_child: the link must sit under `Server` (RPCs route by path) yet die with this bridge. A bare
	# add_child left a second link after every module reload and RPCs to real clients were lost silently. GSGameLink
	# frees it with the bridge, and without remove_child, which errors while the server tree tears down.
	GSGameLink.attach(link, parent, self, MmNetLink.NODE_NAME)


func _on_player_added(id: StringName) -> void:
	if net == null or not net.is_server:
		return

	var session_id := session_of(id)

	if _behaviours.has(session_id):
		return

	# [b]Every id on the wire is `u<session>`, and anything else parses back to zero.[/b] A player called `bot` would
	# replicate under session 0, gs-net's broadcast address, and a second would replace the first in this table.
	# Refused with a line rather than accepted quietly: otherwise one stand-in plays and the other stands still for ever.
	if player_key(session_id) != id:
		GSLog.warn(CHANNEL, "a player whose id is not a session key is not replicated", {
			"id": String(id), "hint": "use add_bot() or MmNetBridge.player_key()",
		})
		return

	var player: MmPlayer = game.players.get(id)

	if player == null:
		return

	var identity := _build_entity(player, peer_for_player(session_id))
	var registered := net.registry.register(identity, 0, net.clock.tick, net.config)

	if not registered.ok:
		GSLog.warn(CHANNEL, "could not replicate a player", {"error": str(registered.error)})
		return

	# Before the JOIN, so the first thing anybody hears about this person is their face.
	if player.avatar == null and avatar_fn.is_valid():
		var avatar: Variant = avatar_fn.call(session_id)
		player.avatar = avatar as GSAvatar if avatar is GSAvatar else null

	_broadcast(MmEvents.Kind.JOIN, _join_body(session_id))
	roster_changed.emit(session_id)


func _on_player_removed(id: StringName) -> void:
	var session_id := session_of(id)

	if _behaviours.has(session_id):
		# The game removed them itself; the entity and the LEAVE are still ours.
		_release_entity(session_id)
		_broadcast(MmEvents.Kind.LEAVE, MmEvents.write_player(session_id))
		roster_changed.emit(session_id)


## A new map: the whole document, to everybody, before anything that stands on it.
func _on_world_rebuilt() -> void:
	if net == null or not net.is_server or game.map == null or game.map.doc.is_empty():
		return

	var encoded := MmMapDoc.encode(game.map.doc)

	# A map larger than one message goes in pieces: a WebSocket message past its outbound
	# buffer is never delivered, so no message is let near it, whatever the map's size.
	_map_messages = MmEvents.write_map_parts(encoded, MmMapDoc.PART_BYTES)

	if _map_messages.size() > 1:
		GSLog.info(CHANNEL, "a large map goes in pieces", {
			"map": String(game.map.id()), "bytes": encoded.size(), "pieces": _map_messages.size(),
		})

	for message in _map_messages:
		_broadcast(message[0], message[1])
	_register_toys()


func _on_round_began(number: int, _layout_id: StringName) -> void:
	_broadcast(MmEvents.Kind.ROUND, MmEvents.write_round(number, true, 0))


func _on_round_over(number: int, winner: int, why: String) -> void:
	_broadcast(MmEvents.Kind.ROUND, MmEvents.write_round(number, false, winner, why, last_killer_session()))


## The session of the round's last killer, or 0. Sent only at round end and only with the killcam on.
func last_killer_session() -> int:
	if game.config.killcam_seconds <= 0.0 or game.last_killer == &"":
		return 0
	return session_of(game.last_killer)


func _on_phase_changed(phase: int) -> void:
	_broadcast(MmEvents.Kind.PHASE, MmEvents.write_phase(phase))


func _on_player_died(player_id: StringName, by: StringName, why: StringName) -> void:
	var who: MmPlayer = game.players.get(player_id) if game != null else null
	# [b]`by` is never sent.[/b] Who killed somebody is the fact the round is about: a DEATH naming the murderer would end
	# the mystery on every client. The victim's own camera is told separately (SPECTATE carries the killer to that peer
	# alone). The way they died (stabbed, shot) is public: everybody nearby heard it.
	_broadcast(MmEvents.Kind.DEATH, MmEvents.write_death(
		session_of(player_id), 0, why,
		who.death if who != null else null
	))


## A view changed on the server. Told to its owner and nobody else. [b]To the one peer, because a camera is private[/b]:
## who somebody is watching is nobody else's business, and a stand-in, whose peer is zero, is told nothing (`_tell`
## guarantees that).
func _on_spectate_changed(key: String) -> void:
	var player_id := StringName(key)
	if game == null or game.spectate == null or game.spectate.manager == null:
		return

	var session_id := session_of(player_id)
	var peer_id := peer_for_player(session_id)

	if peer_id <= 0 or not _ready_peers.has(peer_id):
		return

	var view := game.spectate.manager.view(String(player_id))
	var target := session_of(StringName(view.target)) if view.target != "" else 0
	var killer := session_of(StringName(view.killer)) if view.killer != "" else 0

	_tell(peer_id, MmEvents.Kind.SPECTATE, MmEvents.write_spectate(
		session_id, int(view.mode), target, killer, view.death_position
	))


## One routed line to one peer. What [GSGameServices] sends through, via the link.
func send_chat(peer_id: int, wire: Dictionary) -> void:
	_tell(peer_id, MmEvents.Kind.CHAT, MmEvents.write_chat(wire))


func _on_request(message: GSNetMessage) -> void:
	var ask := message as MmRequest

	if ask == null or net == null or not net.is_server:
		return

	# [b]From the message, which gs-net stamped from the TRANSPORT.[/b] A peer id inside a
	# body is a claim; `sender_peer_id` is what the socket said, which is the only version
	# of it a server may act on.
	var peer_id := ask.sender_peer_id

	match ask.kind:
		MmEvents.Ask.READY:
			_admit(peer_id)
		MmEvents.Ask.SAY:
			var said := MmEvents.read_say(ask.reader())

			if bool(said["ok"]):
				# Emitted rather than acted on: everything about what a line means is
				# [GSChatRouter]'s, and the router is the module's.
				say_requested.emit(
					peer_id, StringName(str(said["channel"])), str(said["text"])
				)
		MmEvents.Ask.SPECTATE:
			var step := MmEvents.read_ask_spectate(ask.reader())

			if bool(step["ok"]):
				_spectate_step(peer_id, int(step["direction"]))
		MmEvents.Ask.ROAM:
			_spectate_roam(peer_id)
		MmEvents.Ask.FLASHLIGHT:
			var _switched := game.toggle_flashlight(player_key(player_for_peer(peer_id)))


## Somebody who is out asked to look at somebody else. The server's list, the server's rule. [b]A refusal goes back as a
## notice, not dropped[/b]: "this server only lets you watch your own side" answers a key that did nothing, and a key
## that silently does nothing is reported as broken.
func _spectate_step(peer_id: int, direction: int) -> void:
	var session_id := player_for_peer(peer_id)

	if session_id == 0 or game.spectate == null:
		return

	var moved: GSResult = game.spectate.step(player_key(session_id), direction)

	if not moved.ok:
		notice(peer_id, moved.error.message)


## Somebody who is out pressed the free-roam key. The mode is the server's; the refusal
## ("Free roam is off on this server") goes back as a notice, like a refused step.
func _spectate_roam(peer_id: int) -> void:
	var session_id := player_for_peer(peer_id)

	if session_id == 0 or game.spectate == null:
		return

	var toggled: GSResult = game.spectate.toggle_roam(player_key(session_id))

	if not toggled.ok:
		notice(peer_id, toggled.error.message)


## Tells everybody who somebody is now: a late profile, a wardrobe change, an operator's rename. Server only. [b]Through
## JOIN, which a client already applies to a player it has[/b]: a second message would be a second thing a joiner is told
## and a second order to arrive in. An empty [param display_name] keeps the one they have.
func refresh_player(session_id: int, display_name: String, avatar: GSAvatar) -> bool:
	if net == null or not net.is_server or game == null:
		return false

	var player: MmPlayer = game.players.get(player_key(session_id))

	if player == null or not _behaviours.has(session_id):
		return false

	if display_name != "":
		player.display_name = display_name

	player.avatar = avatar
	_broadcast(MmEvents.Kind.JOIN, _join_body(session_id))
	return true


func ask_ready() -> void:
	_ask(MmEvents.Ask.READY, PackedByteArray([0]))


## Says something. The server decides what it means and who hears it.
func ask_say(channel_id: StringName, text: String) -> void:
	if text.strip_edges() == "":
		return

	_ask(MmEvents.Ask.SAY, MmEvents.write_say(channel_id, text))


## Out, and asking to watch somebody else: +1 next, -1 previous, 0 the other camera.
func ask_spectate(direction: int) -> void:
	_ask(MmEvents.Ask.SPECTATE, MmEvents.write_ask_spectate(direction))


func ask_roam() -> void:
	_ask(MmEvents.Ask.ROAM, MmEvents.write_ask_roam())


## Switch the flashlight. The server owns on/off and answers in the player's replicated state.
func ask_flashlight() -> void:
	_ask(MmEvents.Ask.FLASHLIGHT, PackedByteArray([0]))


func send_voice(payload: PackedByteArray) -> void:
	if link != null and net != null and not net.is_server:
		link.send_voice(1, payload)


func describe() -> Dictionary:
	var out := {
		"server": net != null and net.is_server,
		"players": _behaviours.size(),
		"ready_peers": _ready_peers.size(),
		"tick": _tick,
	}

	if not (net != null and net.is_server):
		out["local_player"] = local_player_id

	if link != null:
		out["link"] = link.describe()

	return out


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray([
		"bridge     %s" % ("server" if net != null and net.is_server else "client"),
		"players    %d" % _behaviours.size(),
		"peers      %d ready" % _ready_peers.size(),
		"tick       %d" % _tick,
	])

	if link != null:
		lines.append_array(link.describe_lines())

	return lines
