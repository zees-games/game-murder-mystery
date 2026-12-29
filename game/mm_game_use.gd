extends "mm_game_world.gd"

## Doors, toys and the position trail of [code]mm_game.gd[/code]: what the use key and lag
## compensation read. Path-based base, no class_name.

## A body further than this from its last tick was put there, not walked: its trail starts again.
const TRAIL_CUT := 10.0

var _trail_ring: Object = null
var _trail_tried := false
## gs-sim's one pass over everybody a tick (`GSSimMurderTick`), made on first use.
var _native_tick: Object = null
var _native_tick_asked := false


## The flashlight config, made on first use.
func flashlight_conf() -> GSFlashlightConfig:
	if flashlight_config == null:
		flashlight_config = MmFlashlight.make_config()
		flashlight_binder = MmFlashlight.make_binder(flashlight_config)
		GSLog.result(CHANNEL, "flashlight config", flashlight_binder.load_layers())
	return flashlight_config


## A new map sets everybody's light by the map (dark ones start lit). Server side.
func _advance_flashlights() -> void:
	var all := _tick_of_all()
	if not authoritative or all == null:
		return
	var map_id := str(map_doc.get("id", ""))
	var anew := map_id != _flashlight_map
	_flashlight_map = map_id
	if all.call(&"unlit", players, anew):  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)
		all.call(&"light", players, MmFlashlight.starts_on(flashlight_conf(), map_id, map_doc))  # perf-lint: allow dynamic_call (on a new map or a new player)


## A living player in the round switches their light, whatever they are (murderer, gunner or bystander). Refused for the dead and the benched, and where the map or the config disallows it. Server side.
func toggle_flashlight(id: StringName) -> bool:
	var player: MmPlayer = players.get(id)
	var cfg := flashlight_conf()

	if player == null or not player.is_alive() or player.watching \
			or not GSFlashlightRules.allowed_on(cfg, str(map_doc.get("id", ""))):
		return false

	player.flashlight = not player.flashlight
	return true


## Everybody's hand on the doors: a use is the use key going down in front of one, then every
## door is posed for this tick. The edge is made here from the held state, as for the weapons.
func _advance_doors() -> void:
	if map == null or map.doors == null or map.doors.count() == 0:
		return

	map.doors.pose_at(_tick)


## The toy [param player] is looking at within reach, or -1. Both ends: the client asks it
## for the use prompt.
func toy_aimed(player: MmPlayer) -> int:
	if map == null or map.toys == null or player == null:
		return -1
	return map.toys.aimed(player.eye_position(), player.aim_direction(), config.toy_reach)


## Toy [param index] used by [param by]: a kick, a push, a switch, a honk. Server side.
func use_toy(index: int, by: StringName) -> bool:
	var player: MmPlayer = players.get(by)
	if map == null or map.toys == null or player == null:
		return false
	return map.toys.use(index, player.eye_position(), player.aim_direction())


## Everybody against the toys this tick, after they moved: a walk into a ball pushes it, weight
## on a see-saw tips it, and then the box's own tick (the awake cap, the lost sent home). A
## person is not a rigid body, so this is how one touches a toy at all. Server side.
func _advance_toys(delta: float) -> void:
	if map == null or map.toys == null or not authoritative:
		return
	var all := _tick_of_all()
	if all != null:
		all.call(&"toys", players, map.toys, PERSON_MASS)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)
	map.toys.advance(delta)


## The trampolines and bounce pads, for every player's movement on both ends
## ([member MmController.launcher]): `{velocity, index}` or empty.
func _launch(feet: Vector3, velocity: Vector3) -> Dictionary:
	if map == null or map.toys == null:
		return {}
	return map.toys.launch_for(feet, velocity)


## A turning roundabout under a person, for their movement on both ends
## ([member MmController.carrier]): `{offset, yaw, index}` or empty.
func _carry(feet: Vector3, delta: float, ground_id: int) -> Dictionary:
	if map == null or map.toys == null:
		return {}
	return map.toys.carry_for(feet, delta, ground_id)


## A person thrown by a toy: its count goes up, which every client hears. Server side.
func _on_bounced(index: int) -> void:
	if authoritative and map != null and map.toys != null:
		map.toys.launched(index)


## A use the server made, applied on a client.
func apply_door(index: int, open: bool, flip: bool, tick: int) -> void:
	if map != null and map.doors != null:
		map.doors.apply(index, open, flip, tick)


