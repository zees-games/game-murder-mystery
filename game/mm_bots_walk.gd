extends "mm_bots_doors.gd"

## The walk of [code]mm_bots.gd[/code]: along the mesh, round a door's panel, out of a pocket. Path-based
## base, no class_name.

## The script methods the native corner walk answers for: a subclass that overrides one keeps the script.
const CORNER_HOOKS: PackedStringArray = ["_next_corner_script", "_pass_within", "_body_clear", "_body_mask", "_door_rids"]
## A corner is passed only by a body within this much height of it.
const CORNER_LEVEL := 0.9

var _corner_ray: Variant = null
var _corner_walker: Variant = null
var _corner_tried := false
var _corner_ready := false
## What [method _find_detour] found: [method _write_detour]'s five points.
var _detour_points := PackedVector3Array()

## Walks [param player] along the mesh to [param goal]. Returns true when there.
func _walk_to(player: MmPlayer, command: GSFpsCommand, state: Dictionary, goal: Vector3, sprint: bool, look: bool = true, chaser: bool = false) -> bool:
	# For the soak: a bot that did not ask to walk this tick (a murderer holding still within
	# reach of its target) is waiting, whatever its old goal says.
	state["walk_at"] = now()
	# Shutting a door that stands open across the way (see the detour below).
	if _shut_door(player, command, state):
		return false
	# Stepping back out of a shut door's swing to open it (see `_open_from_clear`).
	if _open_from_clear(player, command, state):
		return false
	var at := player.controller.state.position
	var flat := Vector2(goal.x - at.x, goal.z - at.z).length()
	if player.controller.has_modifier(MmPlayer.MmController.HOLD):
		# Held (an admin's freeze): going nowhere is the rule, not being stuck, and the
		# walk starts its count afresh when let go.
		state["stuck"] = [at, now()]
		state["linger_at"] = Vector3.INF
		return false

	if flat < 0.6 and absf(goal.y - at.y) < 1.2:
		state["path"] = PackedVector3Array()
		# There: whatever held it up on the way is over.
		state["stuck_at"] = Vector3.INF
		state["stuck_count"] = 0
		state["linger_at"] = Vector3.INF
		return true

	_note_lingering(state, at, now())

	var t := now()
	if _linger_by_door(player, state, at, t):
		return false
	_refresh_path(state, at, goal, t)
	var corner := _next_corner(state, at)

	if _plan_detour(player, state, at, corner, chaser, t):
		return false
	_follow_detour(state, at, t)
	var detour: PackedVector3Array = state["detour"]
	if not detour.is_empty():
		corner = detour[0]
	var dir := Vector3(corner.x - at.x, 0.0, corner.z - at.z)
	if detour.is_empty() and _plan_open_from_clear(player, state, dir):
		return false

	# Stuck on something the mesh does not know (an open door's panel stands across a path baked
	# without doors): step round it, sideways and back, for a moment.
	if t < float(state.get("sidestep_until", -INF)) and dir.length() > 0.01:
		dir = dir.normalized().rotated(Vector3.UP, deg_to_rad(110.0) * float(state.get("sidestep_side", 1.0)))

	_step_toward(player, command, state, at, corner, dir, sprint, look)
	_unstick(player, command, state)
	return false


## A new path to [param goal] when there is none, the goal moved, or it is three seconds old.
func _refresh_path(state: Dictionary, at: Vector3, goal: Vector3, t: float) -> void:
	var path: PackedVector3Array = state["path"]
	if not path.is_empty() and (state["goal"] as Vector3).distance_to(goal) <= 1.0 and t - float(state["path_at"]) <= 3.0:
		return

	path = nav.path(at, goal) if nav.is_ready() else PackedVector3Array()
	# A path that ends where the bot stands starts on a mesh island (a landing or desk top): go
	# straight for the goal, which steps off it (`headless_bots` round 11).
	if path.size() < 2 or (path.size() == 2 and Vector2(path[1].x - at.x, path[1].z - at.z).length() < 0.5 \
			and Vector2(goal.x - at.x, goal.z - at.z).length() > 2.0):
		path = PackedVector3Array([at, goal])
	path = _off_mesh_start(state, at, goal, path)
	state["path"] = path
	state["corner"] = 1
	state["goal"] = goal
	state["path_at"] = t


