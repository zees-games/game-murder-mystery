extends GSNetBehaviour

const MmSeatWire := preload("mm_seat_wire.gd")
const MmPlayer := preload("../mm_player.gd")

## What a networked player replicates: the movement state (gs-player-controller's own table),
## health, what shows in a hand, blood and shirt. Which side somebody is on is deliberately NOT
## here: the owner learns it from a ROLE event (docs/design.md "Roles are secret").

var player: MmPlayer = null
var bridge: Node = null

var net_position: Vector3 = Vector3.ZERO
var net_velocity: Vector3 = Vector3.ZERO
var net_yaw: float = 0.0
var net_pitch: float = 0.0
var net_crouch: float = 0.0
var net_flags: int = 0
var net_modifiers: int = 0

## The jump timers (coyote, jump buffer, cooldown), owner only, for the owner's rewind. Opt-in on gs-player-controller API 10; see its docs/networking.md.
var net_timers: int = 0

## Hit points, and the one field with a hard cap on the wire. [b]Sent against 0..1000, not the player's own maximum[/b]:
## a server that raised `player_health` mid-round would change what every earlier number MEANT, the quantisation
## version of the map-size bug (the value does not get less precise, it becomes a different value).
var net_health: float = 100.0

## What full health is, for the HUD.
var net_max_health: float = 100.0

## Points this match and the server's ping for the player, for everybody's Tab board.
var net_points: int = 0
var net_ping: int = 0

## What is in their hand where everybody can see it (`MmPlayer.armed`): nothing, the weapon
## drawn, or the gun. [b]A holstered weapon is nothing here[/b], which is the whole of the
## holster: the server never sends what a murderer carries, only what they show.
var net_armed: int = 0

## How much blood shows on them, 0..7 (`MmPlayer.blood`). Everybody's: it is the tell.
var net_blood: int = 0

## `MmPlayer.flashlight`. Everybody's: the beam is drawn for the others, and it is no role tell.
var net_flashlight: bool = false

## Their shirt this round, an index into `MmGame.SHIRTS`.
var net_shirt: int = 0

## `MmPlayer.attacks`, four bits: a change is a swing or a shot to draw.
var net_attacks: int = 0

## Seconds until their weapon or gun is ready. Owner only, for the HUD.
var net_ready_in: float = 0.0

## Held still. Owner only, for the HUD; the hold itself is a modifier in the movement state.
var net_held: bool = false

## Sitting this round out, having joined after it started.
var net_watching: bool = false

## `MmPlayer.beacon`, an administrator's mark. Everybody's.
var net_beacon: bool = false

## `MmPlayer.warps`, four bits of it: how many times the server has put this player
## somewhere rather than moved them there. See [method _forget_the_path].
var net_warp: int = 0

## The last [member net_warp] this mirror acted on.
var _seen_warp: int = -1

## Both halves of a tick, a peer's command and the step, in gs-sim. The server and the predictor call it directly; the two
## methods below are for a script that calls or extends them.
var _work: RefCounted = MmSeatWire.player_work

## Whether [method pull] is this script's own, so gs-sim may pull the predicted player itself. An override is called.
var pull_native: bool = false

## Retained, not cleared: a player whose packet was lost keeps moving in a straight line
## rather than stopping dead. The controller says the same of its own command.
var last_move: GSFpsCommand = GSFpsCommand.new()

## The newest command's view lag in ticks, or -1; see `mm_net_command.gd` view_lag_q.
var last_view_lag: float = -1.0

## The hull view the last command named (`mm_net_command.gd` hull_lag_q, `hull_back`, `hull_span`) and the tick it was for: what the hull rewind moves the other players' hulls by. -1 is no view.
var last_hull_q: int = -1
var last_hull_back: int = -1
var last_hull_span: int = 0
var last_hull_tick: int = -1

var last_state_tick: int = -1


func _register_net_vars() -> void:
	use_net_work(_work, "mm_player_net.gd")
	pull_native = _setup_pull()

	for spec in GSFpsNetSync.state_specs():
		var declaration := replicate(spec["property"], GSNetVar.Type[spec["type"]])

		if int(spec["bits"]) > 0:
			declaration.bits(int(spec["bits"]))

		if bool(spec["interpolated"]):
			declaration.interpolated()

		if spec["property"] == &"net_crouch":
			declaration.range_of(0.0, 1.0)

	# Owner-only jump timers, appended after the movement specs (declaration order is wire order).
	# Guarded: a shell without API 10 has no GSFpsNetSync.rewind_specs().
	if GSAddonApi.build_level("gs_player_controller") >= 10:
		for spec in GSFpsNetSync.rewind_specs():
			var _timers := replicate(spec["property"], GSNetVar.Type[spec["type"]]).bits(int(spec["bits"])).to_owner_only()

	replicate(&"net_health", GSNetVar.Type.FLOAT_RANGE).range_of(0.0, 1000.0).bits(12)
	replicate(&"net_max_health", GSNetVar.Type.FLOAT_RANGE).range_of(0.0, 1000.0).bits(14)
	replicate(&"net_points", GSNetVar.Type.VARINT)
	replicate(&"net_ping", GSNetVar.Type.UINT).bits(10).server_driven()
	replicate(&"net_watching", GSNetVar.Type.BOOL)
	replicate(&"net_armed", GSNetVar.Type.UINT).bits(2)
	replicate(&"net_blood", GSNetVar.Type.UINT).bits(3)
	replicate(&"net_flashlight", GSNetVar.Type.BOOL)
	replicate(&"net_shirt", GSNetVar.Type.UINT).bits(4)
	replicate(&"net_attacks", GSNetVar.Type.UINT).bits(4)
	var _ready := replicate(&"net_ready_in", GSNetVar.Type.FLOAT_RANGE).range_of(0.0, 30.0).bits(8).to_owner_only()
	var _held := replicate(&"net_held", GSNetVar.Type.BOOL).to_owner_only()

	# [b]Per-player state rather than an event[/b]: a client that joins after the admin typed
	# `beacon`, or a lost snapshot, is corrected by the next one, where an event is missed.
	replicate(&"net_beacon", GSNetVar.Type.BOOL)
	replicate(&"net_warp", GSNetVar.Type.UINT).bits(4)


func _net_apply_input(input: GSNetInput, _tick: int) -> void:
	if _work != null:
		_work.apply_input(self, input)


## On the authority the whole game ticks as one: the first behaviour through drives the world, and the bridge says all
## of them in one call. On a predicting client the one predicted player is all it may compute.
func _net_simulate(tick: int, delta: float) -> void:
	if _work != null:
		_work.simulate(self, tick, delta)


func _setup_pull() -> bool:
	var stock := get_script() as Script
	while stock != null and stock.resource_path.get_file() != "mm_player_net.gd":
		stock = stock.get_base_script()
	return stock != null and not GSNativeHooks.overridden(self, stock, PackedStringArray(["pull"]), "predicted player pull")


## What the simulation left this player as.
func pull() -> void:
	if player != null:
		MmSeatWire.pull(self)


## The server's answer, adopted wholesale: on the owner the rewind half of reconciliation. The node of a predicted
## player is not moved, because the predictor reads it as what the client is showing.
func _net_state_applied(tick: int) -> void:
	if player != null:
		MmSeatWire.applied(self, tick)


## Every frame on a remote player.
func _net_interpolated(_tick: int) -> void:
	if player != null:
		MmSeatWire.interpolated(self)
