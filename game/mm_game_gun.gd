extends "mm_game_stomp.gd"

## The gun's drops of [code]mm_game.gd[/code], and who may pick them up. The weapon, the stab and the shot are gs-sim's (murder/attack.rs). Path-based base, no class_name.

## Every weapon's name, reach and cooldown, as gs-sim reads them.
var weapon_table: Dictionary = MmWeapons.TABLE  # perf-lint: allow untyped_array read by name in gs-sim


## The gun out of [param holder]'s hands and onto the floor at [param at].
func _drop_gun(holder: MmPlayer, at: Vector3) -> void:
	if not holder.has_gun:
		return

	holder.has_gun = false

	# Below the map, it goes to a spawn point instead: a gun nobody can reach is a round with
	# no gun.
	if map != null and at.y < map.kill_height() + 1.0:
		at = map.spawn(SPAWN_GROUP, _next_drop_id)[0]

	var drop_id := _next_drop_id
	_next_drop_id += 1
	gun_drops[drop_id] = {"at": at + Vector3(0.0, 0.05, 0.0), "dropped_by": holder.player_id, "since": _now()}
	gun_dropped.emit(drop_id, gun_drops[drop_id]["at"])
	GSLog.debug(CHANNEL, "the gun was dropped", {"by": String(holder.player_id), "at": str(at.snapped(Vector3.ONE * 0.1))})


func may_pick_up(player: MmPlayer) -> bool:
	return player != null and player.is_alive() and not player.watching and not player.has_gun \
		and not player.gun_banned and team_of(player.player_id) != MURDERERS


func _clear_drops() -> void:
	for drop_id: int in gun_drops.keys():
		gun_taken.emit(drop_id, &"")
	gun_drops.clear()