## An open door's panel across the way (the mesh is baked without doors, so a path runs through
## wherever a panel stands): round its free edge, then on. Plans `state["detour"]`; true when the
## walk must stop this tick (a door to shut, a step back, or a goal given up).
func _plan_detour(player: MmPlayer, state: Dictionary, at: Vector3, corner: Vector3, chaser: bool, t: float) -> bool:
	var detour: PackedVector3Array = state.get("detour", PackedVector3Array())
	if not detour.is_empty() or t < float(state.get("detour_check", -INF)):
		state["detour"] = detour
		return false

	var round_door := _door_detour(at, corner, chaser)
	detour = round_door[1]
	if detour.is_empty() and int(round_door[0]) >= 0:
		# A panel across the way with no floor round it: shut it, as a person would, and the
		# walk opens it again away from this side. Not while standing where it swings.
		var index := int(round_door[0])
		var map: Node3D = game.get("map")
		var doors: Object = map.get("doors")
		var f: float = doors.call("fraction", index, int(game.get("_tick")))
		if not _shut_failed(state, index) \
				and not bool(doors.call("sweeps", index, at, MmPlayer.BODY_RADIUS, player.hull_height(), f, 0.0)):
			state["shut"] = {"index": index, "until": t + 1.5, "count": false}
		elif not _shut_failed(state, index) and _plan_shut_from_clear(player, state, index):
			# Standing where it swings: a step back out of its way first, then shut it.
			state["detour_check"] = t + 1.0
			return true
		else:
			# It would not shut, or there is no floor to stand clear of it on: somewhere else,
			# by another way. Giving up every second while standing in the swing of a panel
			# across a manor landing kept a bot there for twenty seconds.
			_give_up_goal(player, state)
			state["detour_check"] = t + 1.0
			return true
		state["detour_check"] = t + 0.7
	elif not detour.is_empty():
		# Round the same panel again soon after: the way on goes back through it (the path is
		# baked as if the door were not there). Somewhere else, rather than circling it
		# (`headless_bots` round 3, a bot round a village door for half a minute).
		if int(round_door[0]) == int(state.get("detour_door", -1)) and t - float(state.get("detour_at", -INF)) < DETOUR_AGAIN:
			state["detour_door"] = -1
			_give_up_goal(player, state)
			state["detour"] = PackedVector3Array()
			return true
		state["detour_door"] = int(round_door[0])
		state["detour_at"] = t
		state["detour_until"] = t + DETOUR_SECONDS
		state["detour_pose"] = _door_fraction(int(round_door[0]))
	state["detour"] = detour
	return false


## Follows the detour: dropped when the panel has moved or the time is up, stepped on when its
## first point is reached, and a fresh path from here once it is done.
func _follow_detour(state: Dictionary, at: Vector3, t: float) -> void:
	var detour: PackedVector3Array = state["detour"]
	if detour.is_empty():
		return

	var round_index := int(state.get("detour_door", -1))
	if round_index >= 0 and absf(_door_fraction(round_index) - float(state.get("detour_pose", 0.0))) > 0.05:
		# The panel has moved since the way round it was planned (somebody was opening it):
		# planned on a door still swinging, a chaser pushed into where the panel came to rest
		# for four seconds at the school's fire door (`headless_bots` round 41). Again, now.
		detour = PackedVector3Array()
		state["detour_check"] = -INF
	elif t > float(state.get("detour_until", -INF)):
		detour = PackedVector3Array()
		state["detour_check"] = t + 1.0
	elif Vector2(detour[0].x - at.x, detour[0].z - at.z).length() < 0.35:
		detour.remove_at(0)
		if detour.is_empty():
			# Past it: a fresh path from here.
			state["path"] = PackedVector3Array()
	state["detour"] = detour


