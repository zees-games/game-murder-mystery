extends GSGameCheckSuite

const MmBots := preload("../game/mm_bots.gd")
const MmConfig := preload("../game/mm_config.gd")
const MmGame := preload("../game/mm_game.gd")
const MmPlayer := preload("../game/mm_player.gd")

## The bots' step round each other and their nearest person (`MmBots.native_people`, gs-sim's GSSimCrowdStep) answer exactly
## as the script does. With no library the native half is skipped; [code]GS_SIM_REQUIRE_NATIVE=1[/code] (CI) fails instead.
## What is compared: docs/comment-notes.md.

const MAP := "mm_practice"
const BOTS := 16
const RATE := 32
const LIVE_TICKS := 1920
const CROWDS := 200

var _entered := 0
var _finished := 0


## A game's own bots, stepping round nobody and near to nobody.
class StubbornBots:
	extends "../game/mm_bots.gd"

	var asked := 0
	var near_asked := 0

	func _step_round_people(_player: MmPlayer, _command: GSFpsCommand, _players: Dictionary) -> void:
		asked += 1

	func _nearest_to(_at: Vector3, _skip: Array, _players: Dictionary) -> MmPlayer:
		near_asked += 1
		return null


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


func _run() -> void:
	print("Murder Mystery native people")
	print("")
	_entered += 1
	print("the library has the crowd step")
	_check(MmBots.native_people, "MmBots.native_people is on without the game turning it on")
	var row: Array = MmBots.NATIVE_SWITCHES[0]
	var owner_script := load(str(row[1])) as Script
	_check(owner_script != null and owner_script.get(StringName(str(row[2]))) is bool, "%s names a bool static that is there" % row[0])
	_finished += 1
	if not GSSim.has(&"crowd_step"):
		print("  gs-sim's crowd_step module is not loaded: the native half is skipped")
		_check(OS.get_environment("GS_SIM_REQUIRE_NATIVE") != "1", "the library is loaded (GS_SIM_REQUIRE_NATIVE=1)")
		_report_sections(_entered, _finished, 1, 3)
		return

	_entered += 1
	await _seeded_crowds()
	_finished += 1
	_entered += 1
	await _live_round()
	_finished += 1
	_entered += 1
	await _script_only()
	_finished += 1
	_report_sections(_entered, _finished, 4, 11)


## Bodies put anywhere in a small room, some dead or watching: every bot asks both ways.
func _seeded_crowds() -> void:
	print("%d seeded crowds: native against the script" % CROWDS)
	var game := await _new_game()
	var bots: MmBots = game.bots
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261223
	var ids: Array = game.players.keys()
	var asked := 0
	var pushed := 0
	var nobody := 0
	var differ: Array[String] = []
	for _crowd in range(CROWDS):
		var room := rng.randf_range(0.5, 6.0)
		for id: StringName in ids:
			var body: MmPlayer = game.players[id]
			body.controller.state.position = Vector3(rng.randf_range(-room, room), rng.randf_range(0.0, 2.5), rng.randf_range(-room, room))
			body.watching = rng.randf() < 0.2
			body.health.alive = rng.randf() > 0.2
		if rng.randf() < 0.1:
			for id: StringName in ids:
				game.players[id].watching = true
		bots._people_bind(game.players)
		for id: StringName in ids:
			var player: MmPlayer = game.players[id]
			var native := GSFpsCommand.new()
			native.yaw = rng.randf_range(-360.0, 360.0)
			native.move = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)).limit_length(1.0)
			var script := GSFpsCommand.new()
			script.yaw = native.yaw
			script.move = native.move
			var wish := native.move
			bots._step_round_people(player, native, game.players)
			bots._step_round_people_script(player, script, game.players)
			asked += 1
			pushed += 1 if script.move != wish else 0
			if native.move != script.move and differ.size() < 6:
				differ.append("step %s, %s" % [native.move, script.move])
			var at := player.controller.state.position
			var skip: Array = [id, ids[rng.randi() % ids.size()], &"nobody"]
			var near := bots._nearest_to(at, skip, game.players)
			var want := bots._nearest_to_script(at, skip, game.players)
			nobody += 1 if want == null else 0
			if near != want and differ.size() < 6:
				differ.append("nearest %s, %s" % [near, want])
	print("  %d asks each, %d steps pushed, %d with nobody near" % [asked, pushed, nobody])
	_check(bots._people_ready, "the bots ask the native table")
	_check(differ.is_empty(), "every answer is the script's", "; ".join(differ))
	_check(pushed > asked / 20 and pushed < asked and nobody > 0 and nobody < asked, "the crowds pushed some and not others", "%d and %d of %d" % [pushed, nobody, asked])
	_drop(game)


## A bot round with people_verify on, the script beside every live answer.
func _live_round() -> void:
	print("a round of %d bots on %s: the script beside every live answer" % [BOTS, MAP])
	MmBots.people_verify = true
	MmBots.native_steps = 0
	MmBots.native_nearest = 0
	MmBots.people_differ = 0
	var game := await _new_game()
	await _play(game, LIVE_TICKS)
	MmBots.people_verify = false
	print("  %d native steps, %d native nearest, %d differed" % [MmBots.native_steps, MmBots.native_nearest, MmBots.people_differ])
	_check(MmBots.native_steps > 1000, "the bots stepped natively", "%d" % MmBots.native_steps)
	_check(MmBots.native_nearest > 100, "and asked for the nearest natively", "%d" % MmBots.native_nearest)
	_check(MmBots.people_differ == 0, "no live answer differed", "%d differed" % MmBots.people_differ)
	_check(not (game.bots as MmBots)._people_ready, "the table is not read outside drive")
	_drop(game)


func _script_only() -> void:
	print("off keeps the script, and an override is the one that runs")
	MmBots.native_people = false
	MmBots.native_steps = 0
	MmBots.native_nearest = 0
	var game := await _new_game()
	await _play(game, 320)
	_check((game.bots as MmBots)._people_table == null and MmBots.native_steps + MmBots.native_nearest == 0, "no native table in script mode")
	_drop(game)
	MmBots.native_people = true
	game = await _new_game()
	var own := StubbornBots.new(game)
	game.bots = own
	await _play(game, 640)
	_check(own.asked > 100 and own.near_asked > 0 and MmBots.native_steps + MmBots.native_nearest == 0, "overridden methods are asked, the native ones are not", "%d, %d, %d" % [own.asked, own.near_asked, MmBots.native_steps + MmBots.native_nearest])
	_drop(game)


func _play(game: MmGame, ticks: int) -> void:
	for _tick in range(ticks):
		game.simulate(1.0 / RATE)
		await get_tree().physics_frame


func _new_game() -> MmGame:
	var config := MmConfig.new()
	config.warmup_seconds = 0.0
	config.intermission_seconds = 2.0
	config.minimum_players = 0
	config.keep_progress = false
	config.map_ids = PackedStringArray([MAP])
	config.seed_value = 4242
	config.round_seconds = 150.0
	config.grace_seconds = 8.0
	var game := MmGame.new()
	game.config = config
	game.tick_rate = RATE
	game.authoritative = true
	game.register_service = false
	add_child(game)
	game.set_physics_process(false)
	await get_tree().physics_frame
	for i in range(BOTS):
		var bot := game.add_player(StringName("u%d" % (900 + i)), "Bot%d" % i)
		bot.is_bot = true
	game.start()
	return game


func _drop(game: MmGame) -> void:
	remove_child(game)
	game.free()
