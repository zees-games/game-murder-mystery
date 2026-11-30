extends Node3D

const MmMapDoc := preload("mm_map_doc.gd")
const MmMaterials := preload("mm_materials.gd")
const MmProps := preload("mm_props.gd")
const MmDoors := preload("mm_doors.gd")

## A map document, built: the building, furniture, lights and sky. A server builds only what collides; a client also
## draws, boxes batched by material and twelve-metre chunk (at most eight lamps per mesh) and props as MultiMeshes.
## A prop's collision is its catalogue pieces, so bots, shots and players agree on the sofa.

const CHANNEL := "mm.map"

## gs-lighting's contact shade, loaded by path (API 4): see [method _add_contact_shade].
const CONTACT_SHADE_SCRIPT := "res://addons/gs_lighting/runtime/gs_contact_shade.gd"

## Metres of world one batched mesh covers. See the class notes.
const CHUNK := 12.0

## Most box shapes one static body holds; past it the boxes go on another body under the solid one. Godot frees a
## body's shapes one at a time, each walking all the others, so one body of 65,000 boxes (a converted Playlot map)
## took four minutes to free; bodies of this many free in well under a second all told. 0 = no limit, one body.
const SOLID_SHAPES_PER_BODY := 256
const SOLID_PART := &"SolidPart"

## A shot's impact closer than this to a prop's box counts as hitting it: a bullet stops on the
## surface, and a point exactly on a face is outside a strict test half the time.
const HIT_MARGIN := 0.06

signal built()

var physics: GSPhysicsLayout = null

## The catalogue every prop's size and model come from.
var catalogue: MmProps = null

## Whether this machine draws anything: a client does, a server does not.
var draw_world: bool = false

## The normalised document this was built from.
var doc: Dictionary = {}

## Every prop in the map: `{id, transform, size, shapes}`. The transform's origin is the middle
## of the prop's footprint on the floor.
var props: Array[Dictionary] = []

## The doors, which move: their own node, because everything else here never does.
var doors: MmDoors = null

## The tick rate a door's seconds are counted in. Set by the game before it builds.
var tick_rate: int = 64

## The map's toys (gs-props' [GSPropBodyBox]): balls, swings, see-saws, switches. Simulated
## where [member authoritative], posed from snapshots elsewhere; under the game's `sv_toys*`
## [member toy_rules]. Set by the game before it builds.
var toys: GSPropBodyBox = null
var authoritative: bool = true
var toy_rules: GSPropBodyRules = null
var gravity: float = 20.0

## The converted map's displacement ground (the document's `terrain`), or null.
var terrain: GSMapTerrain = null
var _solid: StaticBody3D = null
## The body the next solid box goes on: [member _solid], then a fresh one under it each [constant SOLID_SHAPES_PER_BODY] boxes.
var _solid_part: StaticBody3D = null
var _solid_part_shapes := 0
var _furniture: StaticBody3D = null
var _drawn: Node3D = null
## The boxes the contact shade is built from, gathered by the box and furniture builders.
var _shade_boxes: Array = []
var _environment: WorldEnvironment = null
var _sun: DirectionalLight3D = null
## The map's snow or rain (a gs-weather node), when its document has a `weather` block.
var _weather: GSWeather = null

## Source units to metres, which gs-lighting's fog distances are written in.
const METRES_PER_UNIT := 0.01905
var _bounds: AABB = AABB()
var _missing: PackedStringArray = PackedStringArray()


func id() -> StringName:
	return StringName(str(doc.get("id", "")))


