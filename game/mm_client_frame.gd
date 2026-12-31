extends "mm_client_platform.gd"

## Start-up and the per-physics-frame input. Path-based base of [code]mm_client.gd[/code], no class_name.


func _ready() -> void:
	# First, before anything can be drawn: the platform puts the loading cover up, held until the
	# player exists and the camera is current, finds the link and reports the cover to the server.
	platform = GSGameClient.new()
	platform.name = "Platform"
	platform.force_offline = force_offline
	platform.spawned_fn = func() -> bool: return player != null and camera != null and camera.is_inside_tree()
	platform.scoreboard_action = MmBindings.SCOREBOARD
	add_child(platform)
	gate = platform.gate

	var config := MmConfig.new()
	var binder := MmConfig.make_binder(config, config_file)
	var loaded := binder.load_layers()

	if not loaded.ok:
		GSLog.warn(CHANNEL, "falling back to defaults", {"why": loaded.error.message})

	link = platform.link as Node
	_offline = platform.offline

	game = MmGame.new()
	game.name = "World"
	game.config = config
	game.config_binder = binder
	game.authoritative = _offline
	game.register_service = _offline
	game.tick_rate = int(ProjectSettings.get_setting("physics/common/physics_ticks_per_second", 64))
	game.draw_world = true
	# Before the world is added: a server-less world lays its first map out in its own _ready.
	_hold_for_maps()
	add_child(game)
	_build_ragdolls()
	_build_blood()

	if MmTouch.wanted():
		_sampler = GSFpsTouchSampler.new(MmPlayer.tunables_for(config))
	else:
		_sampler = GSFpsSampler.new(MmPlayer.tunables_for(config))
	MmPlayer.register_actions(_sampler)

	_build_hud()
	_build_touch()
	_build_killcam()
	_build_chat()
	_build_audio()
	_build_settings()
	_build_map_import()

	if _offline:
		_start_offline()
	else:
		var netted := _build_netcode()
		GSLog.result(CHANNEL, "the netcode", netted)
		if netted.ok and link != null:
			_start_remote_workbench()


## The load gate is [member GSGameClient.gate]: covered, and the local body and the input still,
## until the level is built and the local player and its camera exist. A frozen player is also
## skipped by [method MmPlayer.simulate], which `process_mode` does not stop.


## Swaps the view, where the server's `mp_forceview` allows.
func toggle_view() -> void:
	var wanted := game.view_rules.toggled(third_person)
	if wanted == third_person:
		if hud != null and game.view_rules.refusal() != "":
			hud.shout(game.view_rules.refusal(), 1.6)
		return
	third_person = wanted
	_place_camera()

	if audio != null:
		var _heard := audio.click()


## Map import (gs-map's GSMapImport): a drop on the window or the executable, `--map-path=`, and an "Import a map" row in the
## settings menu. No converted (BSP) maps: this game plays its own map documents (MmMapImport.wire).
func _build_map_import() -> void:
	map_import = GSMapImport.install(self, false)
	MmMapImport.wire(game.catalogue, map_import, func() -> bool: return game.authoritative)
	map_import.said.connect(_say_drop)
	if settings != null:
		var _row := GSMapImport.add_menu_row(settings.menu, map_import)


## One line about a dropped map, in the console (GSMapImport).
func _say_drop(line: String) -> void:
	if chat != null:
		chat.notice(line)
	else:
		GSLog.info(CHANNEL, line)
