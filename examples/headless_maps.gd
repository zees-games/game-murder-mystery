extends GSGameCheckSuite

const MmConfig := preload("../game/mm_config.gd")
const MmGame := preload("../game/mm_game.gd")
const MmMapDoc := preload("../game/mm_map_doc.gd")

## Every map the game can be sent, built as a server builds it and checked for what a document gets wrong silently:
## a spawn in a wall, an unknown prop, a prop sunk or floating, nowhere to hide, a blocked door, a document too big.
## Own maps get [constant CHECKS_PER_MAP] checks each, foreign ones [constant CHECKS_PER_FOREIGN].

const MAPS := ["mm_practice", "mm_mansion", "mm_motel", "mm_silence_hollow", "mm_factory_winter", "mm_open_yard", "mm_office_murder", "mm_murder_mansion", "mm_deco_mansion", "mm_villa", "mm_functionalist_night", "mm_sunken_resort", "mm_rooftops_2016"]
const CHECKS_PER_MAP := 15
const CHECKS_PER_FOREIGN := 5

## A round's start must keep this many people at least this far apart (tools/spawn_spread.gd measures it).
const SPREAD_PLAYERS := 10
const SPREAD_MIN := 4.0

## The other games' packs that must be present wherever `maps_extra/` is linked, and the
## fewest maps each must bring. A Playlot pack still under its former kind counts as Playlot (MmMapDoc.import).
const FOREIGN_PACKS := {"hideseek_map": 8, "prophunt_map": 6, "playlot_map": 8}

## The other games' maps found in the catalogue, by id.
var _foreign: Array = []

## A drawn, non-solid box thicker than this is not floor paint, water or a decal.
const PAINT_THICKNESS := 0.3

## The maps checked: all of MAPS, or only the practice house where `maps/` is not linked in (CI clones this repository
## alone). As mg-deathrun's headless_courses does. Sections and checks are counted against this list.
var _maps: Array = []

## A person's capsule, for "is this spawn clear".
const RADIUS := 0.4
const HEIGHT := 1.8

## Fewest spawn points one of our maps may have: one per player up to this, laps after.
const MIN_SPAWNS := 8

## Fewest props a map must have that a crouching person fits behind: at least this tall and
## this wide. A map with fewer is a map where the only hiding place is a corner.
const MIN_COVER := 12
const COVER_HEIGHT := 0.8
const COVER_WIDTH := 0.6

var _sections_entered := 0
var _sections_finished := 0

## When the section running now started, and how much of it went to building worlds (each printed when it finishes:
## where a shard's time goes).
var _section_started_ms := 0
var _world_ms := 0


func _ready() -> void:
	GSLog.set_level(GSLog.Level.ERROR)
	_run.call_deferred()


## `-- --shard mN` checks every SHARDS-th own and foreign map (N of SHARDS) and the catalogue, each shard a whole run of its own;
## `-- --merge LOG...` holds that every shard's log is there and that together they entered the catalogue once each and every own map once.
const SHARDS := 4


func _merge(logs: Array) -> void:
	var absent := GSGameShardArgs.missing(PackedStringArray(logs))
	_check(logs.size() == SHARDS and absent.is_empty(), "every shard's log is there (%d logs)" % logs.size(), "missing %s" % [absent])
	var entered := GSGameShardArgs.sections_entered(PackedStringArray(logs))
	var linked := DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://maps"))
	var want := SHARDS + (MAPS.size() if linked else 1)
	_check(entered >= want, "the shards entered the catalogue once each and every map (%d sections, at least %d)" % [entered, want])
	_report_sections(1, 1, 1, 2)


