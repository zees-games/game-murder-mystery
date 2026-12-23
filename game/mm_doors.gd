extends Node3D

const MmMapDoc := preload("mm_map_doc.gd")
const MmMaterials := preload("mm_materials.gd")
const MmNative := preload("mm_native.gd")

## A map's doors: panels a player opens and shuts with the use key. A door's pose is a pure function of `(open, since)`
## and the tick, so only the use is sent. A static body moved through `PhysicsServer3D` (a kinematic one is a step
## late), on the world layer; a use is refused while any body stands in the panel's way.

const CHANNEL := "mm.doors"

## How far, from the eye, a door can be reached.
const REACH := 2.3

## How many poses along its path a door's sweep is tested at.
const SWEEP_SAMPLES := 7

## Handles, on both faces of a door that is not secret.
const HANDLE_SIZE := Vector3(0.12, 0.04, 0.05)
const HANDLE_TINT := Color(0.18, 0.18, 0.2)

var physics: GSPhysicsLayout = null
var draw_world: bool = false
var tick_rate: int = 64

## One per door, in document order: `{spec, body, open, since, ticks, flip}`. `open` is the side it is going to or is at;
## `since` is the tick it set off, or -1 at rest; `flip` is whether a swinging door went the other way from the document.
## [b]A swinging door opens away from whoever opens it[/b] unless the map says `away: false`, or none could be opened.
var doors: Array[Dictionary] = []

## [method door_for] asks gs-sim's `GSSimDoorReach` (the panels written as each door is posed) when the library has it, to the
## script's bit (`headless_native_doors`); off, or with no library (the web), the script answers. Read when a map is built.
static var native_reach := true
## With the native ask, re-runs the script beside every [method door_for] and counts any difference (an error each); the parity
## suite's live half. Costly: not for play.
static var reach_verify := false
## Asks checked and asks that differed under [member reach_verify].
static var reach_checked := 0
static var reach_differ := 0

## [method near_swing] asks gs-sim's `GSSimDoorReach` (each door's place, written when a map is built) when the library has it,
## to the script's bit (`headless_native_doors`); off, or with no library (the web), the script answers.
static var native_near := true
## With the native ask, re-runs the script beside every [method near_swing] and counts any difference (an error each). On
## with `MM_DOORS_VERIFY=1`. Costly: not for play.
static var near_verify := OS.get_environment("MM_DOORS_VERIFY") == "1"
## Asks checked and asks that differed under [member near_verify].
static var near_checked := 0
static var near_differ := 0

## Which doors to pose, where a panel is, what it sweeps and the bots' door searches are asked of gs-sim's `GSSimDoorState` (the
## specs written when a map is built, a door's state at every use) when the library has it; off (cvar `mm_native_doors`), with no
## library, or with a subclass's own [constant STATE_HOOKS], the script answers.
static var native_state := true
## Runs the script beside every native state answer, counts and logs every difference, and keeps the script's (`MM_DOORS_VERIFY=1`).
static var state_verify := OS.get_environment("MM_DOORS_VERIFY") == "1"
static var state_checked := 0
static var state_differ := 0

## What a subclass may define again and still be asked: any of these keeps the door state in script.
const STATE_HOOKS: PackedStringArray = [
	"fraction", "moving", "is_open", "is_flipped", "flips_for", "panel_transform", "panel_ends", "pose_at", "sweeps", "apply", "reset",
	"set_tick_rate", "near_swing", "on_level",
]

## The native door state, null for the script.
var _state: Object = null
## The native panel table, null for the script; [member _reach_doors] doors long.
var _reach: Variant = null
var _reach_doors := 0
## The native place table for [method near_swing], null for the script; [member _near_doors] doors long.
var _near: Variant = null
var _near_doors := 0


