extends RefCounted
## The replicated half of every seated player and toy, through gs-sim's [code]GSSimSeatWire[/code] in one call a
## tick. Movement and the weapon's fields are its own; the tables here are this game's: `[target, op, source, a, b]`.

const MmPlayer := preload("../mm_player.gd")
const MmController := preload("../mm_controller.gd")

## What the world left a player as, onto the behaviour.
const PULLS: Array[Array] = [
	["net_health", "copy", "health.health"],
	["net_max_health", "copy", "health.max_health"],
	["net_points", "copy", "points"],
	["net_watching", "copy", "watching"],
	["net_armed", "ask_clamp", "armed", 0, 3],
	["net_blood", "clamp", "blood", 0, 7],
	["net_flashlight", "copy", "flashlight"],
	["net_shirt", "clamp", "shirt", 0, 15],
	["net_attacks", "mask", "attacks", 15],
	["net_ready_in", "clampf", "ready_in", 0.0, 30.0],
	["net_held", "ask", "controller.has_modifier", MmController.HOLD],
	["net_beacon", "copy", "beacon"],
]

## The server's alone: the client's own warps and ping_ms differ from the snapshot (a predicted pad, replays), so
## copying them made the prediction disagree with every snapshot (a replay storm).
const SERVER_PULLS: Array[Array] = [
	["net_ping", "clamp", "ping_ms", 0, 1023],
	["net_warp", "mask", "warps", 15],
]

## A snapshot onto a mirrored player: what the server decided about it.
const ADOPTS: Array[Array] = [
	["health.max_health", "least", "net_max_health", 1.0],
	["health.health", "copy", "net_health"],
	["health.alive", "above", "net_health", 0.0],
	["points", "copy", "net_points"],
	["ping_ms", "copy", "net_ping"],
	["watching", "copy", "net_watching"],
	["held_until", "pick", "net_held", 1.0, -1.0],
	["beacon", "copy", "net_beacon"],
	["blood", "copy", "net_blood"],
	["flashlight", "copy", "net_flashlight"],
	["shirt", "copy", "net_shirt"],
	["ready_in", "copy", "net_ready_in"],
	["has_gun", "equals", "net_armed", MmPlayer.ARMED_GUN],
	["weapon_drawn", "equals", "net_armed", MmPlayer.ARMED_WEAPON],
	["attacks", "copy", "net_attacks"],
]

## What a peer asked for besides its movement.
const COMMANDS: Array[Array] = [
	["wants_use", "bits", "last_move.buttons", MmPlayer.USE_BUTTON],
	["wants_attack", "bits", "last_move.buttons", MmPlayer.ATTACK_BUTTON],
	["wants_holster", "bits", "last_move.buttons", MmPlayer.HOLSTER_BUTTON],
	["view_lag", "copy", "last_view_lag"],
]

## A command onto the behaviour, for gs-sim's [code]GSSimNetPlayerWork[/code]: `[target, op, source, bits]`.
const INPUTS: Array[Array] = [
	["last_move", "copy", "move"],
	["last_view_lag", "quarter", "view_lag_q"],
	["last_hull_q", "copy", "hull_lag_q"],
	["last_hull_back", "copy", "hull_back"],
	["last_hull_span", "copy", "hull_span"],
	["last_hull_tick", "copy", "tick"],
]

## And onto its player.
const SEAT_INPUTS: Array[Array] = []

## No props beside the toys.
const NO_BODIES: Dictionary[Variant, Variant] = {}

## The one wire every behaviour shares, or null without the library.
static var seat: Object = _make_wire()

## A player's input and tick, one object for every behaviour, or null without the library.
static var player_work: RefCounted = _make_work()


static func _make_wire() -> Object:
	if not GSSim.has(&"seat_wire"):
		return null

	var made: Object = ClassDB.instantiate(&"GSSimSeatWire")
	made.setup(PULLS, SERVER_PULLS, ADOPTS, COMMANDS, false)

	return made


static func _make_work() -> RefCounted:
	var made: RefCounted = GSNativeHooks.make(&"GSSimNetPlayerWork", "players take no input and do not tick")

	if made != null:
		made.setup(INPUTS, SEAT_INPUTS, &"simulate_tick", false, true, false)

		# The predicted player's pull, without a script call.
		if seat != null:
			made.pull_by(seat, &"pull", GSFpsNetSync)

	return made


## The commands the peers sent, onto their players. A bot has no peer and is left alone.
# native-twin: GSSimSeatWire.commands
static func commands(behaviours: Dictionary[Variant, Variant]) -> void:
	if seat != null:
		seat.commands(behaviours)


## The ticked world onto everything replicated: players, then props and toys. A freed prop leaves [param bodies].
# native-twin: GSSimSeatWire.pull_all
static func pull_world(behaviours: Dictionary[Variant, Variant], bodies: Dictionary[Variant, Variant], toys: Array[Variant]) -> void:
	if seat != null:
		seat.pull_bodies(bodies, toys)
		seat.pull_all(behaviours, GSFpsNetSync.timer_scale)


## One player, on registration or after a predicted tick.
# native-twin: GSSimSeatWire.pull
static func pull(behaviour: GSNetBehaviour) -> void:
	if seat != null:
		seat.pull(behaviour, GSFpsNetSync.timer_scale)


## A snapshot, onto the player it is about. A predicted player's node is not moved.
# native-twin: GSSimSeatWire.applied
static func applied(behaviour: GSNetBehaviour, tick: int) -> void:
	if seat != null:
		seat.applied(behaviour, tick, GSFpsNetSync.timer_scale, false)


## A frame between snapshots, onto a remote player.
# native-twin: GSSimSeatWire.interpolated
static func interpolated(behaviour: GSNetBehaviour) -> void:
	if seat != null:
		seat.interpolated(behaviour, GSFpsNetSync.timer_scale)


## One prop or toy, on registration.
static func on_body_registered(behaviour: GSNetBehaviour) -> void:
	if seat != null:
		seat.pull_bodies({}, [behaviour])