func _run() -> void:
	print("murder maps")
	print("")

	if GSGameShardArgs.is_merge():
		_section("merged from the shards' logs")
		_merge(GSGameShardArgs.merge_logs())
		_finished()
		_report_sections(_sections_entered, _sections_finished, 1, 2)
		return

	var shard := GSGameShardArgs.shard()
	await _test_the_catalogue()
	var own: Array = GSGameShardArgs.slice(_maps, shard, SHARDS)
	var foreign: Array = GSGameShardArgs.slice(_foreign, shard, SHARDS)

	for id: String in own:
		await _test_map(StringName(id))

	for id: String in foreign:
		await _test_foreign(StringName(id))

	var sections := 1 + own.size() + foreign.size()
	var checks := 5 + CHECKS_PER_MAP * own.size() + CHECKS_PER_FOREIGN * foreign.size()

	if _maps.is_empty():
		_broken = true

	_report_sections(_sections_entered, _sections_finished, sections, checks)


func _test_the_catalogue() -> void:
	_section("the catalogue")
	var game := await _world(&"")
	var ids: Array = []

	for id: StringName in game.catalogue.maps:
		ids.append(String(id))

	ids.sort()
	var linked := DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://maps"))
	_maps = MAPS.duplicate() if linked else ["mm_practice"]

	if not linked:
		print("(no map directory: the built-in practice house only)")

	var missing: Array = []

	for id: String in _maps:
		if not ids.has(id):
			missing.append(id)

	_check(missing.is_empty() and game.catalogue.refused.is_empty(),
		"every map is in it, and no file was refused", "have %s, missing %s, refused %s" % [ids, missing, game.catalogue.refused])
	_test_limits()
	_test_playlot_kinds()

	var extra := DirAccess.dir_exists_absolute(ProjectSettings.globalize_path("res://maps_extra"))
	var kinds := {}
	for id: String in ids:
		var from := str((game.catalogue.maps[StringName(id)] as Dictionary).get("imported_from", ""))
		if from != "":
			_foreign.append(id)
			kinds[from] = int(kinds.get(from, 0)) + 1
	var short: Array = []
	for kind: String in FOREIGN_PACKS:
		if int(kinds.get(kind, 0)) < int(FOREIGN_PACKS[kind]):
			short.append("%s %d" % [kind, int(kinds.get(kind, 0))])
	if not extra:
		print("(no maps_extra directory: the other games' maps are not checked)")
	_check(not extra or short.is_empty(), "the other games' maps are in it, converted (%s)" % str(kinds), ", ".join(short))
	await _dispose(game)
	_finished()


## A Playlot document reads the same under its kind and under the kind its packs had before the rename, and
## both are marked as imported from the new one.
func _test_playlot_kinds() -> void:
	var source := {
		"format": 1, "id": "pl_kinds", "name": "Kinds", "spawn": [0.0, 1.0, 0.0],
		"boxes": [{"at": [0.0, -0.5, 0.0], "size": [8.0, 1.0, 8.0], "material": "rock"},
			{"at": [3.0, 0.1, 3.0], "size": [1.0, 0.2, 1.0], "material": "lava"}],
	}
	var docs: Array = []
	for kind: String in [MmMapDoc.PLAYLOT_KIND, MmMapDoc.PLAYLOT_FORMER_KIND]:
		var one := source.duplicate(true)
		one["kind"] = kind
		docs.append(MmMapDoc.import(one))
	var a: Dictionary = docs[0]
	var b: Dictionary = docs[1]
	_check(a == b and a.get("kind") == MmMapDoc.KIND and a.get("imported_from") == MmMapDoc.PLAYLOT_KIND
			and (a["boxes"] as Array).size() == 2 and (a["boxes"] as Array)[1].get("solid") == false
			and MmMapDoc.FOREIGN_KINDS.has(MmMapDoc.PLAYLOT_FORMER_KIND),
		"a Playlot map converts the same under its kind and its former one", "%s / %s" % [a, b])


