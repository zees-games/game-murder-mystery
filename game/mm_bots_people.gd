extends "mm_bots_walk.gd"

## The people round a bot of [code]mm_bots.gd[/code]: who is nearest and the step round them, asked of gs-sim over one table a
## tick. Path-based base, no class_name.

const MmPaths := preload("mm_paths.gd")

## [method _step_round_people] and [method _nearest_to] ask gs-sim's GSSimCrowdStep over the tick's people ([method _people_bind])
## when the library has it; off (cvar `mm_native_people`), with no library, or outside [code]drive[/code], the script answers.
static var native_people: bool = true
## This game's native switches, as gs-game's [constant GSGameNativeCvars.SWITCHES] rows: `[cvar, script path, static name, help]`.
static var NATIVE_SWITCHES: Array[Array] = [
	["mm_native_people", MmPaths.rebase("res://game/mm_bots_people.gd"), "native_people",
		"1: the bots' nearest person and step round people are asked of gs-sim over one table a tick when its library is installed (the same answers); 0: in script. Without the library it is script either way"],
]
## Ask the script beside every native answer, count and log every difference, and keep the script's.
static var people_verify := OS.get_environment("MM_PEOPLE_VERIFY") == "1"
## Native answers given, always counted: a match that shows 0 ran the script.
static var native_steps := 0
static var native_nearest := 0
## Answers that differed under [member people_verify].
static var people_differ := 0

const PERSON_ALIVE := 1
const PERSON_WATCHING := 2
## Somebody within this many metres, and this much height, is stepped round, this strongly.
const ROUND_WITHIN := 1.1
const ROUND_HEIGHT := 1.5
const ROUND_WEIGHT := 2.0

var _people_table: Object = null
var _people_tried := false
## The table holds this tick's people: only inside [code]drive[/code], before any body moves.
var _people_ready := false
var _people_who: Array[MmPlayer] = []
var _people_slot: Dictionary[StringName, int] = {}
var _people_at := PackedVector3Array()
var _people_flags := PackedInt32Array()
var _people_skip := PackedInt32Array()


## Packs everybody for this tick, before any bot asks.
func _people_bind(players: Dictionary) -> void:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	_people_ready = false
	if not native_people:
		return
	if not _people_tried:
		_people_tried = true
		# A copy, not the constant: naming a row an older gs-sim lacks is a parse error there.
		var modules: Dictionary = GSSim.MODULES  # perf-lint: allow untyped_array (gs-sim's own table)
		var kernel: StringName = modules.get(&"crowd_step", &"")
		if GSSim.has(&"crowd_step") and ClassDB.class_has_method(kernel, &"nearest"):
			_people_table = ClassDB.instantiate(kernel)
			_people_table.call(&"set_rules", ROUND_WITHIN, ROUND_HEIGHT, ROUND_WEIGHT)  # perf-lint: allow dynamic_call (once, when the table is made)
	if _people_table == null or not _pack_people(players):
		return
	_people_ready = bool(_people_table.call(&"load", _people_at, _people_flags, PERSON_ALIVE | PERSON_WATCHING, PERSON_ALIVE))  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)


## False when somebody has no body yet: the script answers that tick.
func _pack_people(players: Dictionary) -> bool:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var many := players.size()
	_people_who.resize(many)
	_people_at.resize(many)
	_people_flags.resize(many)
	_people_slot.clear()
	var slot := 0
	for id: StringName in players:
		var person: MmPlayer = players[id]
		if person.controller == null:
			return false
		_people_who[slot] = person
		_people_slot[id] = slot
		_people_at[slot] = person.controller.state.position
		_people_flags[slot] = (PERSON_ALIVE if person.is_alive() else 0) | (PERSON_WATCHING if person.watching else 0)
		slot += 1
	return true


## The nearest living person to [param at] whose id is not in [param skip], or null.
func _nearest_to(at: Vector3, skip: Array, players: Dictionary) -> MmPlayer:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	if not _people_ready:
		return _nearest_to_script(at, skip, players)
	_people_skip.clear()
	for id: StringName in skip:
		var _full := _people_skip.append(_people_slot.get(id, -1))
	var slot: int = _people_table.call(&"nearest", at, _people_skip)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a bot)
	var found: MmPlayer = _people_who[slot] if slot >= 0 else null
	native_nearest += 1
	if people_verify:
		var want := _nearest_to_script(at, skip, players)
		if want != found:
			people_differ += 1
			push_error("MmBots._nearest_to: native %s, script %s (from %s)" % [found, want, at])  # perf-lint: allow string_build (people_verify only)
			return want
	return found


## [method _nearest_to] in script: the specification, and the answer wherever the table is not ready.
func _nearest_to_script(at: Vector3, skip: Array, players: Dictionary) -> MmPlayer:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var best: MmPlayer = null
	var best_d := INF
	for id: StringName in players:
		var other: MmPlayer = players[id]
		if skip.has(id) or not other.is_alive() or other.watching:
			continue
		var d := other.controller.state.position.distance_to(at)
		if d < best_d:
			best_d = d
			best = other
	return best


## Steps round anybody within a metre: people pass through people here, and a bot that walks
## through somebody walks through their camera.
func _step_round_people(player: MmPlayer, command: GSFpsCommand, players: Dictionary) -> void:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	if command.move.length() < 0.1:
		return
	var slot: int = _people_slot.get(player.player_id, -1) if _people_ready else -1
	if slot < 0 or _people_who[slot] != player:
		_step_round_people_script(player, command, players)
		return
	var stepped: Vector2 = _people_table.call(&"step", slot, command.move, command.yaw)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a bot)
	native_steps += 1
	if people_verify:
		_step_round_people_script(player, command, players)
		if stepped != command.move:
			people_differ += 1
			push_error("MmBots._step_round_people: native %s, script %s (%s)" % [stepped, command.move, player.player_id])  # perf-lint: allow string_build (people_verify only)
		return
	command.move = stepped


## [method _step_round_people] in script: the specification, and the answer wherever the table is not ready.
func _step_round_people_script(player: MmPlayer, command: GSFpsCommand, players: Dictionary) -> void:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	if command.move.length() < 0.1:
		return
	var at := player.controller.state.position
	var yaw := deg_to_rad(command.yaw)
	var forward := Vector3(-sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, -sin(yaw))
	var push := Vector3.ZERO
	for id: StringName in players:
		var other: MmPlayer = players[id]
		if other == player or not other.is_alive() or other.watching:
			continue
		var there := other.controller.state.position
		var off := at - there
		off.y = 0.0
		var d := off.length()
		if d < ROUND_WITHIN and d > 0.001 and absf(at.y - there.y) < ROUND_HEIGHT:
			push += off / d * (ROUND_WITHIN - d)
	if push == Vector3.ZERO:
		return
	var world := forward * command.move.y + right * command.move.x
	# Aside, never back: two bots meeting in a doorway pushed each other back out of it, each
	# pressing in again, and a bot stood in a park cabin's doorway for sixteen seconds
	# (`headless_bots` round 28). People pass through people, so going on through is allowed.
	var heading := world.normalized()
	var against := push.dot(heading)
	if against < 0.0:
		push -= heading * against
	world += push * ROUND_WEIGHT
	command.move = Vector2(world.dot(right), world.dot(forward)).limit_length(1.0)
