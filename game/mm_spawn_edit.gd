extends RefCounted

## F9 spawn editing for murder-mystery: gs-game's [GSGameMapEditSpawns] over the map document's one `players` group (team 1). [MmMap.spawn] and [MmMap.spawn_batch] read the model's points, so a saved edit moves where everybody starts and a map keeps its own spawns until somebody edits one.

const GAME_ID := "murder-mystery"
const SIDES := ["players"]
const TEAM := "1"


## The model over [param game]'s current map, whatever it is when asked.
static func make_model(game: Node) -> GSGameMapEditSpawns:
	var id_fn := func() -> String: return String(game.map.id()) if game.map != null else ""
	var base_fn := func(_map_id: String) -> Array: return GSGameMapEditSpawns.doc_points(game.map.doc, PackedStringArray(SIDES)) if game.map != null else []
	return GSGameMapEditSpawns.make(GAME_ID, id_fn, base_fn)


## The doc-shaped list (`{at, yaw}` each) of the model's points for [param map_id]; empty when the map has none.
static func make_doc_list(model: GSGameMapEditSpawns, map_id: String) -> Array[Variant]:
	var out: Array[Variant] = []
	for point: Dictionary in model.spawn_list(TEAM, map_id):
		var pos: Vector3 = point["pos"]
		out.append({"at": [pos.x, pos.y, pos.z], "yaw": float(point["yaw"])})
	return out


## Registers the model's profile set on [param wb] before it starts, and attaches F9 to [param host] once its api exists.
static func wire(game: Node, wb: GSGameWorkbench, host: Node, with_editor: bool) -> void:
	if game.spawn_model == null:
		return
	game.spawn_model.register(wb)
	host.add_child(wb)
	if with_editor:
		game.spawn_model.attach_when_ready(host, wb, func() -> Camera3D: return host.get_viewport().get_camera_3d(), func() -> Node: return game.map)