func build(doc: Dictionary) -> void:
	clear()

	for raw: Dictionary in doc.get("doors", []):
		var size := MmMapDoc.v3(raw["size"])
		var body := StaticBody3D.new()
		body.name = "Door%d" % doors.size()
		var shape := CollisionShape3D.new()
		var cube := BoxShape3D.new()
		cube.size = size
		shape.shape = cube
		body.add_child(shape)
		add_child(body)

		if physics != null:
			var _applied := physics.apply_to(body, &"world")

		if draw_world:
			_draw(body, raw, size)

		doors.append({
			"spec": raw, "body": body, "open": bool(raw["open"]), "since": -1, "flip": false,
			"ticks": maxi(1, roundi(float(raw["seconds"]) * float(tick_rate))),
		})

	_reach_reset()
	_near_reset()
	_state_reset()
	pose_at(0)
	GSLog.debug(CHANNEL, "doors built", {"doors": doors.size()})


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	doors.clear()
	_state = null
	_reach_reset()
	_near_reset()


func count() -> int:
	return doors.size()


func _draw(body: StaticBody3D, spec: Dictionary, size: Vector3) -> void:
	var panel := MeshInstance3D.new()
	var mesh := BoxMesh.new()
	mesh.size = size
	panel.mesh = mesh
	panel.material_override = MmMaterials.material(str(spec["mat"]), MmMapDoc.colour(spec["tint"]))
	body.add_child(panel)

	if bool(spec["secret"]) or str(spec["motion"]) == "lift":
		return

	# A handle near the free edge, on both faces: what says "this opens" from across a room.
	var free_edge := -1.0 if str(spec["hinge"]) == "right" else 1.0
	var metal := StandardMaterial3D.new()
	metal.albedo_color = HANDLE_TINT
	metal.metallic = 0.6
	metal.roughness = 0.4

	for face in [-1.0, 1.0]:
		var handle := MeshInstance3D.new()
		var knob := BoxMesh.new()
		knob.size = HANDLE_SIZE
		handle.mesh = knob
		handle.material_override = metal
		handle.position = Vector3(
			free_edge * (size.x * 0.5 - 0.14), -size.y * 0.5 + minf(1.0, size.y * 0.45),
			face * (size.z * 0.5 + HANDLE_SIZE.z * 0.5)
		)
		body.add_child(handle)


# State

## Every door back to how the map has it. The top of every round.
func reset() -> void:
	for index in range(doors.size()):
		var door := doors[index]
		door["open"] = bool((door["spec"] as Dictionary)["open"])
		door["since"] = -1
		door["flip"] = false
		_state_sync(index)


func set_tick_rate(rate: int) -> void:
	tick_rate = maxi(rate, 1)

	for index in range(doors.size()):
		doors[index]["ticks"] = maxi(1, roundi(float((doors[index]["spec"] as Dictionary)["seconds"]) * float(tick_rate)))
		_state_sync(index)


func is_open(index: int) -> bool:
	return bool(doors[index]["open"])


## How far open door [param index] is on [param tick]: 0 shut, 1 open.
func fraction(index: int, tick: int) -> float:
	var door := doors[index]
	var since := int(door["since"])

	if since < 0:
		return 1.0 if bool(door["open"]) else 0.0

	var progress := clampf(float(tick - since) / float(door["ticks"]), 0.0, 1.0)
	return progress if bool(door["open"]) else 1.0 - progress


## Whether door [param index] is still on its way somewhere on [param tick].
func moving(index: int, tick: int) -> bool:
	var since := int(doors[index]["since"])
	return since >= 0 and tick >= since and tick - since < int(doors[index]["ticks"])


## Sets a door off, towards the other side, on [param tick], opening away from [param user]
## (somebody's eyes). What a use does on the server.
func toggle(index: int, tick: int, user: Vector3) -> bool:
	var open := not is_open(index)
	apply(index, open, flips_for(index, user) if open else is_flipped(index), tick)
	GSLog.debug(CHANNEL, "door used", {"door": index, "open": open})
	return open


