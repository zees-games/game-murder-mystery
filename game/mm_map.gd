extends GSMapBoxWorld

const MmMapDoc := preload("mm_map_doc.gd")
const MmMaterials := preload("mm_materials.gd")
const MmDoors := preload("mm_doors.gd")
const MmSpawnEdit := preload("mm_spawn_edit.gd")

## A murder-mystery map: gs-map's [GSMapBoxWorld] (the boxes, furniture, lamps and sky, the same collision on every
## machine) with this game's materials, doors, toys, weather and spawns spread by gs-spawn.
## The sun's shadow reach is the map's `sun_shadow_distance`, else the `mm_sun_shadow_distance` cvar (default 60 m).

const CHANNEL := "mm.map"

## Props whose longest side is under this many metres cast no sun shadow, and the sun's cascades (gs-game
## GSGameShadowRules; `cl_prop_shadow_min` / `cl_shadow_splits` override them, -1 keeps these, 0 the old way).
const PROP_SHADOW_MIN := 1.0
const SUN_SHADOW_SPLITS := 2

## The doors, which move: their own node, because everything else here never does.
var doors: MmDoors = null

## The map's toys (gs-props' [GSPropBodyBox]): a loose one (ball, barrel) on `toy`, which people walk through and push
## (`MmGame._advance_toys`); one somebody stands on on `prop`; footprints on `footprint`. Set up by the game before it builds.
var toys: GSPropBodyBox = null

## The F9 spawn edits (gs-game), set by the game; null keeps the map document's own spawns.
var spawn_model: GSGameMapEditSpawns = null

## The map's snow or rain (a gs-weather node) when its document has a `weather` block, and the time of day over any map.
var _weather: GSWeather = null
## The game's time of day and brightness ([MmGameState]), and its clock in seconds.
var sky_rules: GSSkyRules = null
var seconds_fn: Callable = Callable()


func _init() -> void:
	log_channel = CHANNEL
	GSGameShadowRules.set_game_defaults(PROP_SHADOW_MIN, SUN_SHADOW_SPLITS)


func _box_material(mat: String, tint: Color) -> Material:
	return MmMaterials.material(mat, tint)


func _is_transparent(mat: String) -> bool:
	return MmMaterials.is_transparent(mat)


func _build_moving() -> void:
	doors = MmDoors.new()
	doors.name = "Doors"
	doors.physics = physics
	doors.draw_world = draw_world
	doors.tick_rate = tick_rate
	add_child(doors)
	doors.build(doc)
	toys = _make_toys() as GSPropBodyBox


## Small props (and door handles) lose their sun shadow; weather is gs-weather's, on the lighting's own Environment (it never makes a second one).
func _after_environment() -> void:
	var _cut := GSGameShadowRules.trim_props(_drawn) + GSGameShadowRules.trim_props(doors)
	GSGameShadowRules.apply_splits(_sun)
	_weather = GSWeather.new()
	_weather.name = "Weather"
	add_child(_weather)
	if sky_rules != null:
		sky_rules.drive(_weather, seconds_fn)
	if not doc.has("weather"):
		return
	var applied := _weather.apply(doc["weather"])
	if not applied.ok:
		GSLog.warn(CHANNEL, "the map's weather was refused", {"map": String(id()), "why": applied.error.message})


func _on_clear() -> void:
	doors = null
	toys = null
	_weather = null


func _describe_counts() -> PackedStringArray:
	return PackedStringArray(["doors      %d" % (doc.get("doors", []) as Array).size()])


## The weather's frame: a drawn map advances it from the viewport's camera.
func _process(delta: float) -> void:
	if _weather != null:
		_weather.advance_with_camera(delta)


## Where seat [param seat] of [param side] starts: the map's own spawns, with a saved F9 edit over them.
func spawn(side: String, seat: int) -> Array[Variant]:
	if spawn_model != null:
		var edited := spawn_model.seat(MmSpawnEdit.TEAM, seat, String(id()))
		if not edited.is_empty():
			return edited
	return super.spawn(side, seat)


## Starts for [param count] people at once, as `[position, yaw]` each, spread by [param rules] (gs-spawn). More people
## than spawns fall back to [method spawn]'s rings for the rest. [param offset] is the round's shuffle: the seat to
## start from, and the tick that varies the pick.
func spawn_batch(side: String, count: int, rules: GSSpawnRules, offset: int) -> Array:
	var list: Array = (doc.get("spawns", {}) as Dictionary).get(side, [])  # perf-lint: allow dynamic_call (doc is GSMapBoxWorld's Dictionary)
	if spawn_model != null:
		var edited := MmSpawnEdit.make_doc_list(spawn_model, String(id()))
		list = edited if not edited.is_empty() else list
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

