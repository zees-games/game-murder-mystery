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
		_seat(players)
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


# hot-script: runs once after a join or a leave, not per tick
func _seat(players: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table
	_stale = false
	_seated.clear()
	_ids.clear()
	_usable = not MmNative.overridden(_game, "mm_game.gd", ["step_against_view"], "the players' walk")  # perf-lint: allow alloc once per join
	_own_launch = MmNative.overridden(_game, "mm_game.gd", ["_launch"], "the toys' throws")
	var hulls: RefCounted = _game.hull_view
	if hulls != null and MmNative.overridden(hulls, "mm_hull_view.gd", ["_view_of"], "the players' walk"):
		_usable = false
	var controllers: Array[GSFpsController] = []  # perf-lint: allow alloc once per join
	var nodes: Array[Node3D] = []  # perf-lint: allow alloc once per join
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
		_rows.call(&"set_rows", controllers, nodes, _ids)  # perf-lint: allow dynamic_call an addon script older pins lack; once per join


## Ticks everybody alive and in play: GSSimHideRound.gather takes the commands, the falls and the views, then one native call
## walks everybody. A fall fast enough to stomp is noted in [param falls] first.
func tick(tick_number: int, delta: float, falls: Dictionary) -> void:  # perf-lint: allow untyped_array the game's own table
	var stomp: GSStomp = _game.get(&"stomp")  # perf-lint: allow dynamic_call once a tick
	var fast := stomp.rules.min_speed if stomp.rules.enabled else INF
	var hulls: RefCounted = _game.get(&"hull_view")  # perf-lint: allow dynamic_call once a tick
	var rules: GSPlayerBodyRules = _game.get(&"body_rules")  # perf-lint: allow dynamic_call once a tick
	var seen: Variant = hulls._behaviours if hulls != null and rules.solid and rules.unlag else null
	var map: Object = _game.map
	var toys: Object = map.toys if map != null else null
	var gathered: Array = _gather.gather(_game.players, _ids, tick_number, delta, fast, seen, toys, _own_launch)
	var on: PackedByteArray = gathered[0]
	falls.merge(gathered[1], true)
	if gathered[2]:
		_tick_thrown(on, tick_number, delta)
		return
	_rows.on = on
	if seen != null:
		_rows.views = gathered[3]
	_rows.call(&"tick", tick_number, delta)  # perf-lint: allow dynamic_call an addon script older pins lack; once a tick


## The tick a toy throws somebody: the controllers' own ticks, where the throw is taken.
func _tick_thrown(on: PackedByteArray, tick_number: int, delta: float) -> void:
	for row in _seated.size():
		if on[row] != 0:
			_game.step_against_view(_ids[row], tick_number, _seated[row].move_tick.bind(tick_number, delta))


## GSSimStompPairs, null with no library: then every faller asks every hull.
var _stomp_pairs: Object = ClassDB.instantiate(&"GSSimStompPairs") if ClassDB.class_exists(&"GSSimStompPairs") else null


## Faller id to the hulls it can have landed on, in the hulls' order, for [method GSStomp.find] to judge;
## empty with no library or a stomp rule of the developer's own.
# hot-script: gathers on a tick with a fall; GSSimStompPairs.under pairs everybody in one call
func stomp_near(hulls: Array, falls: Dictionary) -> Dictionary:  # perf-lint: allow untyped_array the hulls and falls are the games own tables
	var near := {}  # perf-lint: allow alloc only on a tick with a fall

	if _stomp_pairs == null or _game.stomp.get_script() != GSStomp:
		return near

	var slots := {}  # perf-lint: allow alloc only on a tick with a fall
	var feet := PackedVector3Array()  # perf-lint: allow alloc only on a tick with a fall
	var heights := PackedFloat64Array()  # perf-lint: allow alloc only on a tick with a fall
	var widest := 0.0

	for hull: Dictionary in hulls:
		slots[hull["id"]] = feet.size()
		var _f := feet.append(hull["feet"])
		var _h := heights.append(hull["height"])
		widest = maxf(widest, float(hull["radius"]))

	var fallers := PackedInt32Array()  # perf-lint: allow alloc only on a tick with a fall
	var ids: Array[StringName] = []  # perf-lint: allow alloc only on a tick with a fall

	for id: StringName in falls:
		var slot: int = slots.get(_game.players[id].entity_id, -1)

		if slot >= 0:
			var _s := fallers.append(slot)
			ids.append(id)

	var pairs: PackedInt32Array = _stomp_pairs.call(&"under", feet, heights, fallers, 2.0 * widest, _game.stomp.rules.head_tolerance)  # perf-lint: allow dynamic_call gs-sim is asked by name, once a tick

	if pairs.is_empty():
		return near

	var at := 0

	for id: StringName in ids:
		var found: Array = []  # perf-lint: allow all only on a tick with a fall

		for i in pairs[at]:
			found.append(hulls[pairs[at + 1 + i]])

		near[id] = found
		at += pairs[at] + 1

	return near
