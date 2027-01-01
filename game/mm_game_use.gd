extends "mm_game_world.gd"

## Doors, toys and the position trail of [code]mm_game.gd[/code]; who was where is gs-sim's
## (murder/attack.rs). Path-based base, no class_name.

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


## Whether a flashlight starts lit on this map. gs-sim asks when the map changes or somebody joins.
# hot-script: rules runs on a player, entity or button event. Per-tick work here: WRITE IT IN RUST.
func _flashlight_start() -> bool:
	return MmFlashlight.starts_on(flashlight_conf(), str(map_doc.get("id", "")), map_doc)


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
