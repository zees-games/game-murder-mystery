extends "mm_client_spectate.gd"

## One local player, a camera and a HUD over a [MmGame], offline or against a server. Offline is
## the same world class with `authoritative` true and stand-ins; a [GSClientLink] in the registry
## under `gs_client_link` picks the connected half, `--offline` forces it. First person (F5 for third).


func describe() -> Dictionary:
	var out := {
		"offline": _offline,
		"session": _watch_id,
		"player": player != null,
		"view": "third" if third_person else "first",
	}

	if bridge != null:
		out["bridge"] = bridge.describe()

	if chat != null:
		out["chat"] = chat.describe()

	if game != null:
		out["world"] = game.describe()

	return out