## The trail's gs-sim ring for this tick, or null when the script keeps it: switched off, no library, or a game's own [constant TRAIL_HOOKS].
func _trail_table() -> Object:
	if not _trail_tried:
		_trail_tried = true
		if GSSim.has(&"unlag"):
			_trail_ring = ClassDB.instantiate(GSSim.MODULES[&"unlag"])
			_trail_ring.call(&"set_history", UNLAG_HISTORY)  # perf-lint: allow dynamic_call (once, when the ring is made)
		else:
			push_error("Murder Mystery needs gs-sim's unlag module: nobody is rewound without it.")
	return _trail_ring


## gs-sim's pass over everybody (`GSSimMurderTick`), or null (said once) without the library.
func _tick_of_all() -> Object:
	if not _native_tick_asked:
		_native_tick_asked = true
		if GSSim.has(&"murder_tick"):
			_native_tick = ClassDB.instantiate(GSSim.MODULES[&"murder_tick"])
		else:
			push_error("Murder Mystery needs gs-sim's murder_tick module: weapons, pickups and falls stand still without it.")
	return _native_tick


## Every body's position for this tick, for [method unlag_position_at].
func _record_trail() -> void:
	var ring := _trail_table()
	if ring != null:
		ring.call(&"record_seated", _tick, players, TRAIL_CUT)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)


## A body that left keeps no trail.
func _forget_trail(id: StringName) -> void:
	if _trail_ring != null and players.has(id):
		_trail_ring.call(&"forget", (players[id] as MmPlayer).entity_id)  # perf-lint: allow dynamic_call (once, when somebody leaves)


## Where [param id] was at [param at] (a fractional tick), or null when the trail does not reach.
func unlag_position_at(id: StringName, at: float) -> Variant:
	if _trail_ring == null or not players.has(id):
		return null
	return _trail_ring.call(&"position_at", (players[id] as MmPlayer).entity_id, at)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a shot)


## The tick a stab or shot by [param shooter] is judged at: the present less the lag their client
## reported, capped at [member max_unlag_ms]; -1 for the present.
func unlag_tick_for(shooter: MmPlayer) -> float:
	if max_unlag_ms <= 0.0 or shooter.view_lag < 0.0:
		return -1.0

	var cap := max_unlag_ms * 0.001 * float(tick_rate)
	return float(_tick) - minf(shooter.view_lag, cap)


## Where [param other] is, for a stab or a shot being judged: where they were at [member _rewind_to]
## when that is set and the trail reaches, else where they are.
func body_position(other: MmPlayer) -> Vector3:
	if _rewind_to >= 0.0:
		var then: Variant = unlag_position_at(other.player_id, _rewind_to)

		if then != null:
			return then

	return other.controller.state.position


## The use key going down, for everybody: on a toy looked at (a ray, so only the one in the
## middle of the view), else on the nearest door in reach.
func _advance_use() -> void:
	var all := _tick_of_all()
	if all == null:
		return
	var pressed: Array = all.call(&"uses", players, MmController.HOLD)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)
	for id: StringName in pressed:
		var player: MmPlayer = players.get(id)
		if map == null or player == null:
			continue
		var toy := toy_aimed(player)
		if toy >= 0:
			var _played := use_toy(toy, id)
			continue
		if map.doors == null or map.doors.count() == 0:
			continue
		var index := map.doors.door_for(player.eye_position(), player.aim_direction())
		if index >= 0:
			var _used := use_door(index, id)


## Opens or shuts door [param index] for [param by], now, if it can be. What the use key does,
## and what a suite and a bot do directly.
func use_door(index: int, by: StringName) -> bool:
	if map == null or map.doors == null or index < 0 or index >= map.doors.count():
		return false

	if not config.doors_enabled:
		return false

	if map.doors.moving(index, _tick):
		return false

	# Nobody anywhere the panel will pass through: see MmDoors. Opening, it goes away from
	# whoever opened it.
	var from := map.doors.fraction(index, _tick)
	var to := 0.0 if map.doors.is_open(index) else 1.0
	var user := (players[by] as MmPlayer).eye_position() if players.has(by) else Vector3.INF
	var flip := map.doors.is_flipped(index)

	if to > 0.5 and user != Vector3.INF:
		flip = map.doors.flips_for(index, user)

	var all := _tick_of_all()
	if all != null and all.call(&"blocked", players, map.doors.bound_state(), index, from, to, flip):  # perf-lint: allow dynamic_call (once a used door)
		if players.has(by) and not (players[by] as MmPlayer).is_bot:
			refused.emit(by, "Somebody is in the way of the %s." % map.doors.name_of(index))
		return false
	var open := to > 0.5
	map.doors.apply(index, open, flip, _tick)
	door_used.emit(index, open, flip, _tick, by)

	if progress != null and players.has(by):
		progress.on_door(by)

	GSLog.debug(CHANNEL, "a door was used", {
		"door": map.doors.name_of(index), "open": open, "by": String(by), "tick": _tick,
	})
	return true
