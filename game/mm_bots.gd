extends "mm_bots_state.gd"

## The stand-ins, by role on gs-bot's settings: murderers that stalk, gunners that hunt, bystanders that keep
## together. The map is surveyed once in `_prepare`; everything a stand-in sees, hears, decides and presses each tick is
## gs-sim's `murder_minds`, one call a tick for all of them, which hands back what they want to say. Nobody cheats: a bot
## knows another's weapon only by seeing it drawn, a death only by seeing or hearing it, a murderer only its fellows.

const MmPaths := preload("mm_paths.gd")
const MmController := preload("mm_controller.gd")
## The settings are handed over again this often, in ticks.
const TUNE_EVERY := 64

var _minds: RefCounted = null
var _sight: RefCounted = null
var _asked: bool = false
var _tuned_at: int = -1
## What a stand-in's chat lines are drawn from.
var _streams: Dictionary[StringName, GSRandomStream] = {}
var _no_rids: Array[RID] = []


## One tick of every stand-in.
func drive() -> void:
	var minds := _native()
	if minds == null or not bool(minds.call(&"any_bots", game)):  # perf-lint: allow dynamic_call the library is optional
		return
	if int(game.get("phase")) != 0:
		_prepare()
	var tick := int(game.get("_tick"))
	if _tuned_at < 0 or tick < _tuned_at or tick - _tuned_at >= TUNE_EVERY:
		_tuned_at = tick
		_tune(minds)
	_sight_bind()
	var map: Node3D = game.get("map")
	var doors: Object = map.get("doors") if map != null else null
	var state: Variant = doors.call(&"bound_state") if doors != null else null  # perf-lint: allow dynamic_call once a tick
	var reach: Variant = doors.get("_reach") if state != null else null
	var lines: Array = minds.call(&"drive", self, _sight, state, reach, _clock())  # perf-lint: allow all the library is optional
	if not lines.is_empty():
		_speak(lines)
	var done: PackedInt64Array = minds.call(&"counts")  # perf-lint: allow dynamic_call the library is optional
	counts["shots"] = done[0]
	counts["stabs"] = done[1]
	counts["draws"] = done[2]
	counts["fetched"] = done[3]
	doors_shut = done[4]
	var stuck: Array = minds.call(&"longest_stuck")  # perf-lint: allow all the library is optional
	longest_stuck = stuck[0]
	longest_stuck_at = stuck[1]
	longest_stuck_who = stuck[2]


## [the native minds], made on the first ask; null (said once) without the library.
func _native() -> RefCounted:
	if _asked:
		return _minds
	_asked = true
	if not GSSim.has(&"murder_minds") or not GSSim.has(&"sight"):
		push_error("[mm] the stand-ins need gs-sim's murder_minds: install the gs-sim library")
		return null
	_minds = ClassDB.instantiate(GSSim.MODULES[&"murder_minds"])
	_sight = ClassDB.instantiate(GSSim.MODULES[&"sight"])
	var stock := load(MmPaths.rebase("res://game/mm_bots.gd")) as Script
	_minds.call(&"made_by", _made, GSNativeHooks.overridden(self, stock, ["_los"], "murder mystery stand-in sight"))  # perf-lint: allow dynamic_call once a match
	return _minds


## What gs-sim keeps for one stand-in: its two commands, the keys its aim and its choices are drawn from, its seed, and
## which modifier holds a person still.
func _made(player: MmPlayer) -> Array:  # perf-lint: allow untyped_array once a stand-in
	var seed_of := hash(String(player.player_id))
	return [
		GSFpsCommand.new(),
		GSFpsCommand.new(),
		GSBotAim.new(seed_of, settings())._rng._key,
		GSRandomStream.new(seed_of, &"mm_bot")._key,
		seed_of,
		player.controller.motor.modifier_index(MmController.HOLD),
	]


func _tune(minds: RefCounted) -> void:
	var p := settings().profile
	var config: Object = game.get("config")
	minds.call(&"tune", PackedFloat64Array([  # perf-lint: allow all once a second
		p.prediction, p.track_lag, p.overshoot, p.aim_floor, p.aim_settle, p.fire_cone, p.turn_smooth,
		p.turn_rate, p.max_range, p.burst_range, p.burst, p.burst_pause, p.reaction, p.react_jitter,
		p.notice, p.aim_error, p.memory, p.fov, p.sight, p.hearing,
		_cfg(&"bot_flee_seconds", 6.0), _cfg(&"bot_fetch_gun_range", 25.0), _cfg(&"bot_shun_seconds", 30.0),
		_cfg(&"bot_witness_range", 28.0), config.get("gun_range"), config.get("blood_seconds"), game.call("melee_reach"),
	]))


## [tick, seconds a tick, phase, seconds left].
func _clock() -> PackedFloat64Array:
	return PackedFloat64Array([int(game.get("_tick")), dt(), int(game.get("phase")), float(game.call("seconds_left"))])  # perf-lint: allow all one a tick


