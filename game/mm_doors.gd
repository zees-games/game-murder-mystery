extends Node3D

const MmMapDoc := preload("mm_map_doc.gd")
const MmMaterials := preload("mm_materials.gd")

## A map's doors: panels a player opens and shuts with the use key. A door's pose is a pure function of `(open, since)`
## and the tick, so only the use is sent. A static body moved through `PhysicsServer3D` (a kinematic one is a step
## late), on the world layer; a use is refused while any body stands in the panel's way.

const CHANNEL := "mm.doors"

## How far, from the eye, a door can be reached.
const REACH := 2.3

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

## Each door's body, in [member doors]' order.
var _bodies: Array[Node3D] = []
## gs-sim's GSSimDoorState: how each door opens and its last use.
var _state: Object = null
## gs-sim's GSSimDoorReach of the panels where they were last posed.
var _reach: Variant = null
## gs-sim's GSSimDoorReach of the doors' places, for [method near_swing].
var _near: Variant = null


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

		_bodies.append(body)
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
	_bodies.clear()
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
	return float(_state.call(&"fraction", index, tick)) if _state != null else 0.0  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a use)


## Whether door [param index] is still on its way somewhere on [param tick].
func moving(index: int, tick: int) -> bool:
	return _state != null and bool(_state.call(&"moving", index, tick))  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a use)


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
	return _state != null and bool(_state.call(&"flips_for", index, user))  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a use)


# Poses

## Where door [param index]'s panel is at [param f] of the way open, as a world transform.
## [param flip] -1 means "as the door is now".
func panel_transform(index: int, f: float, flip: int = -1) -> Transform3D:
	if _state == null:
		return Transform3D.IDENTITY

	return _state.call(&"panel", index, f, flip)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a panel)


## Poses every door for [param tick]. Cheap enough to call every tick: a door at rest is
## written once and skipped after.
func pose_at(tick: int) -> void:
	if _state != null:
		_state.call(&"pose", tick, _bodies, _reach)  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a tick)


## The native door state for whoever searches the doors (the bots), or null with no doors.
func bound_state() -> Object:
	return _state


## The table of how these doors open, or none with no doors.
func _state_reset() -> void:
	_state = null

	if doors.is_empty():
		return

	if not GSSim.has(&"door_state"):
		push_error("MmDoors: gs-sim is missing; no door can move")
		return

	var rows := PackedFloat64Array()

	for door in doors:
		rows.append_array(build_spec_row(door["spec"]))

	var state: Object = ClassDB.instantiate(GSSim.MODULES[&"door_state"])

	if not bool(state.call(&"set_specs", rows)):  # perf-lint: allow dynamic_call (once a map)
		push_error("MmDoors: gs-sim refused the doors of this map")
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


# Asking

## Which door somebody at [param eyes] looking along [param aim] would use: the nearest whose panel, where it was last
## posed, is within reach and in front of them. -1 for none. [b]Where it was posed, not where the tick says[/b]: a
## client never ticks the world, so the HUD asking with another tick would prompt for a door that is not there.
func door_for(eyes: Vector3, aim: Vector3, reach: float = REACH) -> int:
	return int(_reach.door_for(eyes, aim, reach)) if _reach != null else -1


## The swinging doors on the storey of [param at] (their foot less than [param below] under the feet, their head more than
## [param above] over them) whose centre is within [param radius] flat, in document order: the few
## a walk past [param at] need asking about.
func near_swing(at: Vector3, radius: float, below: float, above: float) -> PackedInt32Array:
	return _near.near_swing(at, radius, below, above) if _near != null else PackedInt32Array()


## The panel table of these doors, or none with no doors. Every door is unposed
## until [method pose_at] writes it, which [method build] does at once.
func _reach_reset() -> void:
	_reach = null

	if doors.is_empty() or not GSSim.has(&"doors"):
		return

	_reach = ClassDB.instantiate(&"GSSimDoorReach")
	_reach.resize(doors.size())


## A native place table for [method near_swing], or none with no doors.
func _near_reset() -> void:
	_near = null

	if doors.is_empty() or not GSSim.has(&"doors"):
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
	_near.set_spots(places, swing)


## Whether a standing body whose feet are at [param feet] is anywhere door [param index]'s
## panel passes through between [param from] and [param to] of the way open.
## [param flip] as in [method panel_transform].
func sweeps(index: int, feet: Vector3, radius: float, height: float, from: float, to: float,
		flip: int = -1) -> bool:
	return _state != null and bool(_state.call(&"sweeps", index, feet, radius, height, from, to, flip))  # perf-lint: allow dynamic_call (gs-sim is asked by name; one call a body)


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