## Builds [param p_doc], which [MmMapDoc.validate] has already normalised.
func build(p_doc: Dictionary) -> GSResult:
	clear()
	doc = p_doc

	_solid = StaticBody3D.new()
	_solid.name = "Solid"
	add_child(_solid)
	_put_on(_solid, &"world")

	_furniture = StaticBody3D.new()
	_furniture.name = "Furniture"
	add_child(_furniture)
	_put_on(_furniture, &"prop")

	if draw_world:
		_drawn = Node3D.new()
		_drawn.name = "Drawn"
		add_child(_drawn)

	_build_boxes()
	_build_terrain()
	_build_props()
	_add_contact_shade(_shade_boxes)
	_shade_boxes = []

	doors = MmDoors.new()
	doors.name = "Doors"
	doors.physics = physics
	doors.draw_world = draw_world
	doors.tick_rate = tick_rate
	add_child(doors)
	doors.build(doc)

	_build_toys()

	if draw_world:
		_build_lights()
		_build_environment()

	if not _missing.is_empty():
		GSLog.warn(CHANNEL, "a map names props this server's catalogue does not have; they are left out", {
			"map": String(id()), "missing": ", ".join(_missing),
		})

	GSLog.debug(CHANNEL, "built a map", {
		"id": String(id()), "boxes": (doc["boxes"] as Array).size(), "props": props.size(),
	})
	built.emit()
	return GSResult.success(null)


func clear() -> void:
	for child in get_children():
		remove_child(child)
		child.queue_free()

	props.clear()
	_missing.clear()
	_bounds = AABB()
	terrain = null
	_solid = null
	_solid_part = null
	_solid_part_shapes = 0
	_furniture = null
	doors = null
	toys = null
	_drawn = null
	_environment = null
	_sun = null
	_weather = null


## The toys, on their own layers: a loose one (ball, barrel) on `toy`, which people walk through and push
## (`MmGame._advance_toys`); one somebody stands on (see-saw, roundabout) on `prop`, a wall to a person; and their
## footprints on `footprint`, which nothing collides with and a bot's walkable mesh is baked round.
func _build_toys() -> void:
	toys = GSPropBodyBox.new()
	toys.name = "Toys"
	toys.authoritative = authoritative
	toys.draw = draw_world
	if toy_rules != null:
		toys.rules = toy_rules
	toys.gravity = gravity
	toys.kill_y = kill_height()
	if physics != null:
		toys.loose_layer = physics.layer_mask(&"toy")
		toys.loose_mask = physics.collision_mask(&"toy")
		toys.solid_layer = physics.layer_mask(&"prop")
		toys.solid_mask = physics.collision_mask(&"prop")
		toys.footprint_layer = physics.layer_mask(&"footprint")
		toys.aim_mask = physics.layer_mask(&"world") | physics.layer_mask(&"prop") | physics.layer_mask(&"toy")
	add_child(toys)
	var built := toys.build(doc.get("toys", []))
	if not built.ok:
		GSLog.warn(CHANNEL, "a map's toys would not build", {"map": String(id()), "why": built.error.message})


func _put_on(body: CollisionObject3D, layer: StringName) -> void:
	if physics == null:
		return

	var applied := physics.apply_to(body, layer)

	if not applied.ok:
		GSLog.warn(CHANNEL, "a map body could not be put on its layer", {"layer": String(layer)})


# Building

## The displacement ground: one triangle shape in the world body, and a mesh when drawing.
func _build_terrain() -> void:
	if not doc.has("terrain"):
		return
	var res := GSMapTerrain.from_dict(doc["terrain"])
	if not res.ok:
		GSLog.warn(CHANNEL, "a map's terrain would not read; it has no ground there", {"map": String(id()), "error": str(res)})
		return
	terrain = res.value
	var shape := CollisionShape3D.new()
	shape.name = "Terrain"
	shape.shape = terrain.build_shape()
	shape.set_meta(&"surface", terrain.mat)
	_solid.add_child(shape)
	var box := terrain.bounds()
	_bounds = box if _bounds == AABB() else _bounds.merge(box)
	if not draw_world:
		return
	var mesh := MeshInstance3D.new()
	mesh.name = "Boxes_terrain"
	mesh.mesh = terrain.build_mesh()
	mesh.material_override = MmMaterials.material(terrain.mat if terrain.mat != "" else "grass", MmMapDoc.colour((doc["terrain"] as Dictionary).get("tint", [1, 1, 1])))
	_drawn.add_child(mesh)


