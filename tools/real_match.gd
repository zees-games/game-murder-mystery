extends GSGameRealMatch

## Murder-Mystery's real-match capture on gs-game's shared GSGameRealMatch (docs/real-match.md there): the shipped client offline with bots, one stretch of play.
## The game has no map picker, so it plays the map it boots into.

const MmGame := preload("res://game/mm_game.gd")


## The round opens with a grace countdown, everyone unarmed: the clip waits for the weapons to come out.
func _ready_to_film() -> bool:
	if not super._ready_to_film():
		return false
	var game: Object = client.get("game")
	return game == null or int(game.get("phase")) != MmGame.Phase.GRACE
