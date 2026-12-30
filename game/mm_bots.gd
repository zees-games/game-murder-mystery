extends "mm_bots_state.gd"

## The stand-ins, by role on gs-bot's settings: murderers that stalk, gunners that hunt, bystanders that keep
## together. The map is surveyed once in `_prepare`; everything a stand-in sees, hears, decides and presses each tick is
## gs-sim's `murder_minds`, one call a tick for all of them, which hands back what they want to say. Nobody cheats: a bot
## knows another's weapon only by seeing it drawn, a death only by seeing or hearing it, a murderer only its fellows.

const MmPaths := preload("mm_paths.gd")
const MmController := preload("mm_controller.gd")
## The settings are handed over again this often, in ticks.
const TUNE_EVERY := 64

var _minds: RefCounted = GSNativeHooks.make(&"GSSimMurderMinds", "murder mystery's stand-ins stand still")
var _sight: RefCounted = GSNativeHooks.make(&"GSSimSightRay", "murder mystery's stand-ins see nobody")
## What a stand-in's chat lines are drawn from.
var _streams: Dictionary[StringName, GSRandomStream] = {}


func _init(p_game: Node = null) -> void:
	super(p_game)
	if _minds != null:
		var stock := load(MmPaths.rebase("res://game/mm_bots.gd")) as Script
		_minds.made_by(_make_mind, GSNativeHooks.overridden(self, stock, ["_los"], "murder mystery stand-in sight"))


## One tick of every stand-in: the survey, the settings when they are due, the decisions, and the tallies here.
# native-twin: GSSimMurderMinds.run
func drive() -> void:
	if _minds != null:
		_minds.run(self, _sight, TUNE_EVERY)


## What gs-sim keeps for one stand-in: its two commands, the keys its aim and its choices are drawn from, its seed, and
## which modifier holds a person still.
func _make_mind(player: MmPlayer) -> Array[Variant]:
	var seed_of := hash(String(player.player_id))
	return [
		GSFpsCommand.new(),
		GSFpsCommand.new(),
		GSBotAim.new(seed_of, settings())._rng._key,
		GSRandomStream.new(seed_of, &"mm_bot")._key,
		seed_of,
		player.controller.motor.modifier_index(MmController.HOLD),
	]


## The settings, handed over again; gs-sim asks when they are due.
func _on_due() -> void:
	var p := settings().profile
	var config: Object = game.get("config")
	_minds.tune(PackedFloat64Array([
		p.prediction, p.track_lag, p.overshoot, p.aim_floor, p.aim_settle, p.fire_cone, p.turn_smooth,
		p.turn_rate, p.max_range, p.burst_range, p.burst, p.burst_pause, p.reaction, p.react_jitter,
		p.notice, p.aim_error, p.memory, p.fov, p.sight, p.hearing,
		_cfg(&"bot_flee_seconds", 6.0), _cfg(&"bot_fetch_gun_range", 25.0), _cfg(&"bot_shun_seconds", 30.0),
		_cfg(&"bot_witness_range", 28.0), config.get("gun_range"), config.get("blood_seconds"), game.call("melee_reach"),
	]))


## The places a stand-in wanders to and the ways down off a drop, after a survey (and none on a new map).
func _build_places(places: Array[Dictionary]) -> void:
	if _minds == null:
		return
	var at := PackedVector3Array()
	for place: Dictionary in places:
		var _a := at.push_back(place["at"])
	_minds.map(at, _jump_feet)


## A new round or map: every bot forgets what it was doing.
func reset() -> void:
	chat.reset()
	_streams.clear()
	doors_shut = 0
	longest_stuck = 0.0
	if _minds != null:
		_minds.reset()


func on_left(player_id: StringName) -> void:
	var _s := _streams.erase(player_id)
	if _minds != null:
		_minds.forget(String(player_id))


## Somebody died: who saw or heard it takes note, and may say so.
func on_died(player_id: StringName, by: StringName, _why: StringName) -> void:
	if _minds != null:
		_minds.died_in(self, _sight, player_id, by)


## Whether a stand-in sees another person now.
# native-twin: GSSimMurderMinds.sees_in
func _sees(player: MmPlayer, other: MmPlayer) -> bool:
	return _minds != null and _minds.sees_in(self, _sight, player.player_id, other.player_id)


## Smoke: nobody sees through the sphere until [param seconds] pass.
# native-twin: GSSimMurderMinds.add_smoke
func add_smoke(center: Vector3, radius: float, seconds: float) -> int:
	return _minds.add_smoke(center, radius, now() + seconds) if _minds != null else -1


## A flash: this stand-in sees and targets nothing for [param seconds].
# native-twin: GSSimMurderMinds.blind_until
func blind_for(player_id: StringName, seconds: float) -> void:
	if _minds != null:
		_minds.blind_until(String(player_id), now() + seconds)


# native-twin: GSSimMurderMinds.is_blind
func is_blind(player_id: StringName) -> bool:
	return _minds != null and _minds.is_blind(String(player_id), now())


## [param lines] is [who, moment, whom it is about ("" nobody), whether it is said whatever the odds] each.
func _on_lines(lines: Array[Variant]) -> void:
	var config: Object = game.get("config")
	if config == null or not bool(config.get("bot_chat")):
		return
	chat.per_bot = _cfg(&"bot_chat_pause", chat.per_bot)
	chat.chance = _cfg(&"bot_chat_chance", chat.chance)
	var players: Dictionary[Variant, Variant] = game.get("players")
	for line: Array[Variant] in lines:
		var who := StringName(line[0])
		var about: MmPlayer = players.get(StringName(line[2]))
		if not _streams.has(who):
			_streams[who] = GSRandomStream.new(hash(String(who)), &"mm_bot_chat")
		var text := chat.line(who, line[1], now(), _streams[who], about.display_name if about != null else "", line[3])
		if text != "":
			counts["lines"] = int(counts["lines"]) + 1
			game.call("bot_say", who, text)


## What a stand-in is about: {mode, goal, target, suspects, stuck, path, corner}; empty for nobody.
# native-twin: GSSimMurderMinds.mind
func thinking(player_id: StringName) -> Dictionary[Variant, Variant]:
	return _minds.mind(String(player_id)) if _minds != null else {}


func describe_ids() -> Array[StringName]:
	var ids: Array[StringName] = []
	var players: Dictionary[Variant, Variant] = game.get("players")
	for id: StringName in players:
		if not thinking(id).is_empty():
			ids.append(id)
	return ids


func describe() -> Dictionary:
	return {"spots": spots.size(), "survey_ms": snappedf(survey_ms, 0.1), "nav": nav.describe(), "bots": describe_ids().size(), "counts": counts}


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray(["bots  %d places (%d open floor) in %.0f ms, %d links, annotated in %.0f ms%s" % [
		spots.size(), sweep.size(), survey_ms, links_used, annotate_ms, " (cached)" if annotate_cached else ""]])
	lines.append("  did   %s" % str(counts))
	lines.append_array(nav.describe_lines())
	for id: StringName in describe_ids():
		var s := thinking(id)
		lines.append("  %-10s %-9s goal %s" % [String(id), String(s["mode"]), str(s.get("goal", "-"))])
	return lines


## Send a stand-in somewhere for a while (tools and suites).
# native-twin: GSSimMurderMinds.send
func send_to(id: StringName, goal: Vector3, seconds: float) -> void:
	if _minds != null:
		_minds.send(String(id), goal, now() + seconds)