## The body a new solid box goes on (see [constant SOLID_SHAPES_PER_BODY]).
func _solid_body_for_box() -> StaticBody3D:
	if _solid_part == null:
		_solid_part = _solid
		_solid_part_shapes = 0
	elif SOLID_SHAPES_PER_BODY > 0 and _solid_part_shapes >= SOLID_SHAPES_PER_BODY:
		_solid_part = StaticBody3D.new()
		_solid_part.name = SOLID_PART
		_solid.add_child(_solid_part)
		_put_on(_solid_part, &"world")
		_solid_part_shapes = 0
	_solid_part_shapes += 1
	return _solid_part


func _build_boxes() -> void:
	var batches := {}
	var any := false

	for box: Dictionary in doc["boxes"]:
		var size := MmMapDoc.v3(box["size"])
		var at := MmMapDoc.v3(box["at"])
		var frame := Transform3D(_box_basis(box), at)

		var corner := AABB(at - size * 0.5, size)
		_bounds = corner if not any else _bounds.merge(corner)
		any = true

		if bool(box.get("solid", true)):
			var shape := CollisionShape3D.new()
			var cube := BoxShape3D.new()
			cube.size = size
			shape.shape = cube
			shape.transform = frame
			# What a footstep on it sounds like (gs-audio's GSAudioFootsteps reads the hit
			# shape's meta; "stone", "hedge", "fabric" and the rest fold onto its surfaces).
			shape.set_meta(&"surface", str(box.get("mat", "")))
			_solid_body_for_box().add_child(shape)

		if not draw_world or not bool(box.get("visible", true)):
			continue

		var tint := MmMapDoc.colour(box.get("tint", [1, 1, 1]))
		var cell := Vector2i(floori(at.x / CHUNK), floori(at.z / CHUNK))
		var solid := bool(box.get("solid", true))
		# Solid and painted boxes are never batched together: a batch of floor paint or water is
		# opted out of the collision audit as a whole, and must not hide a solid box's mesh.
		var key := "%s|%s|%d|%d|%s" % [str(box["mat"]), tint.to_html(), cell.x, cell.y, solid]

		if not batches.has(key):
			var tool := SurfaceTool.new()
			tool.begin(Mesh.PRIMITIVE_TRIANGLES)
			batches[key] = {"tool": tool, "mat": str(box["mat"]), "tint": tint, "solid": solid}

		_add_box((batches[key] as Dictionary)["tool"], frame, size)
		if not MmMaterials.is_transparent(str(box["mat"])):
			_shade_boxes.append({"transform": frame, "size": size})

	for key: String in batches:
		var batch: Dictionary = batches[key]
		var tool: SurfaceTool = batch["tool"]
		var mesh := MeshInstance3D.new()
		mesh.name = "Boxes"
		if not bool(batch["solid"]):
			# Floor paint, water, a light fitting, embers in a hearth: drawn on purpose and
			# walked over or through (gs-core GSCollisionAudit).
			mesh.set_meta(&"gs_no_collision", true)
		mesh.mesh = tool.commit()
		mesh.material_override = MmMaterials.material(batch["mat"], batch["tint"])
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF \
			if MmMaterials.is_transparent(batch["mat"]) else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		_drawn.add_child(mesh)