## Looks and walks toward [param corner], hopping at a jump-up link's foot and crouching under a
## low ceiling.
func _step_toward(player: MmPlayer, command: GSFpsCommand, state: Dictionary, at: Vector3, corner: Vector3, dir: Vector3, sprint: bool, look: bool) -> void:
	if look:
		_look(player, command, Vector3(corner.x, player.eye_position().y + (corner.y - at.y) * 0.5, corner.z))
	state["walk_dir"] = dir
	_walk(command, dir)
	command.set_button(GSFpsCommand.BUTTON_SPRINT, sprint)

	_hop_and_duck(player, command, at, corner, dir)


## Bits of [method GSSimBotWalk.hop_and_duck].
const HOP_JUMP := 1
const HOP_CROUCH := 2
## -1 unasked: whether this gs-sim answers a bot's rays in batches and no subclass keeps its own [method _los].
var _batched := -1


# hot-script: once an instance, then one flag
func _rays_batched() -> bool:
	if _batched < 0:
		_batched = int(_sight.has_method(&"clear_count") and not MmNative.overridden(self, "mm_bots.gd", ["_los"], "bot ray batches"))  # perf-lint: allow all once a match
	return _batched == 1 and not sight_verify


# hot-script: the ray and the jump links are GSSimBotWalk.hop_and_duck; the loop below only where it cannot answer
func _hop_and_duck(player: MmPlayer, command: GSFpsCommand, at: Vector3, corner: Vector3, dir: Vector3) -> void:
	if _corner_ready and native_walk and _sight != null and _rays_batched():
		var bits: int = _corner_walker.hop_and_duck(_sight, _jump_feet, at, corner, dir, MmPlayer.BODY_HEIGHT, player.controller.state.is_grounded())
		if bits & HOP_JUMP != 0:
			command.set_button(GSFpsCommand.BUTTON_JUMP, true)
		if bits & HOP_CROUCH != 0:
			command.set_button(GSFpsCommand.BUTTON_CROUCH, true)
		return

	# A jump-up link (the annotator found a ledge within a body's jump): hop at its foot.
	if corner.y - at.y > MmPlayer.BODY_STEP + 0.05 and player.controller.state.is_grounded():
		for foot in _jump_feet:
			if Vector2(foot.x - at.x, foot.z - at.z).length() < 1.2 and absf(foot.y - at.y) < 0.6:
				command.set_button(GSFpsCommand.BUTTON_JUMP, true)
				break

	if dir.length() > 0.01:
		var ahead := at + dir.normalized() * 0.6
		if not _los(ahead + Vector3(0.0, 0.5, 0.0), ahead + Vector3(0.0, MmPlayer.BODY_HEIGHT + 0.05, 0.0)):
			command.set_button(GSFpsCommand.BUTTON_CROUCH, true)


## A bot pressed into a pocket has its path start snapped to the nearest mesh, often past the wall,
## and pushes at it for the round (`mm_motel` soak). Walks back to where the last good path began.
func _off_mesh_start(state: Dictionary, at: Vector3, goal: Vector3, path: PackedVector3Array) -> PackedVector3Array:
	if path.size() < 2:
		return path
	var start := path[0]
	var gap := Vector2(start.x - at.x, start.z - at.z).length()
	if gap < 0.5 or absf(start.y - at.y) > MmPlayer.BODY_STEP or (_corner_walker.body_clear(at, start) if _corner_ready and native_walk else _body_clear(at, start)):
		if gap < 0.5:
			state["safe_at"] = at
		return path
	var safe: Vector3 = state.get("safe_at", Vector3.INF)
	if safe == Vector3.INF or safe.distance_to(at) > 8.0 or not _los(at + Vector3(0.0, 0.5, 0.0), safe + Vector3(0.0, 0.5, 0.0)):
		return path
	var onward := nav.path(safe, goal)
	var out := PackedVector3Array([at, safe])
	for i in range(1, onward.size()):
		out.append(onward[i])
	return out


