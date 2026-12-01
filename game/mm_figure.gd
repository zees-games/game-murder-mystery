extends GSPlayerFigure

## What somebody ELSE looks like: the family's default other player ([GSPlayerFigure]) in this round's shirt, with
## what is in their hand and the blood on them. Client side only, top level, placed by `MmClient.present_frame`. The
## shirt is per round, not a side; only a drawn weapon ([method hold]) and late blood ([method bleed]) show a murderer.

const MmWeapons := preload("mm_weapons.gd")

const HELD_SCALE := 1.5

## How much of the shirt colour goes on the top: all of it.
const TEAM_TINT := 1.0

## What the hand shows now (an MmPlayer ARMED_ value) and the weapon id, and the node drawn.
var armed: int = 0
var weapon_id: StringName = &""
var _held: Node3D = null

## How many blood spots are drawn, and the node holding them.
var blood: int = 0
var _blood: Node3D = null

## Where the spots go, on the torso and the legs, in the figure's space at a 1.8 m height
## (front is -z). The first few are the chest, so the first stage is the one seen face on.
const SPOTS := [
	Vector3(0.06, 1.18, -0.17), Vector3(-0.08, 1.05, -0.17), Vector3(0.1, 0.92, -0.16),
	Vector3(-0.02, 1.3, -0.15), Vector3(-0.12, 1.22, -0.16), Vector3(0.04, 0.98, 0.17),
	Vector3(0.12, 0.6, -0.12), Vector3(-0.1, 0.45, -0.12), Vector3(0.2, 1.1, -0.05),
	Vector3(-0.2, 1.0, -0.05), Vector3(0.0, 1.12, 0.17), Vector3(-0.06, 0.7, -0.12),
]


func _init() -> void:
	team_tint = TEAM_TINT
	channel = "mm.figure"


## A rebuilt person has a new hand: what hung off the old one went with it, and the blood is redone.
func _built(_look_used: GSHumanoidLook) -> void:
	armed = -1
	_held = null
	if _blood != null and is_instance_valid(_blood):
		_blood.queue_free()
	_blood = null
	blood = 0


## Shows [param what] (an MmPlayer ARMED_ value) in the hand: the weapon [param weapon]'s
## shape, the gun, or nothing. A holstered weapon is nothing, which is the point.
func hold(what: int, weapon: StringName) -> void:
	if what == armed and weapon == weapon_id:
		return
	armed = what
	weapon_id = weapon
	if _held != null and is_instance_valid(_held):
		_held.queue_free()
	_held = null
	if person == null:
		return
	person.set_hold(GSHumanoidFigure.Hold.GUN if what == 2 else (
		GSHumanoidFigure.Hold.MELEE if what == 1 else GSHumanoidFigure.Hold.NONE))
	if what == 0:
		return
	var hand := person.attachment(&"right_hand")
	if hand == null:
		return
	_held = MmWeapons.build(MmWeapons.GUN if what == 2 else weapon)
	if what == 1:
		# A blade held forward of the fist, not up the forearm.
		_held.rotation = Vector3(-PI * 0.5, 0.0, 0.0)
	# Drawn larger than life so the blade reads at the distance a victim sees it from.
	_held.scale = Vector3.ONE * HELD_SCALE
	hand.add_child(_held)


## A swing or a shot, drawn over whatever the legs do.
func strike() -> void:
	if person != null:
		person.swing(GSHumanoidClips.STAB if armed == 1 else &"")


## Draws [param stage] blood spots, growing from the chest out.
func bleed(stage: int) -> void:
	if stage == blood:
		return
	blood = stage
	if _blood != null and is_instance_valid(_blood):
		_blood.queue_free()
	_blood = null
	if stage <= 0 or person == null:
		return
	_blood = Node3D.new()
	_blood.name = "Blood"
	add_child(_blood)
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.45, 0.02, 0.02)
	mat.roughness = 0.35
	var spots := mini(stage * 3, SPOTS.size())
	for i in range(spots):
		var mesh := MeshInstance3D.new()
		var ball := SphereMesh.new()
		var size := 0.05 + 0.025 * float((i * 7) % 3)
		ball.radius = size
		ball.height = size * 2.0
		ball.radial_segments = 8
		ball.rings = 4
		ball.material = mat
		mesh.mesh = ball
		var at: Vector3 = SPOTS[i]
		mesh.position = at * (person.height / 1.8)
		# Flattened against the body: a stain, not a bead.
		mesh.scale = Vector3(1.0, 1.0, 0.25) if absf(at.z) > 0.1 else Vector3(0.25, 1.0, 1.0)
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_blood.add_child(mesh)


## What is in the hand now, for a death that drops it as a prop. Null when nothing is drawn.
func held_node() -> Node3D:
	return _held if _held != null and is_instance_valid(_held) else null


func describe() -> Dictionary:
	var out := super()
	out["armed"] = armed
	out["blood"] = blood
	return out
