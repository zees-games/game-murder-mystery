extends RefCounted

## The players' movement tick as one native loop: gs-player-controller's roster rows, one row a player, walked by
## GSSimRosterLanes. Each body takes its command ([method MmPlayer.before_tick]), then everybody moves in one call, each against
## the hulls its own view drew when the rules ask. [method ready] is false on an older addon or gs-sim, and while a subclass
## keeps a step of its own: the game then ticks each player itself. A tick on which a toy throws anybody is such a tick too.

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


## Whether [method tick] may run for [param players] now.
# hot-script: a handful of flags a tick, no loop over players
func ready(players: Dictionary) -> bool:  # perf-lint: allow untyped_array the game's own table
	if _rows == null or _gather == null:
		return false
	if _stale or _seated.size() != players.size():
		_on_roster_changed(players)
	if not _usable or not (_game.get(&"config") as Object).get(&"native_player_walk"):  # perf-lint: allow dynamic_call the game, held untyped to keep the scripts apart; once a tick
		return false
	var rules: GSPlayerBodyRules = _game.get(&"body_rules")  # perf-lint: allow dynamic_call once a tick
	var hulls: RefCounted = _game.get(&"hull_view")  # perf-lint: allow dynamic_call once a tick
	var view: GSPlayerHullView = null
	if hulls != null:
		view = hulls.get(&"view")  # perf-lint: allow dynamic_call once a tick
		# A client's hulls come from its interpolator, which the rows cannot ask.
		if rules.solid and rules.unlag and not view.is_server:
			return false
	_rows.set(&"rules", rules)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	_rows.set(&"view", view)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	_rows.set(&"bodies", players)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick
	return _rows.call(&"ready")  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick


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


## Ticks everybody alive and in play in one native call: the commands, the falls and the views, then the walk. A fall fast
## enough to stomp is noted in [param falls]; the tick a toy throws somebody, each goes through `step_against_view`.
# native-twin: GSSimHideRound.step_rows
func tick(tick_number: int, delta: float, falls: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table
	_gather.step_rows(_game, _rows, _seated, _ids, tick_number, delta, falls, _own_launch)