## `[door, points]`: two points round the free edge of the open panel between [param at] and
## [param corner] (this side, then past it), or `[-1, empty]` when none is in the way or there is
## no floor round its edge.
func _door_detour(at: Vector3, corner: Vector3, chaser: bool = false) -> Array:
	var map: Node3D = game.get("map")
	var doors: MmDoors = map.get("doors") if map != null else null
	var empty := PackedVector3Array()
	if doors == null or doors.count() == 0:
		return [-1, empty]
	var index := _find_detour(doors, at, corner)
	if index < 0:
		return [-1, empty]
	# Room past the free edge for a body: a gap narrower than a body (the edge near a wall)
	# is no way round, and a bot tried it for a minute in a flat's corridor.
	if not _los(_detour_points[2], _detour_points[3]):
		return [index, empty]
	# A chaser only: the gap between the free edge and a wall on the detour's side must take a
	# body, or the first waypoint wedges it. A fleeing bot keeps the door-only result.
	if chaser and not _los(_detour_points[2], _detour_points[4]):
		return [index, empty]
	var out := _detour_points.slice(0, 2)
	if nav.is_ready():
		for i in range(out.size()):
			var floor_at := nav.closest(out[i])
			if Vector2(floor_at.x - out[i].x, floor_at.z - out[i].z).length() > 0.45 or absf(floor_at.y - at.y) > MmPlayer.BODY_STEP + 0.1:
				# No way round (the free edge is against a wall): the door, but no points.
				return [index, empty]
			out[i] = floor_at
	return [index, out]


## The door whose open panel the walk from [param at] to [param corner] crosses, or -1; how to go round it is in
## [member _detour_points].
func _find_detour(doors: MmDoors, at: Vector3, corner: Vector3) -> int:
	var table := _doors_table(doors)
	if table == null:
		return _find_detour_script(doors, at, corner)
	var index: int = table.detour(at, corner, int(game.get("_tick")))  # perf-lint: allow dynamic_call (one read a walking bot)
	var points := PackedVector3Array()
	if index >= 0:
		points = table.detour_points()
	if walk_verify:
		var want := _find_detour_script(doors, at, corner)
		if want >= 0:
			_walk_verified("_find_detour points", at, points, _detour_points)
		return _walk_verified("_find_detour", at, index, want)
	_detour_points = points
	return index


func _find_detour_script(doors: MmDoors, at: Vector3, corner: Vector3) -> int:
	var to := Vector2(corner.x - at.x, corner.z - at.z)
	if to.length() < 0.05:
		return -1
	var a := Vector2(at.x, at.z)
	var heading := to.normalized()
	var b := a + heading * minf(to.length(), DETOUR_LOOK)
	var clear := MmPlayer.BODY_RADIUS + 0.08
	var tick := int(game.get("_tick"))  # perf-lint: allow dynamic_call (the script fallback; native runs it)
	# The swinging doors on this storey within reach, in document order (native when the library has it).
	var swinging := doors.near_swing(at, 3.5, MmPlayer.BODY_STEP + 0.1, MmPlayer.BODY_CROUCH)
	for index in swinging:
		var f := doors.fraction(index, tick)
		# Shut or nearly: a doorway, the use key's business.
		if f < 0.1:
			continue
		var ends := doors.panel_ends(index, f)
		var h := Vector2(ends[0].x, ends[0].z)
		var e := Vector2(ends[1].x, ends[1].z)
		var length := h.distance_to(e)
		if length < 0.1:
			continue
		var along := (e - h) / length
		var normal := Vector2(-along.y, along.x)
		var side_a := normal.dot(a - h)
		var side_b := normal.dot(b - h)
		# The panel is in the way only when the walk crosses it: the corner on its far side and the
		# crossing on the panel itself, not at its hinge end (that is the doorway, and a body
		# rubbing the frame slides past). Walking alongside it on the corner's own side is not.
		if signf(side_a) == signf(normal.dot(Vector2(corner.x, corner.z) - h)) or signf(side_a) == signf(side_b) \
				or absf(side_a - side_b) <= 0.001:
			continue
		var cross := a + (b - a) * (side_a / (side_a - side_b))
		var on := along.dot(cross - h)
		if on > 0.1 and on < length + clear:
			_write_detour(at, e, along, normal, signf(side_a) if side_a != 0.0 else 1.0)
			return index
	return -1


