extends RefCounted
## gs-sim's round frame for this game: every player's body, beacon and flashlight, and the killcam's record and replay,
## each in one native call a frame. There is no script version: without the library nobody is drawn.

## The shirts, one drawn per player per round. Distinct enough to say "the one in green".
const SHIRTS: Array[Color] = [
	Color(0.85, 0.2, 0.2), Color(0.2, 0.45, 0.9), Color(0.2, 0.7, 0.3), Color(0.95, 0.8, 0.15),
	Color(0.6, 0.3, 0.8), Color(0.95, 0.5, 0.1), Color(0.1, 0.75, 0.75), Color(0.95, 0.45, 0.7),
	Color(0.45, 0.3, 0.15), Color(0.92, 0.92, 0.92), Color(0.2, 0.2, 0.22), Color(0.55, 0.75, 0.2),
]
## gs-sim's WATCHERS and ARMED.
const FLAGS := 1 | 16

static var _native: Object = null
static var _asked := false
static var _alone := GSHumanoidFigureBatch.new()

## The shared native pass, or null (said once) without the gs-sim library.
static func native() -> Object:
	if _native != null or _asked:
		return _native

	_asked = true

	if not GSSim.has(&"round_frame"):
		push_error("[mm] drawing the players needs gs-sim's round_frame: install the gs-sim library")
		return null

	_native = ClassDB.instantiate(GSSim.MODULES[&"round_frame"])
	# perf-lint: allow dynamic_call the library is optional
	_native.call(
		&"setup", FLAGS, Vector2(1.6, 0.8), GSHumanoidFigure.AIM_LIMIT, ZeeWeaponNet.FIRE_SEQ_WRAP, PackedColorArray(SHIRTS), Color.WHITE, {}
	)
	return _native


## Draws one player outside the frame loop: a tool, a suite.
static func one(body: Node, hidden: bool, at: Vector3, colour: Color, batch: GSHumanoidFigureBatch) -> bool:
	var pass_native := native()

	if pass_native == null:
		return false

	# perf-lint: allow dynamic_call the library is optional
	return pass_native.call(
		&"one", body, hidden, at, colour, body.get_process_delta_time(), batch if batch != null else _alone
	)
