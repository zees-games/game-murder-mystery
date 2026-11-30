extends RefCounted

const MmMapDoc := preload("mm_map_doc.gd")
const MmPaths := preload("mm_paths.gd")

## Every map this server can play, and which one is next.
## [b]Two sources[/b]: documents read from [member MmConfig.map_directory] (`maps/` in a checkout, a directory in a pack),
## and [method practice], the built-in floor so a server with no maps still plays. A client never reads documents; the map travels in its own event.

const CHANNEL := "mm.catalogue"

## A local folder of extra map documents, read after the game's own (first root wins an id).
const USER_MAPS := "user://maps"

const PRACTICE := &"mm_practice"

## id -> the listing of a map: `name`, `blurb`, `author`, `props` (a count), `imported_from` and
## `thumbnail` when it has them. Not the document: a catalogue of every pack's maps held whole is
## a few hundred megabytes of nested arrays that only the map being played ever needs, so
## [method doc] reads one back from its file when it is built.
var maps: Dictionary = {}

## Files that were refused, with why. What `mm_maps` prints, so a mapper can see it.
var refused: Dictionary = {}

## Mounted-pack files whose id this game already has its own map for: the own map wins and the
## other game's copy is set aside. Not a fault (the packs share maps), so not in [member refused].
var shadowed: Dictionary = {}

var _mounted: bool = false

## id -> the absolute path its document was read from; the built-in map has none and is kept
## whole in [member _built_in].
var _paths: Dictionary = {}
var _built_in: Dictionary = {}

## The last document read back, so two asks for one map in a row read the file once.
var _last_id: StringName = &""
var _last_doc: Dictionary = {}

var _order: Array[StringName] = []
var _next: int = 0


## Reads every document under [param directory] (relative to this game's root), and adds the
## one built in. Forgets anything read before.
func load_from(directory: String) -> int:
	maps.clear()
	_paths.clear()
	_built_in = {}
	_last_id = &""
	_last_doc = {}
	refused.clear()
	shadowed.clear()

	_built_in = practice()
	_add(_listing(_built_in), "built-in", "")

	var root := MmPaths.rebase("res://" + directory.trim_prefix("res://").trim_prefix("/"))
	var loaded := _read_directory(root)
	# Internal-use-only originals (`*_orig` ids) unzipped into the user folder; never shipped. The game's own maps win an id.
	loaded += _read_directory(USER_MAPS)
	_rebuild_order()

	GSLog.info(CHANNEL, "maps loaded", {"maps": maps.size(), "refused": refused.size()})
	return loaded


## Adds every document under [param root], an absolute `res://` path: a maps pack mounted
## beside the game, at its OWN prefix, which this game's rebasing would put somewhere else.
func add_directory(root: String) -> int:
	var loaded := _read_directory(root)
	_rebuild_order()
	GSLog.info(CHANNEL, "maps added", {"from": root, "read": loaded, "maps": maps.size()})
	return loaded


## Every pack directory under [param directory] (`maps_extra/hide-n-seek` and the rest, which
## .gitignore's bootstrap links mount): the other games' maps, converted as they are read (see
## [method MmMapDoc.import]). A missing directory is nothing, not an error.
func add_extra_directories(directory: String) -> int:
	var root := MmPaths.rebase("res://" + directory.trim_prefix("res://").trim_prefix("/"))
	var dir := DirAccess.open(root)

	if dir == null:
		return 0

	var subdirs := dir.get_directories()
	subdirs.sort()
	var loaded := 0

	_mounted = true

	for sub in subdirs:
		loaded += _read_directory(root.path_join(sub))

	_mounted = false

	_rebuild_order()
	GSLog.info(CHANNEL, "other games' maps added", {"from": root, "read": loaded, "maps": maps.size()})
	return loaded


