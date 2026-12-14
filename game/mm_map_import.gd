extends RefCounted
## Teaches gs-map's GSMapImport this game's map documents (thin glue; the intake, the folder and ZIP walk and the dialog are the addon's).

const MmConfig := preload("mm_config.gd")
const MmMapDoc := preload("mm_map_doc.gd")
const MmCatalogue := preload("mm_catalogue.gd")


## What the refusal says this game takes.
const DROP_TAKES := "a Murder Mystery map (.json of kind murder_map, or a hideseek, prophunt or playlot map) or a folder of them"
## `"--mm-"<key> <value>` is a config option on the command line, never a dropped path.
const DROP_CONFIG_PREFIX := "--mm-"


## Teaches [param importer] (a [GSMapImport]) this game's map documents: a .json of [constant MmMapDoc.KIND], a folder or a
## .zip of them. Config options on the command line are no drops, and the paths on this process's command line are handled
## once, deferred. [param solo] says whether dropped maps may join (solo only).
static func wire(catalogue: MmCatalogue, importer: GSMapImport, solo: Callable) -> void:
	var intake := importer.intake
	intake.value_flags.append("--config")
	intake.config_prefixes = PackedStringArray([DROP_CONFIG_PREFIX])
	var config := MmConfig.new()
	intake.option_takes_value = func(_prefix: String, stem: String) -> bool: return GSMapDropIntake.config_takes_value(config, stem)
	intake.add_acceptor(DROP_TAKES, func(path: String, into: String) -> Dictionary:
		return GSMapDocDrop.accept(path, into, PackedStringArray([MmMapDoc.KIND] + MmMapDoc.FOREIGN_KINDS), intake.search_depth,
			func(doc: Dictionary, text: String, name: String, dest: String) -> Dictionary:
				return _take(catalogue, doc, text, name, dest, bool(solo.call()))))
	(func() -> void: var _taken: Dictionary = intake.take_cmdline()).call_deferred()


## One dropped document: checked as the catalogue checks one, written to [param dest] and joined to the catalogue.
static func _take(catalogue: MmCatalogue, _raw: Variant, text: String, name: String, dest: String, solo: bool) -> Dictionary[String, Variant]:
	if not solo:
		return {"error": "dropped maps play in solo only"}
	var parsed := MmMapDoc.parse_json(text, name)
	if not parsed.ok:
		return {"error": "%s %s" % [parsed.error.message, parsed.error.detail]}
	var doc: Variant = parsed.value
	var id := str(doc["id"])
	var target := dest.path_join(id + ".json")
	if catalogue.maps.has(StringName(id)) and not catalogue.dropped.has(StringName(id)) and not FileAccess.file_exists(target):
		return {"error": "%s is already one of this game's maps" % id}
	if GSMapDocDrop.write_doc(dest, id, text) == "":
		return {"error": "cannot write %s" % target}
	catalogue.add_dropped(doc, target)
	return {"added": {"id": id, "name": str(doc.get("name", id)), "title": str(doc.get("name", id)), "path": target}}
