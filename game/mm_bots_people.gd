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
		"1: the bots' nearest person, step round people, company, victim and witnesses are asked of gs-sim over one table a tick when its library is installed (the same answers); 0: in script. Without the library it is script either way"],
	["mm_native_doors", MmPaths.rebase("res://game/mm_doors.gd"), "native_state",
		"1: which doors move and where a moving door's panel is are worked out by gs-sim when its library is installed (the same answers); 0: in script. Without the library it is script either way"],
	["mm_native_walk", MmPaths.rebase("res://game/mm_bots_doors.gd"), "native_walk",
		"1: the bots' next corner, way round an open door and nearest open door are asked of gs-sim when its library is installed (the same answers); 0: in script. Without the library it is script either way"],
	["mm_native_unlag", MmPaths.rebase("res://game/mm_game_use.gd"), "native_trail",
		"1: the position trail a lag-compensated stab or shot looks back along is kept by gs-sim when its library is installed (the same answers); 0: in script. Without the library it is script either way"],
]
## Ask the script beside every native answer, count and log every difference, and keep the script's.
static var people_verify := OS.get_environment("MM_PEOPLE_VERIFY") == "1"
## Native answers given, always counted: a match that shows 0 ran the script.
static var native_steps := 0
static var native_nearest := 0
static var native_company := 0
## Answers that differed under [member people_verify].
static var people_differ := 0

const PERSON_ALIVE := 1
const PERSON_WATCHING := 2
const PERSON_MURDERER := 4
const PERSON_GUN := 8
const PERSON_ARMED := 16
const PERSON_BLOODY := 32
## Somebody within this many metres, and this much height, is stepped round, this strongly.
const ROUND_WITHIN := 1.1
const ROUND_HEIGHT := 1.5
const ROUND_WEIGHT := 2.0
## People nearer one another than this are one knot.
const KNOT_WITHIN := 10.0
## What a murderer weighs, in metres: each person in the victim's company, a gun to take off somebody, and more than one looking.
const COST_COMPANY := 25.0
const COST_GUN := 10.0
const COST_CROWD := 60.0
## Script methods the table stands in for: a game's own version of one keeps the script asking it.
const PEOPLE_HOOKS: PackedStringArray = ["_nearest_to_script", "_step_round_people_script"]
const COMPANY_HOOKS: PackedStringArray = ["_others", "_positions_of", "_crowd_script", "_pick_victim_script", "_witnesses_script", "_marked_script"]

var _people_table: Object = null
var _people_tried := false
## The library also answers [method _crowd], [method _pick_victim], [method _witnesses] and [method _marked].
var _people_company := false
## The table holds this tick's people: only inside [code]drive[/code], before any body moves.
var _people_ready := false
var _people_who: Array[MmPlayer] = []
var _people_slot: Dictionary[StringName, int] = {}
var _people_at := PackedVector3Array()
var _people_flags := PackedInt32Array()
var _people_skip := PackedInt32Array()
## [method _positions_of]'s array.
var _where := PackedVector3Array()


## Everybody's eye, by slot, for [method GSSimSightRay.clear_count]; packed on a tick's first witness question.
var _people_eyes := PackedVector3Array()
var _eyes_ready := false


# hot-script: packs the eyes once a tick for the one native ray batch
func _eyes() -> PackedVector3Array:
	if not _eyes_ready:
		var _n := _people_eyes.resize(_people_who.size())
		for slot in _people_who.size():
			_people_eyes[slot] = _people_who[slot].eye_position()
		_eyes_ready = true
	return _people_eyes


## Packs everybody for this tick, before any bot asks.
# hot-script: packs the people once a tick for the native table and ray batch
func _people_bind(players: Dictionary) -> void:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	_people_ready = false
	_eyes_ready = false
	if not native_people:
		return
	if not _people_tried:
		_people_tried = true
		# A copy, not the constant: naming a row an older gs-sim lacks is a parse error there.
		var modules: Dictionary = GSSim.MODULES  # perf-lint: allow untyped_array (gs-sim's own table)
		var kernel: StringName = modules.get(&"crowd_step", &"")
		if GSSim.has(&"crowd_step") and ClassDB.class_has_method(kernel, &"nearest") \
				and not MmNative.overridden(self, "mm_bots.gd", PEOPLE_HOOKS, "bot people"):
			_people_table = ClassDB.instantiate(kernel)
			_people_table.call(&"set_rules", ROUND_WITHIN, ROUND_HEIGHT, ROUND_WEIGHT)  # perf-lint: allow dynamic_call (once, when the table is made)
			_people_company = ClassDB.class_has_method(kernel, &"knot") and not MmNative.overridden(self, "mm_bots.gd", COMPANY_HOOKS, "bot company")
			if _people_company:
				_people_table.call(&"set_costs", ALONE, COST_COMPANY, COST_GUN, COST_CROWD)  # perf-lint: allow dynamic_call (once, when the table is made)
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
		_people_flags[slot] = _flags_of(id, person)
		slot += 1
	return true