func _read_directory(root: String) -> int:
	var dir := DirAccess.open(root)

	if dir == null:
		GSLog.info(CHANNEL, "no map directory here", {"looked_at": root})
		return 0

	var files := PackedStringArray()

	for file in dir.get_files():
		if file.ends_with(".json"):
			files.append(file)

	files.sort()
	var loaded := 0

	for file in files:
		var path := root.path_join(file)
		var listing: Variant = _load_listing(path, file)

		if listing is String:
			refused[file] = listing
			continue

		if _add(listing, file, path):
			loaded += 1

	return loaded


## A copy of the listing of the document at [param path], or why it was refused (a String): read, converted and
## validated once per unchanged file in the process (GSMapDocCache; a suite builds dozens of worlds, each reading
## every pack). The salt is the map kind and its limits, so a changed limit reads every file again.
static func _load_listing(path: String, file: String) -> Variant:
	var salt := "%s|%s" % [MmMapDoc.KIND, MmMapDoc.describe_limits()]
	var stamp := GSMapDocCache.stamp(path)
	var out: Variant = GSMapDocCache.lookup(path, salt, stamp)

	if out == null:
		var text := FileAccess.get_file_as_string(path)

		if text.is_empty():
			out = "empty or unreadable"
		else:
			var parsed := MmMapDoc.parse_json(text, file)

			if parsed.ok:
				out = _listing(parsed.value)
			else:
				out = parsed.error.message
				GSLog.warn(CHANNEL, "a map was refused", {
					"file": file, "why": parsed.error.message, "detail": parsed.error.detail,
				})

		GSMapDocCache.store(path, salt, out, stamp)

	return (out as Dictionary).duplicate() if out is Dictionary else out


## Lists a map under its [param listing]'s id. [param path] "" is the built-in one.
func _add(listing: Dictionary, origin: String, path: String) -> bool:
	var id := StringName(str(listing["id"]))

	if maps.has(id) and origin != "built-in" and id != PRACTICE:
		if _mounted:
			shadowed[origin] = "this game's own map with id %s is used" % id
			return false

		refused[origin] = "a second map with id %s" % id
		return false

	maps[id] = listing
	if path == "":
		_paths.erase(id)
	else:
		_paths[id] = path
	if id == _last_id:
		_last_id = &""
		_last_doc = {}
	return true


static func _listing(source: Dictionary) -> Dictionary:
	var out := {
		"id": source["id"], "name": source["name"], "blurb": source.get("blurb", ""),
		"author": source["author"], "props": (source["props"] as Array).size(),
	}
	for key in ["imported_from", "thumbnail"]:
		if source.has(key):
			out[key] = source[key]
	return out


## The whole document of map [param id], read back from its file and checked as it was when
## the catalogue read it; the practice house when the id is unknown or the file has gone
## or changed past use.
func doc(id: StringName) -> Dictionary:
	if not maps.has(id):
		return {}
	var path: String = _paths.get(id, "")
	if path == "":
		return _built_in
	if id == _last_id:
		return _last_doc
	var parsed := MmMapDoc.parse_json(FileAccess.get_file_as_string(path), path)
	if not parsed.ok or StringName(str(parsed.value["id"])) != id:
		GSLog.error(CHANNEL, "a map's file no longer reads; playing practice", {"id": String(id), "path": path})
		return _built_in if not _built_in.is_empty() else practice()
	_last_id = id
	_last_doc = parsed.value
	return _last_doc


## id -> the user://maps file of each map dropped this run (MmMapDrop), which a later drop may replace.
var dropped: Dictionary = {}


## A map dropped on the game (MmMapDrop), already checked and copied to [param path]: listed at once, in place of an
## earlier drop with the same id, and read back from [param path] when played.
func add_dropped(source: Dictionary, path: String) -> void:
	dropped[StringName(str(source["id"]))] = path
	var id := StringName(str(source["id"]))
	maps[id] = _listing(source)
	_paths[id] = path
	refused.erase(path.get_file())
	if id == _last_id:
		_last_id = &""
		_last_doc = {}
	_rebuild_order()


