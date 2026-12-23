extends "mm_game_world.gd"

## Doors, toys and the position trail of [code]mm_game.gd[/code]: what the use key and lag
## compensation read. Path-based base, no class_name.

const MmNative := preload("mm_native.gd")

## The lag compensation trail is kept by gs-sim's GSSimUnlagRing when its library is installed; off (cvar `mm_native_unlag`), with
## no library or with a method of [constant TRAIL_HOOKS] overridden, the script keeps it.
static var native_trail: bool = true
## Keep the script's trail beside the native one, count and log every difference, and answer with the script's.
static var trail_verify := OS.get_environment("MM_UNLAG_VERIFY") == "1"
## Ticks recorded natively, always counted, and answers that differed under [member trail_verify].
static var native_records := 0
static var trail_differ := 0

const TRAIL_HOOKS: PackedStringArray = ["_record_trail", "_record_trail_script", "unlag_position_at", "_unlag_position_at_script"]
## A body further than this from its last tick was put there, not walked: its trail starts again.
const TRAIL_CUT := 10.0

var _trail_ring: Object = null
var _trail_tried := false
## gs-sim keeps whole-number ids; 0 is nobody.
var _trail_keys: Dictionary[StringName, int] = {}
var _trail_next := 0
var _trail_ids := PackedInt64Array()
var _trail_at := PackedVector3Array()
var _trail_crouch := PackedFloat32Array()


## The flashlight config, made on first use.
func flashlight_conf() -> GSFlashlightConfig:
	if flashlight_config == null:
		flashlight_config = MmFlashlight.make_config()
		flashlight_binder = MmFlashlight.make_binder(flashlight_config)
		GSLog.result(CHANNEL, "flashlight config", flashlight_binder.load_layers())
	return flashlight_config


## A new map sets everybody's light by the map (dark ones start lit). Server side.
func _advance_flashlights() -> void:
	if not authoritative:
		return

	var cfg := flashlight_conf()
	var map_id := str(map_doc.get("id", ""))

	if map_id != _flashlight_map:
		_flashlight_map = map_id
		for p: MmPlayer in players.values():
			p.flashlight_ready = false

	for player: MmPlayer in players.values():
		if not player.flashlight_ready:
			player.flashlight_ready = true
			player.flashlight = MmFlashlight.starts_on(cfg, map_id, map_doc)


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


## This tick's walkers against the toys, one row each, kept between ticks.
var _push_feet := PackedVector3Array()
var _push_velocities := PackedVector3Array()
var _push_radii := PackedFloat64Array()
var _push_heights := PackedFloat64Array()


## The rows gathered this tick, in one native call; one by one with a gs-props that has no `push_all`.
func _push_rows(box: GSPropBodyBox) -> void:
	if box.has_method(&"push_all"): # perf-lint: allow dynamic_call one a tick; gs-props before API 15 has no push_all
		var _pushed: int = box.call(&"push_all", _push_feet, _push_velocities, _push_radii, _push_heights) # perf-lint: allow dynamic_call one a tick
		return
	for i in _push_feet.size():
		var _pushed := box.push_from(_push_feet[i], _push_velocities[i], _push_radii[i], _push_heights[i])


## Everybody against the toys this tick, after they moved: a walk into a ball pushes it, weight
## on a see-saw tips it, and then the box's own tick (the awake cap, the lost sent home). A
## person is not a rigid body, so this is how one touches a toy at all. Server side.
func _advance_toys(delta: float) -> void:
	if map == null or map.toys == null or not authoritative:
		return

	_push_feet.clear()
	_push_velocities.clear()
	_push_radii.clear()
	_push_heights.clear()
	for id: StringName in players:
		var player: MmPlayer = players[id]

		if not player.is_alive() or player.watching:
			continue

		var state := player.controller.state
		var _f := _push_feet.push_back(state.position)
		var _v := _push_velocities.push_back(state.velocity)
		var _r := _push_radii.push_back(MmPlayer.BODY_RADIUS)
		var _h := _push_heights.push_back(player.hull_height())

		if state.mode == GSFpsState.Mode.GROUND:
			var _bore := map.toys.stand_on(state.position, PERSON_MASS)

	_push_rows(map.toys)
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
	if not native_trail:
		_trail_ring = null
		_trail_tried = false
		return null
	if not _trail_tried:
		_trail_tried = true
		if GSSim.has(&"unlag") and not MmNative.overridden(self, "mm_game.gd", TRAIL_HOOKS, "position trail"):
			var modules: Dictionary = GSSim.MODULES  # perf-lint: allow untyped_array (gs-sim's own table)
			_trail_ring = ClassDB.instantiate(modules.get(&"unlag", &""))
			_trail_ring.call(&"set_history", UNLAG_HISTORY)  # perf-lint: allow dynamic_call (once, when the ring is made)
	return _trail_ring


