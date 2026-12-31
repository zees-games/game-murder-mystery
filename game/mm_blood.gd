extends GSFxBlood
## Blood from the SHOT and DEATH events every client already gets, so the server sends nothing extra.


## A stab killed somebody standing at [param feet]: blood on the floor under them.
func on_stab(feet: Vector3) -> Node3D:
	return splat_below(feet, 4.0, 0.5, 0.8)