## Points the native ray at the game's world, stopped by what `_clear_between` is stopped by.
func _sight_bind() -> void:
	var physics: Object = game.get("physics")
	var mask := 1
	if physics != null:
		mask = int(physics.call(&"layer_mask", &"world")) | int(physics.call(&"layer_mask", &"prop")) | int(physics.call(&"layer_mask", &"toy"))  # perf-lint: allow dynamic_call once a tick
	var space := (game as Node3D).get_world_3d().direct_space_state
	_sight.call(&"bind", space, mask, _no_rids, null, null, 0, Vector3.ZERO, 0.0, 0.0)  # perf-lint: allow dynamic_call the library is optional


## The places a stand-in wanders to and the ways down off a drop, after a survey (and none on a new map).
func _hand_over(places: Array[Dictionary]) -> void:
	var minds := _native()
	if minds == null:
		return
	var at := PackedVector3Array()
	for place: Dictionary in places:
		var _a := at.push_back(place["at"])
	minds.call(&"map", at, _jump_feet)


## A new round or map: every bot forgets what it was doing.
func reset() -> void:
	chat.reset()
	_streams.clear()
	doors_shut = 0
	longest_stuck = 0.0
	_tuned_at = -1
	if _minds != null:
		_minds.call(&"reset")


func forget(player_id: StringName) -> void:
	var _s := _streams.erase(player_id)
	if _minds != null:
		_minds.call(&"forget", player_id)


## Somebody died: who saw or heard it takes note, and may say so.
func on_died(player_id: StringName, by: StringName, _why: StringName) -> void:
	var minds := _native()
	if minds == null or not (game.get("players") as Dictionary).has(player_id):
		return
	_sight_bind()
	var lines: Array = minds.call(&"died", self, _sight, _clock(), player_id, by)
	_speak(lines)


## Whether a stand-in sees another person now.
func _sees(player: MmPlayer, other: MmPlayer) -> bool:
	var minds := _native()
	if minds == null:
		return false
	_sight_bind()
	return minds.call(&"sees", self, _sight, _clock(), player.player_id, other.player_id)


## Smoke: nobody sees through the sphere until [param seconds] pass.
func add_smoke(center: Vector3, radius: float, seconds: float) -> int:
	var minds := _native()
	return int(minds.call(&"add_smoke", center, radius, now() + seconds)) if minds != null else -1


## A flash: this stand-in sees and targets nothing for [param seconds].
func blind_for(player_id: StringName, seconds: float) -> void:
	var minds := _native()
	if minds != null:
		minds.call(&"blind_until", player_id, now() + seconds)


func is_blind(player_id: StringName) -> bool:
	return _minds != null and bool(_minds.call(&"is_blind", player_id, now()))


## [param lines] is [who, moment, whom it is about ("" nobody), whether it is said whatever the odds] each.
func _speak(lines: Array) -> void:  # perf-lint: allow untyped_array what somebody says, not a tick
	var config: Object = game.get("config")
	if config == null or not bool(config.get("bot_chat")):
		return
	chat.per_bot = _cfg(&"bot_chat_pause", chat.per_bot)
	chat.chance = _cfg(&"bot_chat_chance", chat.chance)
	var players: Dictionary = game.get("players")
	for line: Array in lines:
		var who := StringName(line[0])
		var about: MmPlayer = players.get(StringName(line[2]))
		if not _streams.has(who):
			_streams[who] = GSRandomStream.new(hash(String(who)), &"mm_bot_chat")
		var text := chat.line(who, line[1], now(), _streams[who], about.display_name if about != null else "", line[3])
		if text != "":
			counts["lines"] = int(counts["lines"]) + 1
			game.call("bot_say", who, text)


## What a stand-in is about: {mode, goal, target, suspects, stuck, path, corner}; empty for nobody.
func thinking(player_id: StringName) -> Dictionary:
	return _minds.call(&"mind", player_id) if _minds != null else {}


func _bot_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	var players: Dictionary = game.get("players")
	for id: StringName in players:
		if not thinking(id).is_empty():
			ids.append(id)
	return ids


func describe() -> Dictionary:
	return {"spots": spots.size(), "survey_ms": snappedf(survey_ms, 0.1), "nav": nav.describe(), "bots": _bot_ids().size(), "counts": counts}


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray(["bots  %d places (%d open floor) in %.0f ms, %d links, annotated in %.0f ms%s" % [
		spots.size(), sweep.size(), survey_ms, links_used, annotate_ms, " (cached)" if annotate_cached else ""]])
	lines.append("  did   %s" % str(counts))
	lines.append_array(nav.describe_lines())
	for id: StringName in _bot_ids():
		var s := thinking(id)
		lines.append("  %-10s %-9s goal %s" % [String(id), String(s["mode"]), str(s.get("goal", "-"))])
	return lines


## Send a stand-in somewhere for a while (tools and suites).
func send_to(id: StringName, goal: Vector3, seconds: float) -> void:
	var minds := _native()
	if minds != null:
		minds.call(&"send", String(id), goal, float(game.call("_now")) + seconds)  # perf-lint: allow dynamic_call (tools and suites)