## No hard cap on a document: past the old 6000 boxes and 128 lights it is read (the lights
## with a warning), and a limit set refuses it with the count. 0 is no limit.
func _test_limits() -> void:
	var boxes: Array = []
	for i in 6500:
		boxes.append({"at": [float(i % 100), 0.0, floorf(i / 100.0)], "size": [0.5, 0.5, 0.5], "mat": "flat"})
	var lights: Array = []
	for i in 200:
		lights.append({"at": [float(i), 3.0, 0.0]})
	var doc := {
		"format": MmMapDoc.FORMAT, "kind": MmMapDoc.KIND, "id": "mm_huge", "name": "Huge",
		"boxes": boxes, "lights": lights,
		"spawns": {"players": [{"at": [0.0, 0.05, 30.0]}, {"at": [5.0, 0.05, 30.0]}]},
	}
	var open := MmMapDoc.validate(doc)
	var bytes := MmMapDoc.encode(open.value).size() if open.ok else 0
	var back := MmMapDoc.decode(MmMapDoc.encode(open.value)) if open.ok else open
	_check(open.ok and back.ok and (back.value["boxes"] as Array).size() == 6500 and (back.value["lights"] as Array).size() == 200,
		"with no limits set, 6500 boxes and 200 lights are read and round-trip", "%s, %d bytes" % [
			"ok" if open.ok else open.error.message, bytes])

	MmMapDoc.max_boxes = 6000
	var capped := MmMapDoc.validate(doc)
	MmMapDoc.apply_limits(MmConfig.new())
	_check(not capped.ok and "6500 boxes" in capped.error.message and MmMapDoc.max_boxes == 0,
		"a box limit refuses it with the count, and the config's default lifts it again", "" if capped.ok else capped.error.message)


func _test_map(id: StringName) -> void:
	_section(String(id))
	var game := await _world(id)
	var doc := game.map_doc
	_check(str(doc.get("id", "")) == String(id), "it is the map that was built", str(doc.get("id", "")))

	var bytes := MmMapDoc.encode(doc).size()
	_check(bytes > 0, "it encodes for the wire", "%d bytes, %d messages" % [bytes, ceili(float(bytes) / MmMapDoc.PART_BYTES)])

	var missing: PackedStringArray = game.map.get("_missing")
	_check(missing.is_empty() and game.map.props.size() == (doc["props"] as Array).size(),
		"every prop in it is one the catalogue has", ", ".join(missing))

	await _audit_colliderless(id, doc)

	var cover := 0

	for prop: Dictionary in game.map.props:
		var size: Vector3 = prop["size"]
		if size.y >= COVER_HEIGHT and maxf(size.x, size.z) >= COVER_WIDTH:
			cover += 1

	_check(cover >= MIN_COVER, "it has enough to hide behind", "%d props a crouching person fits behind" % cover)

	var spawns: Dictionary = doc.get("spawns", {})
	var spawns_n := (spawns.get(MmGame.SPAWN_GROUP, []) as Array).size()
	_check(spawns_n >= MIN_SPAWNS, "it has enough spawns", "%d" % spawns_n)

	var bad_spawns := _bad_spawns(game, spawns_n)

	_check(bad_spawns.is_empty(), "every spawn stands on a floor with room for a person", "; ".join(bad_spawns))

	_check_spread(game, id, spawns_n)

	_check_placement(game)

	var doors := game.map.doors
	var swung_into: Array = []
	var blocked: Array = []

	for index in range(doors.count()):
		var spec: Dictionary = doors.doors[index]["spec"]
		var ways := [0, 1] if str(spec["motion"]) == "swing" and bool(spec["away"]) else [0]

		if str(spec["motion"]) == "swing":
			for flip: int in ways:
				for f in [0.5, 1.0]:
					var hit := _door_hits(game, index, f, flip)
					if hit != "":
						swung_into.append("%s at %s%s, %d%% open: %s" % [doors.name_of(index), MmMapDoc.v3(spec["at"]),
							" the other way" if flip == 1 else "", int(f * 100.0), hit])

		var through := _doorway_fault(game, index)
		if through != "":
			blocked.append("%s at %s: %s" % [doors.name_of(index), MmMapDoc.v3(spec["at"]), through])

		doors.apply(index, bool(spec["open"]), false, -1)
		doors.pose_at(0)

	await _check_toys(game, doc)

	_check(swung_into.is_empty(), "every door swings into free space", "%d doors; %s" % [doors.count(), "; ".join(swung_into.slice(0, 40))])
	_check(blocked.is_empty(), "every doorway is clear to walk through once its door is open", "; ".join(blocked.slice(0, 6)))
	await _dispose(game)
	_finished()