## The way round a panel whose free edge is at [param e], for a walk on its [param near] side, into
## [member _detour_points]: the two points to walk, the edge at a waist's height, and the ends of the two gaps a body
## has to fit.
func _write_detour(at: Vector3, e: Vector2, along: Vector2, normal: Vector2, near: float) -> void:
	var k := MmPlayer.BODY_RADIUS + 0.35
	var first := e + along * k + normal * near * 0.3
	# Past the tip by more than a body's radius: at 0.15 the line to this point passed 0.3 m from
	# it for a chaser coming back out of the pocket behind the panel, and clipped it (hs_village's
	# door 13, nine seconds against its free edge).
	var second := e + along * (MmPlayer.BODY_RADIUS + 0.12) - normal * near * k
	var edge := Vector3(e.x, at.y, e.y) + Vector3(0.0, 0.6, 0.0)
	_detour_points = PackedVector3Array([  # perf-lint: allow alloc (only with a panel in the way)
		Vector3(first.x, at.y, first.y), Vector3(second.x, at.y, second.y), edge,
		edge + Vector3(along.x, 0.0, along.y) * (k + MmPlayer.BODY_RADIUS),
		edge + Vector3(-along.y, 0.0, along.x) * near * -1.0 * (MmPlayer.BODY_RADIUS * 2.0 + 0.05)])


func _next_corner(state: Dictionary, at: Vector3) -> Vector3:
	var path: PackedVector3Array = state["path"]
	if path.is_empty():
		return at
	var corner: int = state["corner"]
	if _corner_ready and native_walk:
		var passed: int = _corner_walker.next_corner(path, corner, at)
		corner = _walk_verified("_next_corner", at, passed, _next_corner_script(path, corner, at)) if walk_verify else passed
	else:
		corner = _next_corner_script(path, corner, at)
	state["corner"] = corner
	return path[mini(corner, path.size() - 1)]


func _next_corner_script(path: PackedVector3Array, corner: int, at: Vector3) -> int:
	# Passed when near it flat and on its level (a switchback stair's flight above is over its
	# head). A sharp turn is passed only close to, or a bot cuts the corner into the jamb
	# (`headless_bots` round 13).
	while corner < path.size() - 1 and Vector2(path[corner].x - at.x, path[corner].z - at.z).length() < _pass_within(path, corner) \
			and absf(path[corner].y - at.y) < CORNER_LEVEL:
		# Not until the way to the next one is open to a body: passed early, a bot turning round
		# the end of a gallery's rail walked into the rail's end post and stood there thirteen
		# seconds (`headless_bots` round 7, the manor's landing).
		if Vector2(path[corner].x - at.x, path[corner].z - at.z).length() > CORNER_CLOSE and not _body_clear(at, path[corner + 1]):
			break
		corner += 1
	return corner


