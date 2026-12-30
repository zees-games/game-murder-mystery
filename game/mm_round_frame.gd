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

static var _alone := GSHumanoidFigureBatch.new()
## The shared native pass, or null (said once) without the gs-sim library.
static var native: RefCounted = _make_native()

## The shared native pass, or null (said once) without the gs-sim library.
static func _make_native() -> RefCounted:
	var made: RefCounted = GSNativeHooks.make(&"GSSimRoundFrame", "murder mystery's players are not drawn")
	if made != null:
		made.setup(
			FLAGS, Vector2(1.6, 0.8), GSHumanoidFigure.AIM_LIMIT, ZeeWeaponNet.FIRE_SEQ_WRAP, PackedColorArray(SHIRTS), Color.WHITE, {}
		)
	return made


## Draws one player outside the frame loop: a tool, a suite.
# native-twin: GSSimRoundFrame.one
static func one(body: Node, hidden: bool, at: Vector3, colour: Color, batch: GSHumanoidFigureBatch) -> bool:
	return native != null and native.one(
		body, hidden, at, colour, body.get_process_delta_time(), batch if batch != null else _alone
	)