## What the table is told of [param person]. The roles stay on the server, and a bot asks only what its own script asked.
func _flags_of(id: StringName, person: MmPlayer) -> int:
	var flags := (PERSON_ALIVE if person.is_alive() else 0) | (PERSON_WATCHING if person.watching else 0)
	if not _people_company:
		return flags
	if int(game.call("team_of", id)) == 2:  # perf-lint: allow dynamic_call (the bots hold the game untyped; once a person a tick)
		flags |= PERSON_MURDERER
	if person.has_gun:
		flags |= PERSON_GUN
	if person.weapon_drawn:
		flags |= PERSON_ARMED
	if person.blood > 0:
		flags |= PERSON_BLOODY
	return flags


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


## The slot of [param player] in this tick's table when it can answer for the people round them, or -1.
func _company_slot(player: MmPlayer) -> int:
	if not _people_ready or not _people_company:
		return -1
	var slot: int = _people_slot.get(player.player_id, -1)
	return slot if slot >= 0 and _people_who[slot] == player else -1


## Living people other than [param player] (and other than the murderers, when [param innocent]).
func _others(player: MmPlayer, players: Dictionary, innocent: bool = false) -> Array[MmPlayer]:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var out: Array[MmPlayer] = []  # perf-lint: allow alloc (one list a decision, handed to the caller)
	for id: StringName in players:
		var other: MmPlayer = players[id]
		if other == player or not other.is_alive() or other.watching:
			continue
		if innocent and int(game.call("team_of", id)) == 2:  # perf-lint: allow dynamic_call (the bots hold the game as a Node)
			continue
		out.append(other)
	return out


## Each of [param people]'s position, read once: [method _crowd] and [method _pick_victim] compare every pair, and a
## [member GSFpsState.position] read is a script getter that builds the vector. The array is reused; the next call refills it.
func _positions_of(people: Array[MmPlayer]) -> PackedVector3Array:
	_where.resize(people.size())
	for i in people.size():
		_where[i] = people[i].controller.state.position
	return _where


## The middle of the largest knot of living people this bot is not alone in, or INF.
## A body counts if it is within 10 m of another; the knot is the one with the most.
func _crowd(player: MmPlayer, players: Dictionary) -> Vector3:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var slot := _company_slot(player)
	if slot < 0:
		return _crowd_script(player, players)
	var middle: Vector3 = _people_table.call(&"knot", slot, KNOT_WITHIN)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a bot)
	native_company += 1
	if people_verify:
		var want := _crowd_script(player, players)
		if want != middle:
			people_differ += 1
			push_error("MmBots._crowd: native %s, script %s (%s)" % [middle, want, player.player_id])  # perf-lint: allow string_build (people_verify only)
			return want
	return middle


## [method _crowd] in script: the specification, and the answer wherever the table is not ready.
func _crowd_script(player: MmPlayer, players: Dictionary) -> Vector3:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var others := _others(player, players)
	var best := Vector3.INF
	var best_n := 0
	var best_d := INF
	var at := player.controller.state.position
	var where := _positions_of(others)
	for a in where.size():
		var centre := Vector3.ZERO
		var n := 0
		for b in where.size():
			if where[a].distance_to(where[b]) < KNOT_WITHIN:
				centre += where[b]
				n += 1
		centre /= float(maxi(n, 1))
		var d := centre.distance_to(at)
		if n > best_n or (n == best_n and d < best_d):
			best = centre
			best_n = n
			best_d = d
	return best


