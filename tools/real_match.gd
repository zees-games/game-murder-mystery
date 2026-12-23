extends GSGameRealMatch

## Murder-Mystery's real-match capture on gs-game's shared GSGameRealMatch (docs/real-match.md there): the shipped client offline with bots, one stretch of play.
## It boots into the rotation's first map; --maps changes to another through the server's own map change.

const MmGame := preload("res://game/mm_game.gd")


## The round opens with a grace countdown, everyone unarmed: the clip waits for the weapons to come out.
func _ready_to_film() -> bool:
	if not super._ready_to_film():
		return false
	var game: Object = client.get("game")
	return game == null or int(game.get("phase")) != MmGame.Phase.GRACE


func _change_map(map_id: String, mode: String) -> GSResult:
	if map_id == "boot":
		return await super._change_map(map_id, mode)
	return (client.get("game") as Object).call("change_map_now", StringName(map_id))