func _rebuild_order() -> void:
	_order.clear()

	for id: StringName in maps:
		_order.append(id)

	_order.sort_custom(func(a: StringName, b: StringName) -> bool: return String(a) < String(b))
	_next = 0


## The ids a server may draw from, after [param allowed] (empty is all). The built-in practice
## map drops out once there is anything else.
func playable(allowed: PackedStringArray) -> Array[StringName]:
	var out: Array[StringName] = []

	for id in _order:
		if allowed.is_empty() or allowed.has(String(id)):
			out.append(id)

	if allowed.is_empty() and out.size() > 1:
		out.erase(PRACTICE)

	return out


## The next map: drawn from [param stream] when shuffling, in order otherwise, never the same twice running if there is a choice.
## [param pool] is maps.yml's rotation (ids, file order): when it holds anything playable only those are drawn from;
## empty, or nothing in it playable, draws from every playable map, so a rotation never leaves the server stuck.
func next_map(allowed: PackedStringArray, shuffle: bool, stream: GSRandomStream,
		previous: StringName, pool: Array[StringName] = []) -> Dictionary:
	var ids := playable(allowed)

	if not pool.is_empty():
		var kept: Array[StringName] = []

		for id in pool:
			if ids.has(id):
				kept.append(id)

		if not kept.is_empty():
			ids = kept

	if ids.is_empty():
		GSLog.warn(CHANNEL, "no map matches the allowed list; playing practice", {
			"allowed": ",".join(allowed),
		})
		return doc(PRACTICE) if maps.has(PRACTICE) else practice()

	var pick: StringName

	if shuffle and stream != null:
		pick = ids[stream.next_range_i(0, ids.size() - 1)]

		if pick == previous and ids.size() > 1:
			pick = ids[(ids.find(pick) + 1 + stream.next_range_i(0, ids.size() - 2)) % ids.size()]
	else:
		pick = ids[_next % ids.size()]
		_next += 1

	return doc(pick)


## [param in_rotation_fn]: `(id) -> bool`; a map it refuses (maps.yml leaves it out) is marked.
func describe_lines(in_rotation_fn: Callable = Callable()) -> PackedStringArray:
	var lines := PackedStringArray(["maps (%d)" % maps.size()])

	for id in _order:
		var listing: Dictionary = maps[id]
		var out_of := in_rotation_fn.is_valid() and not bool(in_rotation_fn.call(id))
		lines.append("  %-22s %-28s %4d props  %s%s" % [
			id, str(listing["name"]), int(listing["props"]), str(listing["author"]),
			"  (not in rotation)" if out_of else "",
		])

	if not refused.is_empty():
		lines.append("refused (%d)" % refused.size())

		for file: String in refused:
			lines.append("  %-22s %s" % [file, refused[file]])

	return lines


# The one built in

