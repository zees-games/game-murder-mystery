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
	game.side_changed.connect(_on_side_changed)
	game.role_drawn.connect(_on_role_drawn)
	game.shot.connect(_on_shot)
	game.gun_dropped.connect(_on_gun_dropped)
	game.gun_taken.connect(_on_gun_taken)
	game.door_used.connect(_on_door_used)
	game.refused.connect(_on_refused)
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


## The session of the round's last killer, or 0. Sent only at round end and only with the killcam on.
func last_killer_session() -> int:
	if game.config.killcam_seconds <= 0.0 or game.last_killer == &"":
		return 0
	return session_of(game.last_killer)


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