## Sets a door off towards [param open] on [param tick], swinging the document's way or, with
## [param flip], the other. What a client does when it is told.
func apply(index: int, open: bool, flip: bool, tick: int) -> void:
	if index < 0 or index >= doors.size():
		return

	doors[index]["open"] = open
	doors[index]["flip"] = flip
	doors[index]["since"] = tick
	_state_sync(index)


func is_flipped(index: int) -> bool:
	return bool(doors[index]["flip"])


## Whether door [param index], opened by somebody at [param user], swings the other way from
## its document: the free edge goes away from them.
func flips_for(index: int, user: Vector3) -> bool:
	var spec: Dictionary = doors[index]["spec"]

	if str(spec["motion"]) != "swing" or not bool(spec["away"]):
		return false

	var shut := Transform3D(Basis(Vector3.UP, deg_to_rad(float(spec["yaw"]))), MmMapDoc.v3(spec["at"]))
	var their_side := signf((shut.affine_inverse() * user).z)
	var side := 1.0 if str(spec["hinge"]) == "right" else -1.0

	# The free edge's local z, opened by `angle`, is side * width * sin(angle): it goes to the
	# side the angle's sign times the hinge's says. Away is the other side from the user.
	var goes := signf(side * float(spec["angle"]))
	return their_side != 0.0 and goes == their_side


# Poses

## Where door [param index]'s panel is at [param f] of the way open, as a world transform.
## [param flip] -1 means "as the door is now".
func panel_transform(index: int, f: float, flip: int = -1) -> Transform3D:
	if _state == null or not native_state or index < 0:
		return panel_transform_script(index, f, flip)

	var panel: Transform3D = _state.call(&"panel", index, f, flip)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a panel)

	if state_verify:
		return _verified("panel_transform", index, panel, panel_transform_script(index, f, flip))

	return panel


## [method panel_transform] in script: the fallback, and what the native answer is held to.
func panel_transform_script(index: int, f: float, flip: int = -1) -> Transform3D:
	var spec: Dictionary = doors[index]["spec"]  # perf-lint: allow untyped_array (the script fallback; native runs it)
	var size := MmMapDoc.v3(spec["size"])
	var frame := Transform3D(Basis(Vector3.UP, deg_to_rad(float(spec["yaw"]))), MmMapDoc.v3(spec["at"]))
	var side := 1.0 if str(spec["hinge"]) == "right" else -1.0  # perf-lint: allow string_build (the script fallback; native runs it)

	match str(spec["motion"]):  # perf-lint: allow string_build (the script fallback; native runs it)
		"slide":
			var along := float(spec["travel"]) if float(spec["travel"]) > 0.0 else size.x
			return frame * Transform3D(Basis.IDENTITY, Vector3(side * along * f, 0.0, 0.0))
		"lift":
			var up := float(spec["travel"]) if float(spec["travel"]) > 0.0 else size.y - 0.08
			return frame * Transform3D(Basis.IDENTITY, Vector3(0.0, up * f, 0.0))
		_:
			var hinge := Vector3(side * size.x * 0.5, 0.0, 0.0)
			var flipped := is_flipped(index) if flip < 0 else flip == 1
			var angle := float(spec["angle"]) * (-1.0 if flipped else 1.0)
			var turn := Basis(Vector3.UP, deg_to_rad(angle * f))
			return frame * Transform3D(Basis.IDENTITY, hinge) * Transform3D(turn, Vector3.ZERO) \
				* Transform3D(Basis.IDENTITY, -hinge)


## Door [param index]'s panel at [param f] of the way open as two world points at its middle
## height, `[hinge edge, free edge]`. A bot steps round the free edge of an open panel that
## stands across its way (`MmBots._door_detour`); the hinge edge is against the wall.
func panel_ends(index: int, f: float) -> PackedVector3Array:
	var spec: Dictionary = doors[index]["spec"]
	var half := MmMapDoc.v3(spec["size"]).x * 0.5
	var side := 1.0 if str(spec["hinge"]) == "right" else -1.0
	var frame := panel_transform(index, f)
	return PackedVector3Array([frame * Vector3(side * half, 0.0, 0.0), frame * Vector3(-side * half, 0.0, 0.0)])


