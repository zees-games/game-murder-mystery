extends "mm_client_present.gd"


## One frame of the free camera: the mouse turn folded in, then the movement keys. Seeded
## from where the camera was on the first frame of a roam, so it starts where the spectator
## looked. The pose is kept in the manager too, so a later hand-over starts from it.
func _fly_free_camera() -> Transform3D:
	if _free_cam == null:
		_free_cam = GSSpectatorFreeCam.new()
		_free_cam.rules = game.spectate_rules
		_free_cam.seed_from(camera.global_transform)

	var sens := deg_to_rad(_sampler.tunables.mouse_sensitivity) if _sampler != null else 0.0025
	_free_cam.look(Vector2(-_roam_look.x, -_roam_look.y) * sens)
	_roam_look = Vector2.ZERO

	var move := Vector3.ZERO

	if _pointer_ours() and not _covered():
		move = Vector3(
			_strength(&"gs_fps_right") - _strength(&"gs_fps_left"),
			_strength(&"gs_fps_jump") - _strength(&"gs_fps_crouch"),
			_strength(&"gs_fps_forward") - _strength(&"gs_fps_back"),
		)

	var pose := _free_cam.step(
		move, _held(&"gs_fps_sprint"), _held(&"gs_fps_walk"), get_process_delta_time()
	)
	var _kept := game.spectate.manager.move_free(String(player.player_id), pose.origin, pose.basis)
	return pose


static func _strength(action: StringName) -> float:
	return Input.get_action_strength(action) if InputMap.has_action(action) else 0.0


func _drive_spectator_camera() -> bool:
	if not is_spectating():
		if camera.get_parent() == self:
			_place_camera()

		if hud != null:
			hud.set_watching("")

		return false

	if camera.get_parent() != self:
		camera.get_parent().remove_child(camera)
		add_child(camera)
		camera.current = true

		if _arm != null and is_instance_valid(_arm):
			_arm.queue_free()
			_arm = null

	# Chase and death cameras pulled out of the house by gs-spectate, given the level.
	var manager: GSSpectatorManager = game.spectate.manager
	if manager != null and manager.camera_world == null and game.physics != null:
		manager.camera_world = camera.get_world_3d()
		manager.camera_mask = game.physics.layer_mask(&"world") | game.physics.layer_mask(&"prop")

	var where := game.spectate.camera_for(player.player_id)

	if game.spectate.is_roaming(player.player_id):
		where = _fly_free_camera()
	else:
		_free_cam = null

	if where != Transform3D.IDENTITY:
		camera.global_transform = where

	if hud != null:
		game.spectate.roam_key = _key(MmBindings.ROAM)
		hud.set_watching(game.spectate.line_for(player.player_id))

	return true


## Everybody's figure of one frame, posed in one native call at the end of [method present_frame].
static var _figures := GSHumanoidFigureBatch.new()


## Everything a frame draws that a tick does not: the netcode's interpolation, every player in
## their shirt (never a side's colour, which would be the secret), every admin beacon. Returns
## how many are shown; static so the net suite drives exactly this. [param first_person] hides [param own]'s body.
static func present_frame(
	p_net: GSNetManager,
	p_game: MmGame,
	own: MmPlayer,
	first_person: bool,
	delta: float,
	alpha: float = -1.0,
	watched: MmPlayer = null
) -> int:
	var networked := p_net != null and p_net.is_running()

	if networked:
		p_net.interpolate_frame(alpha)

	# Your own player is drawn at the clock's render alpha, not the engine's fraction: the clock
	# stretches its ticks while it settles on the server, so the engine's fraction stood the eye
	# still one frame and doubled it the next. Null offline, where each frame is one tick.
	if own != null and own.controller != null:
		own.controller.set(&"render_clock", p_net.clock if networked else null)

	if p_game == null:
		return 0

	var native := MmRoundFrame.native

	if native == null:
		return 0

	return native.frame(
		p_game.players.values(), {}, own, watched, networked, first_person, delta, 2.0, _figures
	)
