extends "mm_game_death.gd"

## Damage from heads: the stomp rule of [code]mm_game.gd[/code]. The walk and the fall below the map are gs-sim's
## (murder/world.rs). Path-based base, no class_name.

const MmRows := preload("mm_rows.gd")

## The players' movement in one native call.
var _rows := MmRows.new(self)
## gs-sim's pass over everybody who fell.
var _landed: RefCounted = GSNativeHooks.make(&"GSSimHideRound", "nobody is stomped on")


## [param player] landed on [param victim_id]: the damage, and the bounce unless it was refused.
func _on_stomped(player: MmPlayer, victim_id: int) -> void:
	if not player.is_alive():
		return
	var state: GSFpsState = player.controller.state
	var blow := GSDamage.make(player.entity_id, victim_id, stomp.amount(), null)
	blow.context = {"why": &"stomp", "ignores_teams": true}
	blow.point = state.position
	blow.tick = _tick
	var _applied := combat.apply_damage(blow)
	if stomp.rules.bounce > 0.0 and not blow.refused:
		state.velocity.y = stomp.rules.bounce
