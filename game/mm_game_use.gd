extends "mm_game_world.gd"

## Doors, toys and the position trail of [code]mm_game.gd[/code]: what the use key and lag
## compensation read. Path-based base, no class_name.

## A body further than this from its last tick was put there, not walked: its trail starts again.
const TRAIL_CUT := 10.0

## The trail's gs-sim ring.
var _trail_ring: RefCounted = _make_trail()
## gs-sim's one pass over everybody a tick.
var _native_tick: RefCounted = GSNativeHooks.make(&"GSSimMurderTick", "murder mystery's weapons, pickups and falls stand still")


## The flashlight config, made on first use.
func flashlight_conf() -> GSFlashlightConfig:
	if flashlight_config == null:
		flashlight_config = MmFlashlight.make_config()
		flashlight_binder = MmFlashlight.make_binder(flashlight_config)
		GSLog.result(CHANNEL, "flashlight config", flashlight_binder.load_layers())
	return flashlight_config


## A new map sets everybody's light by the map (dark ones start lit). Server side.
func _advance_flashlights() -> void:
	var all := _native_tick
	if not authoritative or all == null:
		return
	var map_id := str(map_doc.get("id", ""))
	var anew := map_id != _flashlight_map
	_flashlight_map = map_id
	if all.call(&"unlit", players, anew):  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)
		all.light(players, MmFlashlight.starts_on(flashlight_conf(), map_id, map_doc))


## A living player in the round switches their light, whatever they are (murderer, gunner or bystander). Refused for the dead and the benched, and where the map or the config disallows it. Server side.
func toggle_flashlight(id: StringName) -> bool:
	var player: MmPlayer = players.get(id)
	var cfg := flashlight_conf()

	if player == null or not player.is_alive() or player.watching \
			or not GSFlashlightRules.allowed_on(cfg, str(map_doc.get("id", ""))):
		return false

	player.flashlight = not player.flashlight
	return true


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
func _make_trail() -> RefCounted:
	var ring: RefCounted = GSNativeHooks.make(&"GSSimUnlagRing", "murder mystery rewinds nobody")
	if ring != null:
		ring.set_history(UNLAG_HISTORY)
	return ring


## A body that left keeps no trail.
func _forget_trail(id: StringName) -> void:
	if _trail_ring != null and players.has(id):
		_trail_ring.call(&"forget", (players[id] as MmPlayer).entity_id)  # perf-lint: allow dynamic_call (once, when somebody leaves)


## Where [param id] was at [param at] (a fractional tick), or null when the trail does not reach.
func unlag_position_at(id: StringName, at: float) -> Variant:
	if _trail_ring == null or not players.has(id):
		return null
	return _trail_ring.position_at((players[id] as MmPlayer).entity_id, at)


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