## The spawn batches keep their people apart.
func _check_spread(game: MmGame, id: StringName, spawns_n: int) -> void:
	var least := INF
	var rules: GSSpawnRules = game.config.spawn_rules()

	for offset in range(0, 64, 9):
		var spots: Array = game.map.spawn_batch(MmGame.SPAWN_GROUP, SPREAD_PLAYERS, rules, offset)

		for i in range(spots.size()):
			for j in range(i + 1, spots.size()):
				least = minf(least, (spots[i][0] as Vector3).distance_to(spots[j][0]))

	# The practice house is one small room's worth of points, two metres apart by design.
	var floor_m := 2.0 if id == &"mm_practice" else SPREAD_MIN
	_check(least >= floor_m, "%d players start at least %.0f m apart" % [SPREAD_PLAYERS, floor_m], "closest pair %.1f m" % least)


## No prop is sunk into the world, and each stands on something.
func _check_placement(game: MmGame) -> void:
	var buried: Array = []
	var floating: Array = []

	for index in range(game.map.props.size()):
		var prop: Dictionary = game.map.props[index]
		var frame: Transform3D = prop["transform"]
		var size: Vector3 = prop["size"]
		var centre := frame * Vector3(0.0, size.y * 0.5, 0.0)

		if _inside_world(game, centre):
			buried.append("%s at %s" % [prop["id"], frame.origin])

		# Hung from a ceiling, or floating on water (which is not solid), by design.
		var hangs := String(prop["id"]).contains("ceiling") or String(prop["id"]).contains("lily")

		if not hangs and not _rests_on_something(game, frame, size):
			floating.append("%s at %s" % [prop["id"], frame.origin])

	_check(buried.is_empty(), "no prop is sunk into a wall or a floor", "; ".join(buried.slice(0, 6)))
	_check(floating.is_empty(), "every prop stands on something", "%d: %s" % [floating.size(), "; ".join(floating.slice(0, 6))])


## The toys (gs-props'): all built, none standing in a wall, a prop or another toy, and two
## seconds of physics later every loose one still where the map put it.
func _check_toys(game: MmGame, doc: Dictionary) -> void:
	var box := game.map.toys
	# Let the bodies the map just made settle into the physics space before asking what they touch:
	# a toy stood flush on a floor (barrels at y = -3.0 on a floor topped at -3.0) is judged by where the
	# solver has put it, and a CI runner that asked on the first frame saw it still touching.
	for _i in range(10):
		await get_tree().physics_frame
	var placed := (doc.get("toys", []) as Array).size()
	var stuck: Array = []
	var own: Array[RID] = []
	for toy in box.toys:
		for part: CollisionObject3D in [toy.fixed, toy.body]:
			if part != null:
				own.append(part.get_rid())
	for toy in box.toys:
		var hit := _toy_hits(game, toy, own)
		if hit != "":
			stuck.append("%s %d at %s: %s" % [toy.def["id"], toy.index, toy.global_position.snapped(Vector3.ONE * 0.1), hit])
	_check(box.count() == placed and box.missing.is_empty() and stuck.is_empty(),
		"every toy is one gs-props has, and stands clear", "%d of %d built%s; %s" % [box.count(), placed,
			" (missing %s)" % ", ".join(box.missing) if not box.missing.is_empty() else "", "; ".join(stuck.slice(0, 6))])
	for _i in range(120):
		await get_tree().physics_frame
	var strayed: Array = []
	for toy in box.toys:
		if toy.body != null and toy.body.global_position.distance_to(toy.rest.origin) > 0.6:
			strayed.append("%s %d: %s to %s" % [toy.def["id"], toy.index, toy.rest.origin.snapped(Vector3.ONE * 0.1), toy.body.global_position.snapped(Vector3.ONE * 0.1)])
	_check(strayed.is_empty(), "two seconds on, every toy is still where the map put it", "; ".join(strayed.slice(0, 6)))