## Binds the native corner walk to this tick's world, or leaves the script answering. Each tick, before any bot asks.
func _corner_bind() -> void:
	_corner_ready = false
	if not native_walk:
		return
	if not _corner_tried:
		_corner_tried = true
		if GSSim.has(&"bot_walk") and GSSim.has(&"sight") and not MmNative.overridden(self, "mm_bots_walk.gd", CORNER_HOOKS, "bot corners"):
			var modules: Dictionary = GSSim.MODULES  # perf-lint: allow untyped_array (once a match)
			_corner_ray = ClassDB.instantiate(modules.get(&"sight", &""))
			_corner_walker = ClassDB.instantiate(modules.get(&"bot_walk", &""))
			_corner_walker.set_sight(_corner_ray)
			_corner_walker.set_rules(MmPlayer.BODY_RADIUS, MmPlayer.BODY_STEP, CORNER_CLOSE, CORNER_LEVEL)
	if _corner_walker == null:
		return
	var world := (game as Node3D).get_world_3d()  # perf-lint: allow singleton_lookup (once a tick)
	var space := world.direct_space_state if world != null else null  # perf-lint: allow singleton_lookup (once a tick)
	_corner_ray.bind(space, _body_mask(), _door_rids(), null, null, 0, Vector3.ZERO, 0.0, 0.0)  # perf-lint: allow dynamic_call (gs-sim's own bind; once a tick)
	_corner_ready = true


## What stops a walking body: walls and furniture.
func _body_mask() -> int:
	var physics: GSPhysicsLayout = game.get("physics")  # perf-lint: allow dynamic_call (one read a tick)
	return physics.layer_mask(&"world") | physics.layer_mask(&"prop") if physics != null else 1


## Whether a body walking straight from [param at] to [param to] meets no wall or furniture at a
## rail's bar height (three lines). Not the doors: that is `_door_detour`'s, and counted here a
## corner on a panel's edge was never passed (`headless_bots` round 23).
func _body_clear(at: Vector3, to: Vector3) -> bool:
	if absf(to.y - at.y) > MmPlayer.BODY_STEP:
		return true
	var flat := Vector3(to.x - at.x, 0.0, to.z - at.z)
	if flat.length() < 0.05:
		return true
	var world := (game as Node3D).get_world_3d()
	if world == null:
		return true
	var space := world.direct_space_state
	var mask := _body_mask()
	var side := flat.normalized().cross(Vector3.UP) * MmPlayer.BODY_RADIUS
	for height in [0.47, 0.97]:
		var up := Vector3(0.0, height, 0.0)
		for off in [Vector3.ZERO, side, -side]:
			var query := PhysicsRayQueryParameters3D.create(at + up + off, Vector3(to.x, at.y, to.z) + up + off, mask, _door_rids())
			if not space.intersect_ray(query).is_empty():
				return false
	return true


