extends "mm_client_frame.gd"

## What is drawn each frame in hand and on the floor. Path-based base of [code]mm_client.gd[/code], no class_name.


## Where the weapon rests in front of the camera, low and right of the crosshair.
const VIEW_REST := Vector3(0.08, -0.27, -0.42)
## Drawn larger than the world model, or the fists hide it.
const VIEW_SCALE := 1.7
## Metres the weapon lunges forward after an attack; more than the arms reach pulls their shoulders into view.
const JAB := 0.05


## Another weapon is in the hand, or none: built, then placed in the same frame.
func _on_hand_changed(what: String) -> void:
	_build_view_model(what)
	_present_view_model()


## Another weapon is in the hand, or none.
func _build_view_model(what: String) -> void:
	_view_model_of = what
	if _view_model != null and is_instance_valid(_view_model):
		_view_model.queue_free()
	_view_model = null
	if what != "":
		_view_model = MmWeapons.build(StringName(what), 1.0)
		_view_model.scale = Vector3.ONE * VIEW_SCALE
		_view_model.name = "ViewModel"
		camera.add_child(_view_model)
		if what != "gun":
			_view_model.rotation = MmWeapons.view_rotation(StringName(what))
	_hold_in_arms(_view_model, what)


## Puts the first-person arms on the weapon in hand, or away; a shell without them draws the bare weapon.
func _hold_in_arms(weapon: Node3D, what: String) -> void:
	if not MmViewArms.available():
		return
	if view_arms == null:
		if weapon == null:
			return
		view_arms = MmViewArms.new()
		view_arms.name = "ViewArmsYaw"
		add_child(view_arms)
	view_arms.hold(weapon, what, player.view_look(), MmPlayer.BODY_HEIGHT)


## A gun has just hit the floor.
func _build_gun(drop_id: int) -> void:
	var node: Node3D = MmWeapons.build(MmWeapons.GUN, 2.0)
	node.name = "DroppedGun%d" % drop_id
	game.add_child(node)
	_gun_nodes[drop_id] = node