## Every body's position for this tick, for [method unlag_position_at].
func _record_trail() -> void:
	var ring := _trail_table()
	if ring == null:
		_record_trail_script()
		return
	var many := players.size()
	_trail_ids.resize(many)
	_trail_at.resize(many)
	_trail_crouch.resize(many)
	var row := 0
	for id: StringName in players:
		var player: MmPlayer = players[id]
		if not _trail_keys.has(id):
			_trail_next += 1
			_trail_keys[id] = _trail_next
		_trail_ids[row] = _trail_keys[id]
		_trail_at[row] = player.controller.state.position
		row += 1
	ring.call(&"record", _tick, _trail_ids, _trail_at, _trail_crouch, TRAIL_CUT)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)
	native_records += 1
	if trail_verify:
		_record_trail_script()


## A body that left keeps no trail.
func _forget_trail(id: StringName) -> void:
	var _gone := _trail.erase(id)
	if _trail_keys.has(id):
		if _trail_ring != null:
			_trail_ring.call(&"forget", _trail_keys[id])  # perf-lint: allow dynamic_call (once, when somebody leaves)
		var _dropped := _trail_keys.erase(id)


## [method _record_trail] in script: the specification, and the trail wherever gs-sim does not keep it.
func _record_trail_script() -> void:
	for id: StringName in players:
		var player: MmPlayer = players[id]
		var ring: Array = _trail.get(id, [])  # perf-lint: allow all (the script fallback; native runs it)

		if ring.is_empty():
			var positions := PackedVector3Array()
			positions.resize(UNLAG_HISTORY)
			var ticks := PackedInt32Array()
			ticks.resize(UNLAG_HISTORY)
			ticks.fill(-1)
			ring = [positions, ticks]  # perf-lint: allow alloc (the script fallback; native runs it)

		# Packed arrays are values: taken out, written, put back.
		var positions: PackedVector3Array = ring[0]
		var ticks: PackedInt32Array = ring[1]
		var slot := _tick % UNLAG_HISTORY
		var before := (_tick - 1) % UNLAG_HISTORY
		var here := player.controller.state.position

		# A respawn or a fall is a teleport: rewinding across it would stand a body where it
		# died, so the trail starts again from here.
		if ticks[before] == _tick - 1 and positions[before].distance_to(here) > TRAIL_CUT:
			ticks.fill(-1)

		positions[slot] = here
		ticks[slot] = _tick
		ring[0] = positions
		ring[1] = ticks
		_trail[id] = ring


## Where [param id] was at [param at] (a fractional tick), or null when the trail does not reach.
func unlag_position_at(id: StringName, at: float) -> Variant:
	if _trail_ring == null:
		return _unlag_position_at_script(id, at)
	var there: Variant = _trail_ring.call(&"position_at", _trail_keys.get(id, 0), at)  # perf-lint: allow dynamic_call (gs-sim is asked by name; once a body a shot)
	if trail_verify:
		var want: Variant = _unlag_position_at_script(id, at)
		if there != want:
			trail_differ += 1
			push_error("MmGame.unlag_position_at: native %s, script %s (%s at %s)" % [there, want, id, at])  # perf-lint: allow string_build (trail_verify only)
			return want
	return there


## [method unlag_position_at] in script: the specification, and the answer wherever gs-sim does not keep the trail.
func _unlag_position_at_script(id: StringName, at: float) -> Variant:
	var ring: Array = _trail.get(id, [])  # perf-lint: allow all (the script fallback; native runs it)

	if ring.is_empty():
		return null

	var positions: PackedVector3Array = ring[0]
	var ticks: PackedInt32Array = ring[1]
	var lo := floori(at)
	var a := lo % UNLAG_HISTORY
	var b := (lo + 1) % UNLAG_HISTORY

	if ticks[a] != lo:
		return null

	if ticks[b] != lo + 1:
		return positions[a]

	return positions[a].lerp(positions[b], at - float(lo))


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
	for id: StringName in players:
		var player: MmPlayer = players[id]
		var pressed := player.wants_use and not player.use_was_held
		player.use_was_held = player.wants_use

		if not pressed or not player.is_alive() or player.watching or map == null:
			continue

		# Held is held: somebody an admin froze does not open the door they are facing.
		if player.controller.has_modifier(MmController.HOLD):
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

	for id: StringName in players:
		var player: MmPlayer = players[id]

		if not player.is_alive() or player.watching:
			continue

		if map.doors.sweeps(index, player.controller.state.position, MmPlayer.BODY_RADIUS,
				player.hull_height(), from, to, 1 if flip else 0):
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