## A two-room house with a garden. [b]Written here, not shipped as a file[/b], so a server with no map directory has
## something to play and the suites have a map whose every number is in front of them: floor x -10..10, z -8..8 at y 0;
## wall at x 0 with a 1.8 m door at z -1..0.8; garden x 10..22 with its toys; everybody starts spread over both rooms.
static func practice() -> Dictionary:
	var source := {
		"format": MmMapDoc.FORMAT,
		"kind": MmMapDoc.KIND,
		"id": String(PRACTICE),
		"name": "Practice House",
		"author": "game-murder-mystery",
		"blurb": "Two rooms and a garden. Small enough that nobody gets far.",
		"boxes": _practice_boxes(),
		"props": _practice_props(),
		"toys": _practice_toys(),
		"lights": [
			{"at": [-5.0, 2.8, 0.0], "range": 9.0, "energy": 0.9},
			{"at": [5.0, 2.8, 0.0], "range": 9.0, "energy": 0.9},
		],
		# The door between the rooms stands open and the garden door is shut: the one a bot
		# has to open to get out.
		"doors": [
			{"at": [0.0, 1.1, -0.1], "size": [1.77, 2.18, 0.06], "yaw": 90.0, "hinge": "right",
				"angle": 100.0, "open": true, "name": "kitchen door"},
			{"at": [10.1, 1.1, 0.0], "size": [2.37, 2.18, 0.06], "yaw": 90.0, "hinge": "right",
				"angle": 100.0, "name": "garden door", "tint": [0.3, 0.42, 0.32]},
		],
		"spawns": {
			"players": [
				{"at": [-5.0, 0.1, 0.0], "yaw": 90.0}, {"at": [-6.0, 0.1, 2.0], "yaw": 90.0},
				{"at": [-4.0, 0.1, -2.0], "yaw": 90.0}, {"at": [-6.0, 0.1, 4.0], "yaw": 90.0},
				{"at": [-4.0, 0.1, 2.0], "yaw": 90.0}, {"at": [-6.0, 0.1, -2.0], "yaw": 90.0},
				{"at": [7.0, 0.1, 0.0], "yaw": -90.0}, {"at": [7.0, 0.1, -2.0], "yaw": -90.0},
				{"at": [7.0, 0.1, 2.0], "yaw": -90.0}, {"at": [5.0, 0.1, 5.0], "yaw": 180.0},
				{"at": [16.0, 0.1, -2.0], "yaw": -90.0}, {"at": [16.0, 0.1, 2.0], "yaw": -90.0},
			],
		},
	}

	var normalised := MmMapDoc.validate(source)
	return normalised.value if normalised.ok else {}


static func _practice_boxes() -> Array:
	var boxes: Array = []
	var height := 3.2

	# Floors and ceiling.
	boxes.append({"at": [-5.0, -0.1, 0.0], "size": [10.0, 0.2, 16.0], "mat": "wood_floor"})
	boxes.append({"at": [5.0, -0.1, 0.0], "size": [10.0, 0.2, 16.0], "mat": "carpet"})
	boxes.append({"at": [0.0, height + 0.1, 0.0], "size": [20.0, 0.2, 16.0], "mat": "ceiling"})
	# Outer walls: north, south, west, and the east wall with a door to the garden.
	boxes.append({"at": [0.0, height * 0.5, -8.1], "size": [20.4, height, 0.2], "mat": "paint"})
	boxes.append({"at": [0.0, height * 0.5, 8.1], "size": [20.4, height, 0.2], "mat": "paint"})
	boxes.append({"at": [-10.1, height * 0.5, 0.0], "size": [0.2, height, 16.0], "mat": "paint", "tint": [0.95, 0.9, 0.8]})
	boxes.append({"at": [10.1, height * 0.5, -4.6], "size": [0.2, height, 6.8], "mat": "brick"})
	boxes.append({"at": [10.1, height * 0.5, 4.6], "size": [0.2, height, 6.8], "mat": "brick"})
	boxes.append({"at": [10.1, 2.7, 0.0], "size": [0.2, 1.0, 2.4], "mat": "brick"})
	# The wall between the rooms, with its door at z -1..0.8.
	boxes.append({"at": [0.0, height * 0.5, -4.5], "size": [0.2, height, 7.0], "mat": "paint"})
	boxes.append({"at": [0.0, height * 0.5, 4.4], "size": [0.2, height, 7.2], "mat": "paint"})
	boxes.append({"at": [0.0, 2.7, -0.1], "size": [0.2, 1.0, 1.8], "mat": "paint"})
	# The garden: grass, a fence round it and a path.
	boxes.append({"at": [16.0, -0.1, 0.0], "size": [12.0, 0.2, 16.0], "mat": "grass"})
	boxes.append({"at": [13.0, 0.01, 0.0], "size": [6.0, 0.02, 1.6], "mat": "sidewalk", "solid": false})
	boxes.append({"at": [22.1, 1.0, 0.0], "size": [0.2, 2.0, 16.4], "mat": "wood"})
	boxes.append({"at": [16.0, 1.0, -8.1], "size": [12.0, 2.0, 0.2], "mat": "wood"})
	boxes.append({"at": [16.0, 1.0, 8.1], "size": [12.0, 2.0, 0.2], "mat": "wood"})
	return boxes