## Poses every door for [param tick]. Cheap enough to call every tick: a door at rest is
## written once and skipped after.
func pose_at(tick: int) -> void:
	if _state == null or not native_state:
		pose_at_script(tick)
		return

	var due: PackedInt32Array = _state.call(&"due", tick)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)

	if state_verify:
		due = _verified("pose_at", tick, due, _due_script(tick))

	for index in due:
		_pose(index, fraction(index, tick))


## [method pose_at] in script. The native state has not seen these poses, so it is dropped until the next map.
func pose_at_script(tick: int) -> void:
	_state = null

	for index in range(doors.size()):
		var f := fraction(index, tick)

		if not _is_posed(index, f):
			_pose(index, f)


func _is_posed(index: int, f: float) -> bool:
	var door := doors[index]
	return door.has("posed") and is_equal_approx(float(door["posed"]), f)


func _due_script(tick: int) -> PackedInt32Array:
	var due := PackedInt32Array()

	for index in range(doors.size()):
		if not _is_posed(index, fraction(index, tick)):
			due.append(index)

	return due


func _pose(index: int, f: float) -> void:
	doors[index]["posed"] = f
	_place(doors[index]["body"], panel_transform(index, f))

	if _reach != null:
		_reach_pose(index)


## [member state_verify]: counts one native answer against the script's, logs a difference and gives the script's.
func _verified(what: String, about: int, native: Variant, want: Variant) -> Variant:
	state_checked += 1

	if native != want:
		state_differ += 1
		push_error("MmDoors.%s(%d): native %s, script %s" % [what, about, native, want])  # perf-lint: allow string_build (state_verify only)

	return want


## The native door state for whoever searches the doors (the bots), or null while the script answers.
func bound_state() -> Object:
	return _state if native_state else null


## A native table of how these doors open, or none (no library or an older one, [member native_state] off, no doors, a
## subclass's own rules).
func _state_reset() -> void:
	_state = null
	# A copy, not the constant: naming a row an older gs-sim lacks is a parse error there.
	var modules: Dictionary = GSSim.MODULES  # perf-lint: allow untyped_array (gs-sim's own table)

	if not native_state or doors.is_empty() or not GSSim.has(&"door_state") \
			or MmNative.overridden(self, "mm_doors.gd", STATE_HOOKS, "doors"):
		return

	var rows := PackedFloat64Array()

	for door in doors:
		rows.append_array(build_spec_row(door["spec"]))

	var state: Object = ClassDB.instantiate(modules.get(&"door_state", &""))

	if state == null or not bool(state.call(&"set_specs", rows)):  # perf-lint: allow dynamic_call (once a map)
		return

	_state = state

	for index in range(doors.size()):
		_state_sync(index)


## One door of the document as GSSimDoorState.set_specs reads it.
static func build_spec_row(spec: Dictionary) -> PackedFloat64Array:  # perf-lint: allow untyped_array (a door of the map document)
	var motion := str(spec["motion"])
	var row := PackedFloat64Array(spec["at"] as Array)
	row.append_array(PackedFloat64Array(spec["size"] as Array))
	row.append_array(PackedFloat64Array([
		spec["yaw"], spec["angle"], spec["travel"],
		1.0 if str(spec["hinge"]) == "right" else -1.0,
		1.0 if motion == "slide" else (2.0 if motion == "lift" else 0.0),
		1.0 if bool(spec["away"]) else 0.0,
	]))
	return row


## Door [param index]'s last use into the native state: after every change of it.
func _state_sync(index: int) -> void:
	if _state != null:
		var door := doors[index]
		_state.call(&"set_state", index, door["open"], door["flip"], door["since"], door["ticks"])  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a use)


static func _place(body: Node3D, at: Transform3D) -> void:
	body.transform = at

	if body is CollisionObject3D and body.is_inside_tree():
		PhysicsServer3D.body_set_state(
			(body as CollisionObject3D).get_rid(), PhysicsServer3D.BODY_STATE_TRANSFORM,
			body.global_transform
		)


