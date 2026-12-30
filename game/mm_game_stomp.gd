extends "mm_game_death.gd"

## Damage from the world and from heads: the stomp rule and the fall below the map, of
## [code]mm_game.gd[/code]. Path-based base, no class_name.

const MmRows := preload("mm_rows.gd")

## The players' movement in one native call.
var _rows := MmRows.new(self)
## gs-sim's pass over everybody who fell.
var _landed: RefCounted = GSNativeHooks.make(&"GSSimHideRound", "nobody is stomped on")


## After everybody moved: a player who came down onto another's head hurts them (cvars `sv_stomp*`, off by
## default), and bounces. Server-side; a client sees the health arrive.
# native-twin: GSSimHideRound.resolve_stomps
func _resolve_stomps() -> void:
	if _landed != null:
		_landed.resolve_stomps(self, _pre_vy, MmPlayer, GSStomp)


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


## Somebody below the map has fallen. A height test, not a trigger volume: something falling
## fast crosses a thin trigger between two ticks without ever being inside it.
func _watch_world() -> void:
	var all := _native_tick
	if map == null or map.doc.is_empty() or all == null:
		return
	var below: Array[Variant] = all.fallen(players, map.kill_height())
	for id: StringName in below:
		var player: MmPlayer = players[id]
		var fall := GSDamage.make(0, player.entity_id, player.health.max_health * 10.0, null)
		fall.tick = _tick
		fall.context = {"why": DIED_FELL}
		var _applied := combat.apply_damage(fall)
