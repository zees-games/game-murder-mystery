extends GSSpectatorHost

const MmPlayer := preload("mm_player.gd")

## Where somebody who is out looks: [GSSpectatorHost] with this game's numbers. The dead watch the rest of the round and are never told who killed them. No delay: every client already receives every player's position.

const CHANNEL := "mm.spectate"

## How far above the floor a faller's death camera hangs, looking straight down the drop.
## A fall is recorded at the kill height, where nothing is worth seeing, so the camera goes back up over the point they left.
const DROP_CAM_RISE := 6.0

## player id -> MmPlayer. The world's own dictionary, shared rather than copied, so a join is visible here the moment the world has it.
var players: Dictionary = {}

## player id -> team id. Also the world's own.
var sides: Dictionary = {}

var _tick: int = 0


func _init() -> void:
	death_cam_seconds = 1.5
	freeze_cam_seconds = 1.5
	chase_distance = 4.6
	chase_height = 1.2
	history_seconds = 0.0
	eye_height = 0.0
	prefer_own_side = true
	guard_roam = true
	# Both overviews are the same view here, so the fixed camera never depends on the phase.
	fixed_index_fn = func(_key: String) -> int: return 0
	name_fn = _name_of


func _channel() -> String:
	return CHANNEL


## `force_camera` and `allow_roaming` are the operator's (`mp_forcecamera`, `mp_freeroam`), already on the shared [member rules].
func _tune_rules(r: GSSpectatorRules) -> GSSpectatorRules:
	# Dead players stay dead until the next round, so a list including them would be bodies at the kill height.
	r.cycle_includes_dead = false
	r.delay_ticks = 0
	return r