static func _practice_props() -> Array:
	return [
		# West room: a living room.
		{"id": "furniture_lounge_sofa", "at": [-7.0, 0.0, -6.8], "yaw": 0.0},
		{"id": "furniture_table_coffee", "at": [-7.0, 0.0, -4.6]},
		{"id": "furniture_lounge_chair", "at": [-9.0, 0.0, -3.0], "yaw": 90.0},
		{"id": "furniture_television_modern", "at": [-7.0, 0.0, -1.0], "yaw": 180.0},
		{"id": "furniture_potted_plant", "at": [-9.3, 0.0, 7.2]},
		{"id": "furniture_bookcase_closed", "at": [-4.0, 0.0, 7.6], "yaw": 180.0},
		{"id": "furniture_lamp_round_floor", "at": [-9.3, 0.0, -7.3]},
		{"id": "furniture_cardboard_box_closed", "at": [-2.0, 0.0, 6.8]},
		{"id": "furniture_cardboard_box_closed", "at": [-2.6, 0.0, 6.2], "yaw": 20.0},
		{"id": "furniture_trashcan", "at": [-1.0, 0.0, -7.4]},
		{"id": "furniture_rug_rectangle", "at": [-7.0, 0.0, -4.2]},
		# East room: a kitchen.
		{"id": "furniture_kitchen_cabinet", "at": [3.0, 0.0, -7.4]},
		{"id": "furniture_kitchen_stove", "at": [4.0, 0.0, -7.4]},
		{"id": "furniture_kitchen_sink", "at": [5.0, 0.0, -7.4]},
		{"id": "furniture_kitchen_fridge", "at": [6.2, 0.0, -7.5]},
		{"id": "furniture_table", "at": [4.5, 0.0, 2.0]},
		{"id": "furniture_chair", "at": [3.6, 0.0, 1.2]},
		{"id": "furniture_chair", "at": [5.4, 0.0, 1.2]},
		{"id": "furniture_chair", "at": [3.6, 0.0, 2.8], "yaw": 180.0},
		{"id": "furniture_chair", "at": [5.4, 0.0, 2.8], "yaw": 180.0},
		{"id": "furniture_kitchen_microwave", "at": [3.0, 1.03, -7.4]},
		{"id": "furniture_washer", "at": [9.3, 0.0, 6.5], "yaw": -90.0},
		{"id": "furniture_dryer", "at": [9.3, 0.0, 5.4], "yaw": -90.0},
		# The garden.
		{"id": "nature_tree_oak", "at": [19.0, 0.0, -5.0]},
		{"id": "nature_plant_bush", "at": [20.5, 0.0, 3.0]},
		{"id": "nature_plant_bush_detailed", "at": [14.0, 0.0, 6.0]},
		{"id": "nature_rock_small_a", "at": [17.0, 0.0, 1.5]},
		{"id": "nature_stump_round", "at": [15.0, 0.0, -6.0]},
		{"id": "nature_crop_pumpkin", "at": [20.8, 0.0, 6.8]},
		{"id": "nature_flower_red_a", "at": [12.0, 0.0, -7.0]},
	]


## Toys in the garden (gs-props'): balls to kick about, a tyre, and a lamp on a switch by the
## door. headless_net pushes the beach ball and presses the switch, and checks a client sees both.
static func _practice_toys() -> Array:
	return [
		{"toy": "beach_ball", "at": [16.5, 0.0, -2.5]},
		{"toy": "football", "at": [14.0, 0.0, 3.0]},
		{"toy": "tyre", "at": [18.5, 0.0, 4.5], "yaw": 30.0},
		{"toy": "lamp_post", "at": [13.5, 0.0, -5.0]},
		{"toy": "light_switch", "at": [12.0, 0.0, -3.0], "links": [3]},
	]