## Six faces of a box, outward normals, into [param tool]. No UVs: every surface material is
## mapped in world space.
static func _add_box(tool: SurfaceTool, frame: Transform3D, size: Vector3) -> void:
	var h := size * 0.5
	var faces := [
		[Vector3.RIGHT, Vector3(h.x, -h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, -h.y, h.z)],
		[Vector3.LEFT, Vector3(-h.x, -h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, h.y, -h.z), Vector3(-h.x, -h.y, -h.z)],
		[Vector3.UP, Vector3(-h.x, h.y, -h.z), Vector3(-h.x, h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(h.x, h.y, -h.z)],
		[Vector3.DOWN, Vector3(-h.x, -h.y, h.z), Vector3(-h.x, -h.y, -h.z), Vector3(h.x, -h.y, -h.z), Vector3(h.x, -h.y, h.z)],
		[Vector3.BACK, Vector3(h.x, -h.y, h.z), Vector3(h.x, h.y, h.z), Vector3(-h.x, h.y, h.z), Vector3(-h.x, -h.y, h.z)],
		[Vector3.FORWARD, Vector3(-h.x, -h.y, -h.z), Vector3(-h.x, h.y, -h.z), Vector3(h.x, h.y, -h.z), Vector3(h.x, -h.y, -h.z)],
	]

	for face: Array in faces:
		var normal: Vector3 = frame.basis * (face[0] as Vector3)
		var a: Vector3 = frame * (face[1] as Vector3)
		var b: Vector3 = frame * (face[2] as Vector3)
		var c: Vector3 = frame * (face[3] as Vector3)
		var d: Vector3 = frame * (face[4] as Vector3)

		# Godot's front face winds so that (b - a) x (c - a) points AGAINST the normal (measured against BoxMesh's
		# own arrays). The corners above go round the other way, so each triangle is emitted reversed; the other
		# order is a map drawn inside out, every wall invisible from the room it bounds.
		for v: Vector3 in [a, c, b, a, d, c]:
			tool.set_normal(normal)
			tool.add_vertex(v)


## Whether map furniture [param prop_id] casts a contact shade: only a furniture-kit block (cabinet, counter, fridge)
## that collides as its box and stands upright, so the shade is where its foot is. A piece-built prop (chair, table,
## tree) is open underneath. Nothing here moves, so the one mesh built at load never outlives what cast it. See docs/design.md#colour-and-light.
func _shades_floor(prop_id: StringName, raw: Dictionary) -> bool:
	if catalogue == null or not catalogue.pieces_of(prop_id).is_empty():
		return false
	if str(catalogue.entry(prop_id).get("kit", "")) != "furniture":
		return false
	return is_zero_approx(float(raw.get("pitch", 0.0))) and is_zero_approx(float(raw.get("roll", 0.0)))


## gs-lighting's contact shade (API 4) where a box meets the floor, a wall or another box, since the Compatibility
## renderer has no ambient occlusion. Glass and water neither cast nor take one; doors and secret panels are not boxes
## here. By path, behind the level, so a client shell older than the helper still runs the map without it.
func _add_contact_shade(boxes: Array) -> void:
	if boxes.is_empty() or _drawn == null or GSAddonApi.build_level("gs_lighting") < 4 \
			or not ResourceLoader.exists(CONTACT_SHADE_SCRIPT):
		return
	var shade: Variant = (load(CONTACT_SHADE_SCRIPT) as GDScript).call(&"node", boxes)
	if shade is MeshInstance3D and (shade as MeshInstance3D).mesh != null:
		(shade as Node).name = "ContactShade"
		_drawn.add_child(shade)
	elif shade is Node:
		(shade as Node).free()


func _build_props() -> void:
	var by_id := {}

	for raw: Dictionary in doc["props"]:
		var prop_id := StringName(str(raw["id"]))

		if catalogue == null or not catalogue.has(prop_id):
			if not _missing.has(String(prop_id)):
				_missing.append(String(prop_id))
			continue

		var size := catalogue.size_of(prop_id)
		var basis := Basis.from_euler(Vector3(
			deg_to_rad(float(raw.get("pitch", 0.0))),
			deg_to_rad(float(raw.get("yaw", 0.0))),
			deg_to_rad(float(raw.get("roll", 0.0)))
		), EULER_ORDER_YXZ)
		var frame := Transform3D(basis, MmMapDoc.v3(raw["at"]))

		var shapes: Array = []

		for part: Array in catalogue.shapes_of(prop_id):
			var shape := CollisionShape3D.new()
			shape.shape = part[0]
			shape.transform = frame * (part[1] as Transform3D)
			shape.set_meta(&"mm_prop", props.size())
			_furniture.add_child(shape)
			shapes.append(shape)

		props.append({"id": prop_id, "transform": frame, "size": size, "shapes": shapes})

		if draw_world and _shades_floor(prop_id, raw):
			# Its box casts and takes none: bands on a cabinet's own sides would float off its model.
			_shade_boxes.append({"transform": frame.translated_local(Vector3(0.0, size.y * 0.5, 0.0)),
				"size": size, "casts": true, "shaded": false})

		if draw_world:
			if not by_id.has(prop_id):
				by_id[prop_id] = []
			(by_id[prop_id] as Array).append(frame)

	if not draw_world:
		return

	for prop_id: StringName in by_id:
		var frames: Array = by_id[prop_id]
		var parts := catalogue.parts(prop_id)

		if parts.is_empty():
			for frame: Transform3D in frames:
				var stand_in := catalogue.instance(prop_id)
				stand_in.transform = frame
				_drawn.add_child(stand_in)
			continue

		for part: Array in parts:
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.mesh = part[0]
			multi.instance_count = frames.size()

			for i in range(frames.size()):
				multi.set_instance_transform(i, (frames[i] as Transform3D) * (part[1] as Transform3D))

			var drawn := MultiMeshInstance3D.new()
			drawn.name = "Props_%s" % String(prop_id)
			drawn.multimesh = multi
			_drawn.add_child(drawn)


func _build_lights() -> void:
	for light: Dictionary in doc["lights"]:
		var omni := OmniLight3D.new()
		omni.position = MmMapDoc.v3(light["at"])
		omni.omni_range = float(light["range"])
		omni.light_energy = float(light["energy"])
		omni.light_color = MmMapDoc.colour(light["colour"])
		omni.omni_attenuation = 1.2
		omni.shadow_enabled = false
		_drawn.add_child(omni)


## The sky and the sun: a gs-lighting document made from the map's `environment` ([method light_document]), so every
## map has the family's light (warm sun, soft shadows, cool fill, filmic tone map, glow) while keeping its own sun
## angle, sun colour and sky.
func _build_environment() -> void:
	var env_doc: Dictionary = doc["environment"]
	var lighting := Node3D.new()
	lighting.name = "Lighting"
	add_child(lighting)
	_sun = GSLightRig.apply(lighting, GSLightDocument.from_dictionary(light_document(env_doc)),
		light_profile(float(env_doc["ambient_energy"])))

	if _sun != null:
		# The map's own angle, in Godot's degrees as the map document has always written it,
		# rather than through gs-lighting's source convention.
		_sun.rotation_degrees = Vector3(float(env_doc["sun_pitch"]), float(env_doc["sun_yaw"]), 0.0)
		# The rig aimed its fill opposite the sun it was given; turned with the sun here, or it
		# lights the faces the sun already does.
		var fill := lighting.get_node_or_null("Fill") as DirectionalLight3D
		if fill != null:
			var aimed := GSLightRig.fill(GSLightDocument.from_dictionary(light_document(env_doc)), _sun.rotation,
				light_profile(float(env_doc["ambient_energy"])))
			fill.rotation = aimed.rotation
			aimed.free()
		_sun.shadow_blur = 1.5
		_sun.directional_shadow_max_distance = 60.0

	for node in lighting.get_children():
		if node is WorldEnvironment:
			_environment = node as WorldEnvironment
			var sky := (node as WorldEnvironment).environment.sky
			if sky != null and sky.sky_material is ProceduralSkyMaterial:
				# The map's blue at the zenith (the rig draws it in the ambient colour, a grey
				# chosen for the shade) and again under the horizon, where an overview would
				# otherwise see a dark void round the map.
				var material := sky.sky_material as ProceduralSkyMaterial
				material.sky_top_color = MmMapDoc.colour(env_doc["sky_top"])
				material.ground_bottom_color = material.sky_top_color

	# Weather is gs-weather's, on the lighting's own Environment (it never makes a second one).
	if doc.has("weather"):
		_weather = GSWeather.new()
		_weather.name = "Weather"
		add_child(_weather)
		var applied := _weather.apply(doc["weather"])
		if not applied.ok:
			GSLog.warn(CHANNEL, "the map's weather was refused", {"map": String(id()), "why": applied.error.message})


## The weather's frame: a map that has some advances it from the viewport's camera.
func _process(delta: float) -> void:
	if _weather != null:
		_weather.advance_with_camera(delta)


## The gs-lighting document a map's `environment` describes: brightness 380 times the square
## of `sun_energy`, a near-neutral ambient at the map's strength, and the map's own fog when it
## has `fog_end`, else a haze from 120 m out that never reaches a room.
static func light_document(env_doc: Dictionary) -> Dictionary:
	var sun := MmMapDoc.colour(env_doc["sun_colour"])
	var horizon := MmMapDoc.colour(env_doc["sky_horizon"])
	var energy := float(env_doc["sun_energy"])
	var shade := Color(0.86, 0.86, 0.90).lerp(MmMapDoc.colour(env_doc["ambient"], Color(0.86, 0.86, 0.90)), 0.25)
	var fog := {
		"enabled": true,
		"colour": [horizon.r, horizon.g, horizon.b],
		"start": 6300.0,
		"end": 40000.0,
		"max_density": 0.25,
	}

	if env_doc.has("fog_end"):
		var fog_colour := MmMapDoc.colour(env_doc["fog_colour"], horizon)
		fog = {
			"enabled": true,
			"colour": [fog_colour.r, fog_colour.g, fog_colour.b],
			"start": float(env_doc["fog_start"]) / METRES_PER_UNIT,
			"end": float(env_doc["fog_end"]) / METRES_PER_UNIT,
			"max_density": float(env_doc["fog_max"]),
		}

	return {
		"sun": {
			"colour": [sun.r, sun.g, sun.b],
			"brightness": 380.0 * energy * energy,
			"spread_degrees": 1.0,
			"ambient_colour": [shade.r, shade.g, shade.b],
		},
		"fog": fog,
	}


## What this machine draws of a map's light: gs-lighting's `painted()` with the map's fill.
## Shadows stay on in the browser, since the boxes are batched into few meshes. The ambient is
## 4 times the map's `ambient_energy` and the fill 2.8, keeping rooms light and the ground dim.
static func light_profile(ambient_energy: float = 0.5) -> GSLightProfile:
	var p := GSLightProfile.painted()
	p.sun_shadows = true
	p.sky_below_horizon = true
	p.ambient_energy *= ambient_energy * 4.0
	p.fill_energy *= ambient_energy * 2.8
	# Less contrast than painted()'s 1.12: the grade pivots at mid grey, and Kenney's dark
	# trunks, pines and furniture in shade went to black at 1.12.
	p.contrast = 1.04
	# Glow only from what is brighter than white (the lamps), not from every pale wall: at
	# gs-lighting's 0.85 a room of near-white pastels glowed into one milky veil.
	p.glow_threshold = 1.0
	return p


## A box's rotation: its yaw, or a `turn` about any axis (a Playlot ramp).
static func _box_basis(box: Dictionary) -> Basis:
	var turn: Variant = box.get("turn")
	if turn is Array and (turn as Array).size() == 4:
		var axis := Vector3(float(turn[0]), float(turn[1]), float(turn[2]))
		if axis.length() > 0.0001:
			return Basis(axis.normalized(), deg_to_rad(float(turn[3])))
	return Basis(Vector3.UP, deg_to_rad(float(box.get("yaw", 0.0))))


# Asking

## Where seat [param seat] in spawn group [param side] (`"players"`) starts:
## `[position, yaw]`. More people than spawns stand in rings round them, a metre and a bit
## apart, so nobody starts inside anybody else.
func spawn(side: String, seat: int) -> Array:
	var list: Array = (doc.get("spawns", {}) as Dictionary).get(side, [])

	if list.is_empty():
		return [Vector3(0.0, 1.0, 0.0), 0.0]

	var base: Dictionary = list[seat % list.size()]
	var lap := seat / list.size()
	var at := MmMapDoc.v3(base["at"])

	if lap > 0:
		var angle := float(lap) * 2.39996
		at += Vector3(cos(angle), 0.0, sin(angle)) * (1.1 * ceilf(float(lap) / 6.0))

	return [at, float(base.get("yaw", 0.0))]


## Starts for [param count] people at once, as `[position, yaw]` each, spread by [param rules] (gs-spawn). More people
## than spawns fall back to [method spawn]'s rings for the rest. [param offset] is the round's shuffle: the seat to
## start from, and the tick that varies the pick.
func spawn_batch(side: String, count: int, rules: GSSpawnRules, offset: int) -> Array:
	var list: Array = (doc.get("spawns", {}) as Dictionary).get(side, [])
	var out: Array = []

	if rules != null and not list.is_empty() and rules.strategies() != PackedStringArray(["map"]):
		var director := GSSpawnDirector.new()
		director.rules = rules
		director.register_service = false

		for i in range(list.size()):
			var site := GSSpawnSite.new()
			site.id = StringName("s%03d" % i)
			site.position = MmMapDoc.v3(list[i]["at"])
			site.yaw = float(list[i].get("yaw", 0.0))
			director.add_site(site)

		var requests: Array[GSSpawnRequest] = []

		for i in range(mini(count, list.size())):
			requests.append(GSSpawnRequest.make("p%d" % i, &"", &"", offset))

		var res := director.choose_batch(requests)

		if res.ok:
			for choice: GSSpawnChoice in res.value:
				out.append([choice.site.position, choice.site.yaw])

		director.free()

	for i in range(out.size(), count):
		out.append(spawn(side, i + offset))

	return out


func kill_height() -> float:
	return float(doc.get("kill_y", -30.0))


func bounds() -> AABB:
	return _bounds


## Which prop a physics query hit, from the collider and the shape index it reported; -1 for
## anything that is not a prop.
func prop_from_hit(collider: Object, shape_index: int) -> int:
	if collider == null or collider != _furniture:
		return -1

	var owner_id := _furniture.shape_find_owner(shape_index)
	var node := _furniture.shape_owner_get_owner(owner_id) as Node

	if node == null or not node.has_meta(&"mm_prop"):
		return -1

	return int(node.get_meta(&"mm_prop"))


## Which prop [param point] is on, within [constant HIT_MARGIN]. -1 for none.
func prop_containing(point: Vector3) -> int:
	for index in range(props.size()):
		var prop: Dictionary = props[index]
		var size: Vector3 = prop["size"]
		var local: Vector3 = (prop["transform"] as Transform3D).affine_inverse() * point
		var half := size * 0.5 + Vector3.ONE * HIT_MARGIN
		var pieces := catalogue.pieces_of(prop["id"]) if catalogue != null else []

		if not pieces.is_empty():
			if GSPropPieces.contains(pieces, local, HIT_MARGIN):
				return index
			continue

		if absf(local.x) <= half.x and local.y >= -HIT_MARGIN and local.y <= size.y + HIT_MARGIN \
				and absf(local.z) <= half.z:
			return index

	return -1


func prop_id(index: int) -> StringName:
	return (props[index] as Dictionary)["id"] if index >= 0 and index < props.size() else &""


## A camera for watching the whole map from above, for somebody with nobody left to watch.
func overview() -> Transform3D:
	var centre := _bounds.get_center()
	var reach := maxf(_bounds.size.length() * 0.45, 12.0)
	var eye := centre + Vector3(reach * 0.5, reach * 0.55, reach * 0.5)
	return Transform3D(Basis.IDENTITY, eye).looking_at(centre, Vector3.UP)


func describe_lines() -> PackedStringArray:
	return PackedStringArray([
		"map        %s (%s)" % [str(doc.get("name", "")), String(id())],
		"boxes      %d" % (doc.get("boxes", []) as Array).size(),
		"doors      %d" % (doc.get("doors", []) as Array).size(),
		"props      %d" % props.size(),
		"lights     %d" % (doc.get("lights", []) as Array).size(),
	])