# Asking

## Which door somebody at [param eyes] looking along [param aim] would use: the nearest whose panel, where it was last
## posed, is within reach and in front of them. -1 for none. [b]Where it was posed, not where the tick says[/b]: a
## client never ticks the world, so the HUD asking with another tick would prompt for a door that is not there.
func door_for(eyes: Vector3, aim: Vector3, reach: float = REACH) -> int:
	if _reach == null or not native_reach or _reach_doors != doors.size():
		return door_for_script(eyes, aim, reach)

	var index: int = _reach.door_for(eyes, aim, reach)

	if reach_verify:
		reach_checked += 1
		var want := door_for_script(eyes, aim, reach)

		if want != index:
			reach_differ += 1
			push_error("MmDoors.door_for: native %d, script %d (eyes %s, aim %s, reach %s)" % [index, want, eyes, aim, reach])
			return want

	return index


## [method door_for] in script: the fallback, and what the native ask is held to.
func door_for_script(eyes: Vector3, aim: Vector3, reach: float = REACH) -> int:
	var best := -1
	var closest := reach

	for index in range(doors.size()):
		var frame := (doors[index]["body"] as Node3D).transform
		var size := MmMapDoc.v3((doors[index]["spec"] as Dictionary)["size"])
		var local := frame.affine_inverse() * eyes
		var nearest := frame * Vector3(
			clampf(local.x, -size.x * 0.5, size.x * 0.5),
			clampf(local.y, -size.y * 0.5, size.y * 0.5),
			clampf(local.z, -size.z * 0.5, size.z * 0.5)
		)
		var to := nearest - eyes
		var distance := to.length()

		if distance >= closest:
			continue

		# In front: within about sixty degrees of where they look, or close enough to touch.
		if distance > 0.6 and aim.normalized().dot(to / distance) < 0.5:
			continue

		closest = distance
		best = index

	return best


## The swinging doors on the storey of [param at] (their foot less than [param below] under the feet, their head more than
## [param above] over them; see [method on_level]) whose centre is within [param radius] flat, in document order: the few
## a walk past [param at] need asking about.
func near_swing(at: Vector3, radius: float, below: float, above: float) -> PackedInt32Array:
	if _near == null or not native_near or _near_doors != doors.size():
		return near_swing_script(at, radius, below, above)

	var found: PackedInt32Array = _near.near_swing(at, radius, below, above)

	if near_verify:
		near_checked += 1
		var want := near_swing_script(at, radius, below, above)

		if want != found:
			near_differ += 1
			push_error("MmDoors.near_swing: native %s, script %s (at %s, radius %s, below %s, above %s)" % [found, want, at, radius, below, above])
			return want

	return found


## [method near_swing] in script: the fallback, and what the native ask is held to.
func near_swing_script(at: Vector3, radius: float, below: float, above: float) -> PackedInt32Array:
	var found := PackedInt32Array()

	for index in range(doors.size()):
		var spec: Dictionary = doors[index]["spec"]

		if str(spec["motion"]) != "swing":
			continue

		var c: Array = spec["at"]

		if not on_level(spec, at, below, above) or Vector2(float(c[0]) - at.x, float(c[2]) - at.z).length() > radius:
			continue

		found.append(index)

	return found


## Whether a door's panel is on the storey of somebody at [param at]: its foot less than [param below] under their feet
## and its head more than [param above] over them (the bots: a step and a crouched body). A flat distance alone counted a
## door over a bot's head (`headless_bots` round 30).
static func on_level(spec: Dictionary, at: Vector3, below: float, above: float) -> bool:
	var c: Array = spec["at"]
	var half := float((spec["size"] as Array)[1]) * 0.5
	return float(c[1]) - half - at.y < below and float(c[1]) + half - at.y > above