## One of the other games' maps, converted: it is this game's kind now, it fits on the wire, the props it names are
## known, everybody can stand at its spawns, and a round starts on it with a murderer and a gun.
func _test_foreign(id: StringName) -> void:
	_section("%s (converted)" % id)
	var game := await _world(id)
	var doc := game.map_doc
	_check(str(doc.get("id", "")) == String(id) and str(doc.get("kind", "")) == MmMapDoc.KIND,
		"it was built as this game's kind, from %s" % str(doc.get("imported_from", "?")))
	var bytes := MmMapDoc.encode(doc).size()
	_check(bytes > 0, "it encodes for the wire", "%d bytes, %d messages" % [bytes, ceili(float(bytes) / MmMapDoc.PART_BYTES)])
	var missing: PackedStringArray = game.map.get("_missing")
	_check(missing.is_empty(), "every prop it names is one the catalogue has", ", ".join(missing.slice(0, 8)))
	var spawns_n := (doc["spawns"][MmGame.SPAWN_GROUP] as Array).size()
	var bad := _bad_spawns(game, maxi(spawns_n, MIN_SPAWNS))
	_check(spawns_n > 0 and bad.is_empty(), "%d people can stand at its spawns" % maxi(spawns_n, MIN_SPAWNS), "; ".join(bad.slice(0, 4)))
	for i in range(6):
		var _p := game.add_player(StringName("u%d" % (10 + i)), "P%d" % i)
	game.start()
	for i in range(4):
		game.simulate(1.0 / 60.0)
		await get_tree().physics_frame
	_check(game.phase == MmGame.Phase.GRACE and game.players_on(MmGame.MURDERERS).size() == 1 and game.alive_total() == 6,
		"a round starts on it", "phase %d" % game.phase)
	await _dispose(game)
	_finished()


## The spawn seats 0..[param seats] that do not stand on a floor with room for a person.
func _bad_spawns(game: MmGame, seats: int) -> Array:
	var bad: Array = []
	for seat in range(seats):
		var at: Vector3 = game.map.spawn(MmGame.SPAWN_GROUP, seat)[0]
		var why := _spawn_fault(game, at)
		if why != "":
			bad.append("%d at %s: %s" % [seat, at.snapped(Vector3.ONE * 0.1), why])
	return bad


func _toy_hits(game: MmGame, toy: GSPropBody, own: Array[RID]) -> String:
	var space := game.get_world_3d().direct_space_state
	for part: CollisionObject3D in [toy.fixed, toy.body]:
		if part == null:
			continue
		for child in part.get_children():
			var shape := child as CollisionShape3D
			if shape == null or shape.shape == null:
				continue
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = shape.shape
			query.transform = shape.global_transform.translated(Vector3(0, 0.05, 0))
			query.collision_mask = game.physics.layer_mask(&"world") | game.physics.layer_mask(&"prop")
			query.exclude = own
			var hits := space.intersect_shape(query, 1)
			if not hits.is_empty():
				var other: Object = hits[0].get("collider")
				return str(other.name) if other is Node else "something"
	return ""


## What door [param index]'s panel, [param f] of the way open and swung the map's way or (with
## [param flip]) the other, is inside, or "". Its outer four fifths at a sliver's thickness: the
## edge at the hinge sits in the jamb by design.
func _door_hits(game: MmGame, index: int, f: float, flip: int) -> String:
	var doors := game.map.doors
	var spec: Dictionary = doors.doors[index]["spec"]
	var size := MmMapDoc.v3(spec["size"])
	var side := 1.0 if str(spec["hinge"]) == "right" else -1.0
	var frame := doors.panel_transform(index, f, flip)
	var box := BoxShape3D.new()
	box.size = Vector3(size.x * 0.8, size.y - 0.1, 0.02)
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = box
	query.collision_mask = game.physics.layer_mask(&"world") | game.physics.layer_mask(&"prop")
	query.transform = frame * Transform3D(Basis.IDENTITY, Vector3(-side * size.x * 0.1, 0.0, 0.0))
	query.exclude = [(doors.doors[index]["body"] as CollisionObject3D).get_rid()]
	var what: Array = []

	for hit: Dictionary in game.get_world_3d().direct_space_state.intersect_shape(query, 4):
		var prop := game.map.prop_from_hit(hit["collider"], int(hit["shape"]))
		var collider: Object = hit["collider"]
		what.append(String(game.map.prop_id(prop)) if prop >= 0 \
			else "another door" if collider is Node and (collider as Node).get_parent() == doors else "a wall")

	return ", ".join(what)


