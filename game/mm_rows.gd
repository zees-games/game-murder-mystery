extends RefCounted

## The players' movement tick as one native loop: gs-player-controller's roster rows, one row a player, walked by
## GSSimRosterLanes. Who sits in which row is decided here when somebody joins or leaves; gs-sim runs the tick
## (murder/world.rs), and steps each player alone while a subclass keeps a step of its own. A subclass's own `ready` or
## `tick` is still called.

const MmPlayer := preload("mm_player.gd")
const MmController := preload("mm_controller.gd")
const MmNative := preload("mm_native.gd")
const ROSTER_ROWS := "res://addons/gs_player_controller/fp/nodes/gs_fps_roster_rows.gd"
## A player's step a subclass may have made its own.
const PLAYER_STEPS: PackedStringArray = ["simulate", "before_tick", "move_tick", "_tick_controller"]

var _game: Object = null
var _rows: RefCounted = null
var _gather: RefCounted = GSNativeHooks.make(&"GSSimHideRound", "the players are ticked one by one")
## A game's own `_launch` looks for everybody on the ground, not only beside a launcher.
var _own_launch := false
var _seated: Array[MmPlayer] = []
var _ids: Array[StringName] = []
var _stale := true
var _usable := false


func _init(game: Object) -> void:
	_game = game
	if ResourceLoader.exists(ROSTER_ROWS):
		_rows = (load(ROSTER_ROWS) as GDScript).new()


## Somebody joined or left: the rows are made again before the next tick.
# hot-script: runs when somebody joins or leaves, not per tick
func reseat() -> void:
	_stale = true


func _on_roster_changed(players: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table
	_stale = false
	_seated.clear()
	_ids.clear()
	_usable = not MmNative.overridden(_game, "mm_game.gd", ["step_against_view"], "the players' walk")
	_own_launch = MmNative.overridden(_game, "mm_game.gd", ["_launch"], "the toys' throws")
	var hulls: RefCounted = _game.hull_view
	if hulls != null and MmNative.overridden(hulls, "mm_hull_view.gd", ["_view_of"], "the players' walk"):
		_usable = false
	var controllers: Array[GSFpsController] = []
	var nodes: Array[Node3D] = []
	for key: StringName in players:
		var player: MmPlayer = players[key]
		_seated.append(player)
		_ids.append(key)
		controllers.append(player.controller)
		nodes.append(player)
		if (player.controller == null or player.controller.get_script() != MmController
				or MmNative.overridden(player, "mm_player.gd", PLAYER_STEPS, "the players' walk")):
			_usable = false
	if _usable:
		_rows.call(&"set_rows", controllers, nodes, _ids)