## Somebody worth going after: alone, near, and the gunner most of all when alone too.
func _pick_victim(player: MmPlayer, players: Dictionary, desperate: bool) -> MmPlayer:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var slot := _company_slot(player)
	if slot < 0:
		return _pick_victim_script(player, players, desperate)
	var picked: int = _people_table.call(&"victim", slot, PERSON_MURDERER, PERSON_GUN, desperate)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a bot)
	var found: MmPlayer = _people_who[picked] if picked >= 0 else null
	native_company += 1
	if people_verify:
		var want := _pick_victim_script(player, players, desperate)
		if want != found:
			people_differ += 1
			push_error("MmBots._pick_victim: native %s, script %s (%s)" % [found, want, player.player_id])  # perf-lint: allow string_build (people_verify only)
			return want
	return found


## [method _pick_victim] in script: the specification, and the answer wherever the table is not ready.
func _pick_victim_script(player: MmPlayer, players: Dictionary, desperate: bool) -> MmPlayer:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var at := player.controller.state.position
	var innocent := _others(player, players, true)
	var best: MmPlayer = null
	var best_cost := INF
	var where := _positions_of(innocent)
	for i in innocent.size():
		var who := innocent[i]
		var company := 0
		for j in innocent.size():
			if j != i and where[j].distance_to(where[i]) < ALONE:
				company += 1
		var cost := at.distance_to(where[i]) + COST_COMPANY * float(company)
		if who.has_gun:
			cost -= COST_GUN
		if not desperate and company > 1:
			cost += COST_CROWD
		if cost < best_cost:
			best_cost = cost
			best = who
	return best


## How many living people other than [param player] and [param target] can see [param player]
## now. A fellow murderer is not a witness.
# hot-script: the table and the rays are native (GSSimSightRay.clear_count); the loop is for a library without it
func _witnesses(player: MmPlayer, target: MmPlayer, players: Dictionary) -> int:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var slot := _company_slot(player)
	if slot < 0:
		return _witnesses_script(player, target, players)
	var near: PackedInt32Array = _people_table.call(&"around", slot, _cfg(&"bot_witness_range", WITNESS_RANGE), 0, PERSON_MURDERER)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a bot)
	native_company += 1
	var count := 0
	if _sight != null and _rays_batched():
		count = _sight.clear_count(_eyes(), near, _people_slot.get(target.player_id, -1), player.eye_position())
	else:
		for each in near:
			var other := _people_who[each]
			if other != target and _los(other.eye_position(), player.eye_position()):
				count += 1
	if people_verify:
		var want := _witnesses_script(player, target, players)
		if want != count:
			people_differ += 1
			push_error("MmBots._witnesses: native %d, script %d (%s)" % [count, want, player.player_id])  # perf-lint: allow string_build (people_verify only)
			return want
	return count


## [method _witnesses] in script: the specification, and the answer wherever the table is not ready.
func _witnesses_script(player: MmPlayer, target: MmPlayer, players: Dictionary) -> int:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var count := 0
	var at := player.controller.state.position
	var reach := _cfg(&"bot_witness_range", WITNESS_RANGE)
	for other: MmPlayer in _others(player, players, true):
		if other == target:
			continue
		if other.controller.state.position.distance_to(at) > reach:
			continue
		if _los(other.eye_position(), player.eye_position()):
			count += 1
	return count


## Everybody [param player] could notice something about (a weapon drawn, blood), in the players' order.
func _marked(player: MmPlayer, players: Dictionary) -> Array[MmPlayer]:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var slot := _company_slot(player)
	if slot < 0:
		return _marked_script(player, players)
	var out: Array[MmPlayer] = []  # perf-lint: allow alloc (one short list a bot, handed to the caller)
	var near: PackedInt32Array = _people_table.call(&"around", slot, INF, PERSON_ARMED | PERSON_BLOODY, 0)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a bot)
	native_company += 1
	for each in near:
		out.append(_people_who[each])
	if people_verify:
		var want := _marked_script(player, players)
		if want != out:
			people_differ += 1
			push_error("MmBots._marked: native %s, script %s (%s)" % [out, want, player.player_id])  # perf-lint: allow string_build (people_verify only)
			return want
	return out


## [method _marked] in script: the specification, and the answer wherever the table is not ready.
func _marked_script(player: MmPlayer, players: Dictionary) -> Array[MmPlayer]:  # perf-lint: allow untyped_array (the game keeps its players in an untyped Dictionary)
	var out: Array[MmPlayer] = []  # perf-lint: allow alloc (the script fallback; native runs it)
	for id: StringName in players:
		var other: MmPlayer = players[id]
		if (other.weapon_drawn or other.blood > 0) and other != player and other.is_alive() and not other.watching:
			out.append(other)
	return out