## Whether somebody can walk through door [param index]'s doorway with it open: a ray straight
## through the middle of the hole, at a knee's height and a head's, finds nothing.
func _doorway_fault(game: MmGame, index: int) -> String:
	var doors := game.map.doors
	var spec: Dictionary = doors.doors[index]["spec"]
	doors.apply(index, true, false, -1)
	doors.pose_at(0)
	var shut := doors.panel_transform(index, 0.0, 0)
	var size := MmMapDoc.v3(spec["size"])
	var space := game.get_world_3d().direct_space_state
	var mask := game.physics.layer_mask(&"world") | game.physics.layer_mask(&"prop")

	for height in [0.5, minf(1.6, size.y - 0.3)]:
		var middle := shut * Vector3(0.0, -size.y * 0.5 + height, 0.0)
		var across := shut.basis * Vector3(0.0, 0.0, 0.5)
		var ray := PhysicsRayQueryParameters3D.create(middle - across, middle + across, mask)
		var hit := space.intersect_ray(ray)

		if not hit.is_empty():
			var prop := game.map.prop_from_hit(hit["collider"], int(hit["shape"]))
			return "at %.1f m, %s" % [height, String(game.map.prop_id(prop)) if prop >= 0 else "something solid"]

	return ""


## Why a converted map's heightfield does not collide where it says, or "": a ray down onto
## a sample from just above must find ground at the sample's height.
func _terrain_fault(game: MmGame) -> String:
	var ground := game.map.terrain
	if ground == null:
		return "its terrain would not read"

	var space := game.get_world_3d().direct_space_state
	var mask := game.physics.layer_mask(&"world")
	var tried := 0
	var found := 0

	for j in range(0, ground.nz, 3):
		for i in range(0, ground.nx, 3):
			var y := ground.sample(i, j)
			if is_nan(y):
				continue
			var x := ground.origin_x + i * ground.cell
			var z := ground.origin_z + j * ground.cell
			tried += 1
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(x, y + 0.3, z), Vector3(x, y - 0.5, z), mask))
			# A solid standing on the ground (a floor, a step) is hit first and is not a fault.
			if not hit.is_empty() and (hit["position"] as Vector3).y > y - 0.06:
				found += 1

	if tried == 0 or found * 10 < tried * 9:
		return "a ray finds its terrain at the height it has at %d of %d samples" % [found, tried]
	return ""


## Why a person could not stand at [param at], or "" when they can.
func _spawn_fault(game: MmGame, at: Vector3) -> String:
	var space := game.get_world_3d().direct_space_state
	var mask := game.physics.layer_mask(&"world") | game.physics.layer_mask(&"prop")

	var down := PhysicsRayQueryParameters3D.create(at + Vector3(0.0, 0.5, 0.0), at + Vector3(0.0, -0.6, 0.0), mask)
	if space.intersect_ray(down).is_empty():
		return "nothing under it"

	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.collision_mask = mask
	query.transform = Transform3D(Basis.IDENTITY, at + Vector3(0.0, HEIGHT * 0.5 + 0.08, 0.0))

	var hits := space.intersect_shape(query, 4)

	if not hits.is_empty():
		var what: Array = []
		for hit: Dictionary in hits:
			var index := game.map.prop_from_hit(hit["collider"], int(hit["shape"]))
			what.append(String(game.map.prop_id(index)) if index >= 0 else "a wall")
		return "in the way: %s" % ", ".join(what)

	return ""


func _inside_world(game: MmGame, point: Vector3) -> bool:
	var query := PhysicsPointQueryParameters3D.new()
	query.position = point
	query.collision_mask = game.physics.layer_mask(&"world")
	return not game.get_world_3d().direct_space_state.intersect_point(query, 1).is_empty()


