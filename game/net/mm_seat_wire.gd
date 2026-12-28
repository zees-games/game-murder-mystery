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

static var _wire: Object = null
static var _work: RefCounted = null


## A player's input and tick, one object for every behaviour, or null without the library.
static func work() -> RefCounted:
	if _work == null:
		_work = GSNativeHooks.make(&"GSSimNetPlayerWork", "players take no input and do not tick")
		if _work != null:
			_work.setup(INPUTS, SEAT_INPUTS, &"simulate_tick", false, true, false)

			# The predicted player's pull, without a script call. An older gs-sim calls the behaviour's `pull`.
			var native := wire()
			if native != null and _work.has_method(&"pull_by"):
				_work.call(&"pull_by", native, &"pull", GSFpsNetSync)

	return _work


## The one wire every behaviour shares, or null without the library.
static func wire() -> Object:
	if _wire == null and GSSim.has(&"seat_wire"):
		_wire = ClassDB.instantiate(&"GSSimSeatWire")
		_wire.call(&"setup", PULLS, SERVER_PULLS, ADOPTS, COMMANDS, false)  # perf-lint: allow dynamic_call the library is optional

	return _wire


## The commands the peers sent, onto their players. A bot has no peer and is left alone.
static func commands(behaviours: Dictionary) -> void:
	var native := wire()

	if native != null:
		native.call(&"commands", behaviours)  # perf-lint: allow dynamic_call the library is optional


## The ticked world onto everything replicated: players, then props and toys. A freed prop leaves [param bodies].
static func pull_world(behaviours: Dictionary, bodies: Dictionary, toys: Array) -> void:  # perf-lint: allow untyped_array behaviours of two kinds
	var native := wire()

	if native != null:
		native.call(&"pull_bodies", bodies, toys)  # perf-lint: allow dynamic_call the library is optional
		native.call(&"pull_all", behaviours, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call the library is optional


## One player, on registration or after a predicted tick.
static func pull(behaviour: GSNetBehaviour) -> void:
	var native := wire()

	if native != null:
		native.call(&"pull", behaviour, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call the library is optional


## One prop or toy, on registration.
static func pull_body(behaviour: GSNetBehaviour) -> void:
	var native := wire()

	if native != null:
		native.call(&"pull_bodies", {}, [behaviour])  # perf-lint: allow dynamic_call the library is optional


## A snapshot, onto the player it is about. A predicted player's node is not moved.
static func applied(behaviour: GSNetBehaviour, tick: int) -> void:
	var native := wire()

	if native != null:
		native.call(&"applied", behaviour, tick, GSFpsNetSync.timer_scale, false)  # perf-lint: allow dynamic_call the library is optional


## A frame between snapshots, onto a remote player.
static func interpolated(behaviour: GSNetBehaviour) -> void:
	var native := wire()

	if native != null:
		native.call(&"interpolated", behaviour, GSFpsNetSync.timer_scale)  # perf-lint: allow dynamic_call the library is optional