## A native panel table for these doors, or none (no library, [member native_reach] off, no doors). Every door is unposed
## until [method pose_at] writes it, which [method build] does at once.
func _reach_reset() -> void:
	_reach = null
	_reach_doors = 0

	if not native_reach or doors.is_empty() or not GSSim.has(&"doors"):
		return

	_reach = ClassDB.instantiate(&"GSSimDoorReach")
	_reach.resize(doors.size())
	_reach_doors = doors.size()


## A native place table for [method near_swing], or none (no library, [member native_near] off, no doors).
func _near_reset() -> void:
	_near = null
	_near_doors = 0

	if not native_near or doors.is_empty() or not GSSim.has(&"doors"):
		return

	var places := PackedFloat64Array()
	var swing := PackedByteArray()

	for door in doors:
		var spec: Dictionary = door["spec"]
		var c: Array = spec["at"]
		places.append(float(c[0]))
		places.append(float(c[1]))
		places.append(float(c[2]))
		places.append(float((spec["size"] as Array)[1]) * 0.5)
		swing.append(1 if str(spec["motion"]) == "swing" else 0)

	_near = ClassDB.instantiate(&"GSSimDoorReach")
	if not _near.has_method(&"set_spots"):
		_near = null	# a library older than gs-sim v0.2.9 (the pin): the script answers
		return
	_near.set_spots(places, swing)
	_near_doors = int(_near.spot_count())


## Door [param index]'s panel, as the script reads it in [method door_for_script], into the native table.
func _reach_pose(index: int) -> void:
	var frame := (doors[index]["body"] as Node3D).transform
	_reach.set_door(index, frame, frame.affine_inverse(), MmMapDoc.v3((doors[index]["spec"] as Dictionary)["size"]))


## Whether a standing body whose feet are at [param feet] is anywhere door [param index]'s
## panel passes through between [param from] and [param to] of the way open.
## [param flip] as in [method panel_transform].
func sweeps(index: int, feet: Vector3, radius: float, height: float, from: float, to: float,
		flip: int = -1) -> bool:
	if _state == null or not native_state or index < 0:
		return sweeps_script(index, feet, radius, height, from, to, flip)

	var swept := bool(_state.call(&"sweeps", index, feet, radius, height, from, to, flip))  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a body)

	if state_verify:
		return _verified("sweeps", index, swept, sweeps_script(index, feet, radius, height, from, to, flip))

	return swept


## [method sweeps] in script: the fallback, and what the native answer is held to.
func sweeps_script(index: int, feet: Vector3, radius: float, height: float, from: float, to: float,
		flip: int = -1) -> bool:
	var size := MmMapDoc.v3((doors[index]["spec"] as Dictionary)["size"])

	for step in range(SWEEP_SAMPLES):
		var f := lerpf(from, to, float(step) / float(SWEEP_SAMPLES - 1))
		var frame := panel_transform(index, f, flip)
		var bottom := frame.affine_inverse() * feet
		var top := frame.affine_inverse() * (feet + Vector3(0.0, height, 0.0))

		# The capsule's axis, in the panel's frame, against the panel grown by the radius.
		var low := minf(bottom.y, top.y)
		var high := maxf(bottom.y, top.y)

		if high < -size.y * 0.5 or low > size.y * 0.5:
			continue

		if absf(bottom.x) < size.x * 0.5 + radius and absf(bottom.z) < size.z * 0.5 + radius:
			return true

	return false


func name_of(index: int) -> String:
	var name := str((doors[index]["spec"] as Dictionary)["name"])
	return name if name != "" else "door %d" % index


func describe_lines() -> PackedStringArray:
	var lines := PackedStringArray()

	for index in range(doors.size()):
		var door := doors[index]
		lines.append("%-3d %-24s %-5s %s%s" % [
			index, name_of(index), str((door["spec"] as Dictionary)["motion"]),
			"open" if bool(door["open"]) else "shut",
			"" if int(door["since"]) < 0 else "  (since tick %d)" % int(door["since"]),
		])

	return lines