## A ray down from just inside the prop's base finds a floor, a table or another prop within
## a few centimetres. A tilted prop is tested from its lowest corner's height.
func _rests_on_something(game: MmGame, frame: Transform3D, size: Vector3) -> bool:
	var space := game.get_world_3d().direct_space_state
	var mask := game.physics.layer_mask(&"world") | game.physics.layer_mask(&"prop")
	var base := frame.origin

	for x in [-0.3, 0.0, 0.3]:
		for z in [-0.3, 0.0, 0.3]:
			var from := frame * Vector3(size.x * x, 0.04, size.z * z)
			var query := PhysicsRayQueryParameters3D.create(from, Vector3(from.x, base.y - 0.12, from.z), mask)
			query.hit_from_inside = false
			if not space.intersect_ray(query).is_empty():
				return true

	return false


func _world(id: StringName, drawn := false) -> MmGame:
	var started := Time.get_ticks_msec()
	var config := MmConfig.new()
	config.warmup_seconds = 0.0
	config.minimum_players = 0
	config.keep_progress = false
	config.map_ids = PackedStringArray([String(id)]) if id != &"" else PackedStringArray()

	var game := MmGame.new()
	game.name = "World_%s" % String(id)
	game.config = config
	game.tick_rate = 60
	game.authoritative = true
	game.draw_world = drawn
	game.register_service = false
	add_child(game)
	game.set_physics_process(false)
	await get_tree().physics_frame
	await get_tree().physics_frame
	_world_ms += Time.get_ticks_msec() - started
	return game


## gs-core's [GSCollisionAudit] over the map as a client draws it: visible geometry with no shape near it. Fails on
## any finding. The audit is lenient (a shape anywhere under the map that the mesh touches covers it); the exact half
## is that a non-solid box thicker than PAINT_THICKNESS must sit inside a solid one (embers in a hearth).
func _audit_colliderless(id: StringName, doc: Dictionary) -> void:
	var drawn := await _world(id, true)
	var res := GSCollisionAudit.audit(drawn.map, true)
	var found := 0
	var ghosts := 0
	var thick: Array[String] = []
	var solids: Array[AABB] = []

	for box: Dictionary in doc["boxes"]:
		if bool(box.get("solid", true)):
			solids.append(AABB(MmMapDoc.v3(box["at"]) - MmMapDoc.v3(box["size"]) * 0.5, MmMapDoc.v3(box["size"])))

	for box: Dictionary in doc["boxes"]:
		if bool(box.get("visible", true)) and not bool(box.get("solid", true)):
			ghosts += 1
			var size := MmMapDoc.v3(box["size"])
			var area := AABB(MmMapDoc.v3(box["at"]) - size * 0.5, size)
			var inside := false

			for solid in solids:
				inside = inside or solid.grow(0.01).encloses(area)

			if size.y > PAINT_THICKNESS and not inside:
				thick.append("%s at %s" % [box["mat"], box["at"]])

	if res.ok:
		var report: GSCollisionAudit = res.value
		found = report.count()
		print("  collision audit: %d meshes with no shape near them of %d, %d visible boxes not solid" % [found, report.examined, ghosts])

		for line in report.describe_lines().slice(1, 12):
			print("  %s" % line)

	var terrain_fault := _terrain_fault(drawn) if doc.has("terrain") else ""
	_check(res.ok and found == 0 and (res.value as GSCollisionAudit).examined > 0 and terrain_fault == "",
		"nothing drawn is walked through, and a map's terrain is ground", terrain_fault if res.ok else res.error.message)
	_check(thick.is_empty(), "every box that is drawn and not solid is paint", ", ".join(thick))
	await _dispose(drawn)


func _dispose(game: MmGame) -> void:
	remove_child(game)
	game.free()
	await get_tree().process_frame


func _section(name: String) -> void:
	_sections_entered += 1
	_section_started_ms = Time.get_ticks_msec()
	_world_ms = 0
	print(name)


func _finished() -> void:
	_sections_finished += 1
	print("  took %.1f s, %.1f s of it building worlds" % [(Time.get_ticks_msec() - _section_started_ms) / 1000.0, _world_ms / 1000.0])