## Hops, steps aside, then asks for somewhere else after [constant STUCK_SECONDS] without headway.
## The count resets only [constant STUCK_LEFT] from where it first stuck; a reset on any small
## move let a step aside and back clear it for ever (`headless_bots` round 38).
func _unstick(player: MmPlayer, command: GSFpsCommand, state: Dictionary) -> void:
	var mark: Array = state["stuck"]
	var at := player.controller.state.position
	var t := now()
	if t - float(mark[1]) < STUCK_SECONDS:
		return
	var stuck := Vector2(at.x - (mark[0] as Vector3).x, at.z - (mark[0] as Vector3).z).length() < 0.3
	var first: Vector3 = state.get("stuck_at", Vector3.INF)
	if not stuck and first != Vector3.INF and Vector2(at.x - first.x, at.z - first.z).length() < STUCK_LEFT:
		# Moving, but round the same spot.
		state["stuck"] = [at, t]
		return
	# On the ground, or caught on an edge in the air without rising or falling: a bot pressed
	# into a door's jamb at the top of a camp cabin's steps hung a few centimetres up for half a
	# minute, never on the ground, so it was never stuck (`headless_bots` round 18).
	var hung := player.controller.state.mode == GSFpsState.Mode.AIR and absf(player.controller.state.velocity.y) < 1.0
	if stuck and (player.controller.state.mode == GSFpsState.Mode.GROUND or hung):
		if first == Vector3.INF:
			state["stuck_at"] = at
		# A panel it could not see coming: round it, before anything blinder.
		state["detour_check"] = -INF
		# Caught on a doorway's frame on the way through: square to the doorway's middle and
		# through, before a hop or a step aside.
		if int(state.get("stuck_count", 0)) == 0 and _through_doorway(state, at, t):
			state["stuck_count"] = 1
			state["stuck"] = [at, t]
			return
		var stream: GSRandomStream = state["stream"]
		# Every other time a hop (a kerb, a step), else a step aside. Never a hop at something
		# waist-high: that is a desk, and a bot hopped up on one stood there for half a minute
		# (`headless_bots` round 11, a school classroom).
		var ahead := _next_corner(state, at) - at
		ahead.y = 0.0
		var waist := at + Vector3(0.0, 0.6, 0.0)
		# Nor under a low ceiling (a crawl space): a hop there goes nowhere but into the floor above.
		var headroom := _los(at + Vector3(0.0, 0.5, 0.0), at + Vector3(0.0, MmPlayer.BODY_HEIGHT + 0.05, 0.0))
		var low_only := headroom and (ahead.length() < 0.01 or _los(waist, waist + ahead.normalized() * 0.8))
		# Or the next corner is a step or more up and close: a bot beside a stair's side edge (the
		# path cuts the flight's corner) pushed at a riser it can hop and sidestepped away from it
		# (`headless_bots` round 36, the camp cabin's steps, eight seconds).
		var up := _next_corner(state, at).y - at.y
		var hop_up := up > 0.3 and up < 0.8 and ahead.length() < 0.8 and headroom
		if (int(state.get("stuck_count", 0)) % 2 == 0 and low_only) or hop_up:
			command.set_button(GSFpsCommand.BUTTON_JUMP, true)
		else:
			state["sidestep_until"] = t + 0.7
			state["sidestep_side"] = 1.0 if stream.next_unit() < 0.5 else -1.0
		state["path"] = PackedVector3Array()
		state["stuck_count"] = int(state.get("stuck_count", 0)) + 1
		# Stuck three times on the way to one place: somewhere else.
		if int(state["stuck_count"]) >= 3:
			_give_up_goal(player, state)
	elif not stuck:
		state["stuck_count"] = 0
		state["stuck_at"] = Vector3.INF
	state["stuck"] = [at, t]


## Stuck within a metre of an open doorway the walk goes through: two points square to its middle,
## as the detour. The path is baked at a body's radius from the frame, so a bot a little off it
## catches the jamb (`headless_bots` round 12). Only once stuck. True when it set one.
func _through_doorway(state: Dictionary, at: Vector3, t: float) -> bool:
	var map: Node3D = game.get("map")
	var doors: Object = map.get("doors") if map != null else null
	if doors == null or not nav.is_ready():
		return false
	var corner := _next_corner(state, at)
	var tick := int(game.get("_tick"))
	var specs: Array = doors.get("doors")
	for index in range(specs.size()):
		var spec: Dictionary = (specs[index] as Dictionary)["spec"]
		if not _door_on_level(spec, at) or float(doors.call("fraction", index, tick)) < 0.9:
			continue
		var frame: Transform3D = doors.call("panel_transform", index, 0.0)
		var middle := Vector3(frame.origin.x, at.y, frame.origin.z)
		if Vector2(middle.x - at.x, middle.z - at.z).length() > 1.2:
			continue
		var normal := frame.basis.z
		normal.y = 0.0
		if normal.length() < 0.01:
			continue
		normal = normal.normalized()
		var here := normal.dot(at - middle)
		if signf(here) == signf(normal.dot(corner - middle)):
			continue
		var near := signf(here) if here != 0.0 else 1.0
		var out := PackedVector3Array([middle + normal * near * 0.6, middle - normal * near * 0.8])
		for i in range(out.size()):
			var floor_at := nav.closest(out[i])
			if Vector2(floor_at.x - out[i].x, floor_at.z - out[i].z).length() > 0.45 or absf(floor_at.y - at.y) > MmPlayer.BODY_STEP + 0.3:
				return false
			out[i] = floor_at
		state["detour"] = out
		state["detour_until"] = t + 3.0
		state["detour_door"] = -1
		state["sidestep_until"] = -INF
		return true
	return false
