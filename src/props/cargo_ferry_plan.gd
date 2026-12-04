class_name CargoFerryPlan
extends RefCounted
## Where the cargo pods go (M7-T11, Q11 as the maintainer extended it; M7-T34: the craft are cargo pods, T30 had maintenance bots):
## between the cargo bay between the bow's forks and a Saturn holding at the bay's hold point, **stern toward the bay** (maintainer:
## it backs in, its nose away from the station, its cargo nearest the bay). Read from the station's `cargo_bay` hardpoints and the
## freighter's boxes; no number of the bay is written here. Pure, in the station's frame.
##
## A route runs from inside the bay's back wall (where a pod launches and lands, hidden by the wall), out along its own lane through
## the throat and the slot between the forks, and ends a few metres behind one of the freighter's blocks; the return lane is the other
## side of the bay's line, so pods going and coming never share a lane.
##
## `for_freighter` (M7-T30) plans the pods carrying any Saturn's cargo from its break-up chunks' boxes: one `CargoTrip` a block, in
## the order they come off (the end nearest the bay first), each keeping clear of the hull and of the blocks still on it. A pod holds
## a block's end face with both hands, so it waits a little more than its reach off the face and comes the last metres straight in.

## The freighter's three cargo pods, as its collision boxes name them.
const POD_NAMES: Array[String] = ["top_pod", "low_pod_r", "low_pod_l"]
## How far behind a block's aft face a cargo pod of the T11 shuttle hovers (`build`), metres.
const STANDOFF_M: float = 8.0
## The cargo pod's hands (M7-T33, its `grips` with the arms out, `CargoPodPose`): how far ahead of the craft's centre the grip points
## are and how far below it; the gap it leaves to the face it holds; its half length behind its centre. Checked against the asset by
## `test_cargo_pod_grip`.
const GRIP_AHEAD_M: float = 3.7
const GRIP_BELOW_M: float = 0.3975
const GRIP_GAP_M: float = 0.15
const HOLD_REACH_M: float = GRIP_AHEAD_M + GRIP_GAP_M
const CRAFT_HALF_M: float = 3.0
## The last straight leg of a pod's way to its hold, toward the face it takes, m.
const APPROACH_IN_M: float = 10.0
## The lanes' offsets from the bay's line: out one side, back the other, and how high each flies (m).
const LANE_X_M: float = 9.0
const LANE_Y_M: float = 4.0
## Metres between control points along the straight, and the length over which a route moves from its lane to its pod's place.
const SPACING_M: float = 300.0
const BLEND_M: float = 160.0
## How far inside the bay's back wall a route starts and ends (a cargo pod is hidden by the wall there), metres.
const SINK_M: float = 5.0
## Carrying (M7-T30). A block longer than this has two cargo pods, front and back, m.
const LONG_POD_M: float = 60.0
## The lifts tried off the hull, m; the gap a lifted block keeps from the Saturn's boxes as it slides aft, and a cargo pod's
## centre from them.
const LIFTS_M: Array[float] = [6.0, 10.0, 15.0, 20.0, 25.0, 30.0, 35.0, 40.0, 45.0, 50.0, 60.0]
const SWEEP_CLEAR_M: float = 6.0
const GRAB_CLEAR_M: float = 5.0
## How far an empty cargo pod's approach keeps (its centre) from the Saturn's boxes, and the sideways steps tried to find it, m.
const BOT_CLEAR_M: float = 7.0
const SIDESTEPS_M: Array[float] = [0.0, 6.0, 12.0, 18.0, 24.0, 30.0, 40.0, 50.0, 60.0, 80.0]
## How round an empty cargo pod's turns near the Saturn are, m.
const CORNER_M: float = 12.0
## A pod clears the stern by this before it turns for the bay, m, and eases onto the bay's line over this length.
const STERN_MARGIN_M: float = 40.0
const CARRY_BLEND_M: float = 200.0
## A tank's turn onto its side ends this far short of the bay's mouth (its leading face) and takes this long, m.
const ROLL_DONE_M: float = 80.0
const ROLL_LENGTH_M: float = 120.0
## Its cargo pods may let a block go only while its leading face is this far short of the bay's mouth, m.
const DROP_SHORT_M: float = 60.0
## The convoy (M10-T101, Q131): a cargo pod waiting at its hold keeps its centre this far from another block carried past and from
## another pod's way, m; the check looks this far past the stern, where every block has joined the bay's line.
const CRAFT_CLEAR_M: float = 9.0
const SWEEP_STEP_M: float = 4.0
const ROUTE_STEP_M: float = 3.0
## One wave (Q134): a cargo pod waiting on its way while a block in its own block's way is worked keeps this far from that block,
## and from the pods holding it, wherever it goes, m. Past its face a block's pods reach this far (hands and craft), m.
const STAGE_CLEAR_M: float = 15.0
const CREW_REACH_M: float = HOLD_REACH_M + CRAFT_HALF_M
## Blocks taken off a spindle are all taken at one spot past the stern: each later one's cargo pod waits this far beside its way in,
## a side each in turn, while the one before is carried off, m.
const WAIT_ASIDE_M: float = 30.0

var valid: bool = false
var error: String = ""
## The hold point (the freighter's origin) and the bay's entry, in the station's frame.
var hold: Vector3 = Vector3.ZERO
var entry: Vector3 = Vector3.ZERO
## The unit vector from the hold point toward the bay.
var axis: Vector3 = Vector3.BACK
## The freighter's orientation in the station's frame: its nose (-Z) away from the bay.
var freighter_basis: Basis = Basis.IDENTITY
## The bay's back wall's z, the throat's front z, the bay's floor-to-roof middle height.
var wall_z: float = 0.0
var throat_z: float = 0.0
var lane_y: float = 0.0
## Where a shuttling cargo pod waits behind each block (`POD_NAMES` order, those found), and each pod's box in the station's frame.
var pod_stops: Array[Vector3] = []
var pod_boxes: Array[AABB] = []
## `for_freighter`: the pods' trips in unloading order (loading is the reverse), and the bay's middle the pods fly through.
var trips: Array[CargoTrip] = []
var bay_mid: Vector3 = Vector3.ZERO
## The stern's z (station frame), and beyond it (+Z) where every block's way has joined the bay's line.
var stern_z: float = 0.0
var line_z: float = 0.0

var _conflicts: Dictionary = {}
var _stages: Dictionary = {}
var _clear_zs: Dictionary = {}


## The plan for `bay` (`StationHardpoints.cargo_bay`) and the freighter's collision `shapes` (`Hardpoints.load_collision_only`).
static func build(bay: Dictionary, shapes: Array[Dictionary]) -> CargoFerryPlan:
	var plan := CargoFerryPlan.new()
	for key: String in ["cargo_bay_hold", "cargo_bay_entry", "cargo_bay_clear_min", "cargo_bay_clear_max"]:
		if not bay.get(key) is Vector3:
			plan.error = "the cargo bay has no %s" % key
			return plan
	plan.hold = bay["cargo_bay_hold"]
	plan.entry = bay["cargo_bay_entry"]
	plan.axis = (plan.entry - plan.hold).normalized()
	if plan.axis.dot(Vector3.BACK) < 0.999:
		plan.error = "the cargo bay's line does not run along +Z"
		return plan
	plan.freighter_basis = Basis.looking_at(-plan.axis, Vector3.UP)
	var clear_min: Vector3 = bay["cargo_bay_clear_min"]
	var clear_max: Vector3 = bay["cargo_bay_clear_max"]
	plan.throat_z = clear_min.z
	plan.wall_z = clear_max.z + 2.0
	plan.lane_y = plan.entry.y
	for pod_name: String in POD_NAMES:
		for entry: Dictionary in shapes:
			if entry.get("name") != pod_name or not entry["shape"] is BoxShape3D:
				continue
			var size: Vector3 = (entry["shape"] as BoxShape3D).size
			var centre: Vector3 = (entry["transform"] as Transform3D).origin
			var aft: Vector3 = plan.hold + plan.freighter_basis * (centre + Vector3(0.0, 0.0, size.z * 0.5))
			plan.pod_stops.append(aft + plan.axis * STANDOFF_M)
			var world_centre: Vector3 = plan.hold + plan.freighter_basis * centre
			var world_size: Vector3 = (plan.freighter_basis * size).abs()
			plan.pod_boxes.append(AABB(world_centre - world_size * 0.5, world_size))
	if plan.pod_stops.is_empty():
		plan.error = "the freighter has no cargo pods (%s)" % ", ".join(POD_NAMES)
		return plan
	plan.valid = true
	return plan


## The freighter's pose in the station's frame: at the hold point, stern toward the bay.
func freighter_transform() -> Transform3D:
	return Transform3D(freighter_basis, hold)


## Where a shuttling cargo pod of `lane` (any whole number) goes and comes back: `[out, back]` routes to the pod behind which it waits (`lane` picks
## the pod, round and round) and the side of the bay's line it goes out on (the return is the other side, a little lower).
func routes_for(lane: int) -> Array[BotRoute]:
	var stop: Vector3 = pod_stops[lane % pod_stops.size()]
	var side: float = (-1.0 if lane % 2 == 0 else 1.0) * LANE_X_M
	var out := BotRoute.from_points(_points(Vector2(side, lane_y + LANE_Y_M), stop))
	var back_points := _points(Vector2(-side, lane_y - LANE_Y_M), stop)
	back_points.reverse()
	return [out, BotRoute.from_points(back_points)]


# Control points from the bay's back wall, out along the lane (x, y) and in to `stop`. The bay's line runs along +Z (checked in `build`),
# so the way out is toward -Z.
func _points(lane: Vector2, stop: Vector3) -> PackedVector3Array:
	var points := PackedVector3Array()
	points.append(Vector3(lane.x * 0.3, lane.y, wall_z + SINK_M))
	points.append(Vector3(lane.x, lane.y, wall_z - 8.0))
	points.append(Vector3(lane.x, lane.y, throat_z - 20.0))
	var z: float = throat_z - SPACING_M
	while z > stop.z + BLEND_M + 0.5 * SPACING_M:
		points.append(Vector3(lane.x, lane.y, z))
		z -= SPACING_M
	# The last stretch: the lane eases onto the pod's place.
	var z_from: float = points[points.size() - 1].z
	for k: int in 3:
		var t: float = float(k + 1) / 3.0
		var eased: float = t * t * (3.0 - 2.0 * t)
		points.append(Vector3(lerpf(lane.x, stop.x, eased), lerpf(lane.y, stop.y, eased), lerpf(z_from, stop.z, t)))
	return points


## The cargo pods' plan for the Saturn whose break-up chunks are `chunks` (`{name, box}`, its own frame; the cargo ones carried) and whose
## collision shapes are `collision` (`Hardpoints.load_collision_only`; what stays on the ship), held at `bay`'s hold point (or at
## `at`, its origin in the station's frame, when given).
static func for_freighter(bay: Dictionary, chunks: Array[Dictionary], collision: Array[Dictionary], at: Variant = null) -> CargoFerryPlan:
	var plan := CargoFerryPlan.new()
	for key: String in ["cargo_bay_hold", "cargo_bay_entry", "cargo_bay_clear_min", "cargo_bay_clear_max"]:
		if not bay.get(key) is Vector3:
			plan.error = "the cargo bay has no %s" % key
			return plan
	plan.hold = at if at is Vector3 else bay["cargo_bay_hold"]
	plan.entry = bay["cargo_bay_entry"]
	plan.axis = ((bay["cargo_bay_entry"] as Vector3) - (bay["cargo_bay_hold"] as Vector3)).normalized()
	if plan.axis.dot(Vector3.BACK) < 0.999:
		plan.error = "the cargo bay's line does not run along +Z"
		return plan
	plan.freighter_basis = Basis.looking_at(-plan.axis, Vector3.UP)
	var clear_min: Vector3 = bay["cargo_bay_clear_min"]
	var clear_max: Vector3 = bay["cargo_bay_clear_max"]
	plan.throat_z = clear_min.z
	plan.wall_z = clear_max.z + 2.0
	plan.lane_y = plan.entry.y
	plan.bay_mid = (clear_min + clear_max) * 0.5
	var xf: Transform3D = plan.freighter_transform()
	var pods: Array[Dictionary] = []
	for entry: Dictionary in chunks:
		if FreighterCargo.is_cargo(String(entry["name"])):
			# A spindle's blocks come off aft (the plan's way off the hull); one that slides any other way cannot be planned.
			if float(entry.get("slide_m", 0.0)) > 0.0 and (entry.get("slide", Vector3.ZERO) as Vector3).dot(Vector3.BACK) < 0.999:
				plan.error = "%s slides off its spindle along %s, not aft" % [entry["name"], entry["slide"]]
				return plan
			pods.append({"name": entry["name"], "local": entry["box"], "box": _moved(xf, entry["box"]), "slide_m": entry.get("slide_m", 0.0)})
	if pods.is_empty():
		plan.error = "the freighter has no cargo chunks (pod*, tank*)"
		return plan
	# Nearest the bay first; pods level with each other keep the chunks' order.
	var order: Array[int] = []
	for i: int in pods.size():
		order.append(i)
	order.sort_custom(func(a: int, b: int) -> bool:
		var za: float = (pods[a]["box"] as AABB).end.z
		var zb: float = (pods[b]["box"] as AABB).end.z
		return za > zb + 0.5 or (absf(za - zb) <= 0.5 and a < b))
	var fixed: Array[AABB] = []
	var stern_z: float = -INF
	for entry: Dictionary in collision:
		var box: AABB = _shape_box(entry)
		if box.size == Vector3.ZERO:
			continue
		var inside_cargo: bool = false
		for pod: Dictionary in pods:
			inside_cargo = inside_cargo or (pod["local"] as AABB).grow(0.01).has_point(box.get_center())
		if not inside_cargo:
			fixed.append(_moved(xf, box))
	for entry: Dictionary in chunks:
		stern_z = maxf(stern_z, _moved(xf, entry["box"]).end.z)
	plan.stern_z = stern_z
	var longest: float = 0.0
	for pod: Dictionary in pods:
		longest = maxf(longest, (pod["box"] as AABB).size.z)
	plan.line_z = stern_z + longest * 0.5 + STERN_MARGIN_M + CARRY_BLEND_M
	var obstacles_of: Array = []
	for n: int in order.size():
		var obstacles: Array[AABB] = fixed.duplicate()
		for later: int in range(n + 1, order.size()):
			obstacles.append(pods[order[later]]["box"])
		obstacles_of.append(obstacles)
		var trip: CargoTrip = plan._trip(pods[order[n]], obstacles, stern_z, [], n)
		if trip == null:
			return plan
		plan.trips.append(trip)
	plan.valid = true
	# One wave (Q134): the pods of a block in another's way whose ways give them nowhere to wait go round that one's work instead.
	for n: int in order.size():
		var wide: Array[AABB] = []
		for a: int in n:
			if plan.conflicts(a, n) and not plan.staged(a, n):
				wide.append_array(plan._sweep(plan.trips[a]))
		if wide.is_empty():
			continue
		var wider: CargoTrip = plan._trip(pods[order[n]], obstacles_of[n], stern_z, wide, n)
		if wider != null:
			plan.trips[n] = wider
			plan._conflicts.clear()
			plan._stages.clear()
			plan._clear_zs.clear()
	plan.error = ""
	return plan


## Whether trips `a` and `b` (indices into `trips`, `a` coming off first) must be worked one after the other (M10-T101): each trip
## is planned with the blocks before it gone, so a convoy may not work `b` while `a` is still on the hull if `b`'s pods would fly
## or wait too near `a`'s block, nor carry `a` past where `b`'s pods wait, nor send either's pods past where the other's wait.
func conflicts(a: int, b: int) -> bool:
	var key: int = a * 1000 + b
	if not _conflicts.has(key):
		_conflicts[key] = _conflict(trips[a], trips[b])
	return bool(_conflicts[key])


## One wave (Q134): where cargo pod `k` of trip `b` waits on its way out while trip `a` (`conflicts(a, b)`, off first) is worked,
## metres along that way; its whole way when its hold is clear of `a`'s work, -1 when nowhere is (`b` then waits for `a` to be
## done). Loading, the pod backs off to the same place once it has let `b` go, until `a` is on.
func stage_s(a: int, b: int, k: int) -> float:
	var key: int = (a * 1000 + b) * 10 + k
	if not _stages.has(key):
		_stages[key] = _stage(trips[a], trips[b], k)
	return float(_stages[key])


## Whether every cargo pod of trip `b` has somewhere to wait while trip `a` is worked (`stage_s`).
func staged(a: int, b: int) -> bool:
	for k: int in trips[b].bot_count():
		if stage_s(a, b, k) < 0.0:
			return false
	return true


## The station z beyond which (toward the bay) trip `a`'s block and its pods keep clear of trip `b`'s block on the hull and of its
## pods waiting or going on to it: unloading, `b` goes on once `a` is past it; loading, `a` comes no nearer until `b` is on and
## its pods have backed off.
func clear_z(a: int, b: int) -> float:
	var key: int = a * 1000 + b
	if not _clear_zs.has(key):
		var later: CargoTrip = trips[b]
		var top: float = (later.pose_at(0.0) * AABB(-later.size * 0.5, later.size)).end.z
		for k: int in later.bot_count():
			var route: BotRoute = later.out_routes[k]
			var at: float = maxf(stage_s(a, b, k), 0.0)
			while at < route.length_m:
				top = maxf(top, route.point_at(at).z)
				at += ROUTE_STEP_M
			top = maxf(top, route.point_at(route.length_m).z)
		_clear_zs[key] = top + STAGE_CLEAR_M
	return float(_clear_zs[key])


# The last place on pod `k`'s way to `later`'s block before it would pass `first`'s block or pods waiting on the hull, past the
# lane and far from wherever `first` and its pods go.
func _stage(first: CargoTrip, later: CargoTrip, k: int) -> float:
	var route: BotRoute = later.out_routes[k]
	var box: Array[AABB] = [first.pose_at(0.0) * AABB(-first.size * 0.5, first.size)]
	var holds: PackedVector3Array = _holds(first)
	var swept: Array[AABB] = _sweep(first)
	var crew := PackedVector3Array()
	var s: float = 0.0
	while s <= first.carry.length_m and first.pose_at(s).origin.z - first.size.z * 0.5 <= line_z:
		for c: int in first.bot_count():
			if first.grab_s[c] <= s:
				crew.append(first.bot_position(c, s))
		s += SWEEP_STEP_M
	# Off a spindle: its own spot beside the way in, if the first block's work keeps clear of it.
	if k < later.wait_s.size():
		var spot: Vector3 = route.point_at(later.wait_s[k])
		var clear: bool = _clearance(spot, swept) >= STAGE_CLEAR_M and _nearest(spot, crew) >= STAGE_CLEAR_M
		return later.wait_s[k] if clear and _nearest(spot, holds) >= CRAFT_CLEAR_M else -1.0
	var short_z: float = stern_z + STERN_MARGIN_M - CargoFerryJob.LANE_SHORT_M
	var best: float = -1.0
	var at: float = 0.0
	while true:
		var here: float = minf(at, route.length_m)
		var p: Vector3 = route.point_at(here)
		if _clearance(p, box) < GRAB_CLEAR_M or _nearest(p, holds) < CRAFT_CLEAR_M:
			break
		if p.z < short_z and _clearance(p, swept) >= STAGE_CLEAR_M and _nearest(p, crew) >= STAGE_CLEAR_M:
			best = here
		if here >= route.length_m:
			break
		at += ROUTE_STEP_M
	return best


# A trip's block along its way until it is on the bay's line.
func _sweep(trip: CargoTrip) -> Array[AABB]:
	var out: Array[AABB] = []
	var s: float = 0.0
	while s <= trip.carry.length_m:
		var moved: AABB = trip.pose_at(s) * AABB(-trip.size * 0.5, trip.size)
		if moved.position.z > line_z:
			break
		out.append(moved)
		s += SWEEP_STEP_M
	return out


static func _nearest(p: Vector3, points: PackedVector3Array) -> float:
	var least: float = INF
	for q: Vector3 in points:
		least = minf(least, p.distance_to(q))
	return least


func _conflict(first: CargoTrip, later: CargoTrip) -> bool:
	var box: Array[AABB] = [first.pose_at(0.0) * AABB(-first.size * 0.5, first.size)]
	var holds_first: PackedVector3Array = _holds(first)
	var holds_later: PackedVector3Array = _holds(later)
	# The later block's pods flying out to it, or waiting there, too near the first block still on the hull.
	for route: BotRoute in later.out_routes:
		for p: Vector3 in _near_points(route):
			if _clearance(p, box) < GRAB_CLEAR_M:
				return true
	# Either's pods flying past where the other's wait.
	for pair: Array in [[later.out_routes, holds_first], [first.out_routes, holds_later]]:
		for route: BotRoute in pair[0]:
			for p: Vector3 in _near_points(route, CargoFerryPlan.APPROACH_IN_M + 2.0):
				for h: Vector3 in pair[1]:
					if p.distance_to(h) < CRAFT_CLEAR_M:
						return true
	# The later block carried past the first one still on the hull (closer than it sits beside it there).
	var at: float = 0.0
	var beside: float = _gap(later.pose_at(0.0) * AABB(-later.size * 0.5, later.size), box[0])
	while at <= later.carry.length_m:
		var moved: AABB = later.pose_at(at) * AABB(-later.size * 0.5, later.size)
		if moved.position.z > line_z:
			break
		var gap: float = _gap(moved, box[0])
		if gap < SWEEP_CLEAR_M and gap < beside - 0.5:
			return true
		at += SWEEP_STEP_M
	# The first block, and its pods holding it, carried past where the later block's pods wait.
	var s: float = 0.0
	while s <= first.carry.length_m:
		var pose: Transform3D = first.pose_at(s)
		if pose.origin.z - first.size.z * 0.5 > line_z:
			break
		var swept: Array[AABB] = [pose * AABB(-first.size * 0.5, first.size)]
		for h: Vector3 in holds_later:
			if _clearance(h, swept) < CRAFT_CLEAR_M:
				return true
			for k: int in first.bot_count():
				if first.grab_s[k] <= s and first.bot_position(k, s).distance_to(h) < CRAFT_CLEAR_M:
					return true
		s += SWEEP_STEP_M
	return false


# Where a trip's cargo pods take hold of its block (and, loading, let go of it).
static func _holds(trip: CargoTrip) -> PackedVector3Array:
	var out := PackedVector3Array()
	for k: int in trip.bot_count():
		out.append(trip.bot_position(k, trip.grab_s[k]))
	return out


# Points along a pod's way out that lie short of the bay's line (where the convoy's ways part), leaving out the last `skip_end` m.
func _near_points(route: BotRoute, skip_end: float = 0.0) -> PackedVector3Array:
	var out := PackedVector3Array()
	var at: float = 0.0
	while at <= route.length_m - skip_end:
		var p: Vector3 = route.point_at(at)
		if p.z <= line_z:
			out.append(p)
		at += ROUTE_STEP_M
	return out


# One pod's trip, keeping clear of `obstacles` (the Saturn's boxes and the pods still on it, station frame), its pods' ways in
# from the side kept wide of `wide` (another block's way off the hull); `rank` is its place in the plan's order. Null and `error`
# when no lift off the hull clears them.
func _trip(pod: Dictionary, obstacles: Array[AABB], stern_z: float, wide: Array[AABB] = [], rank: int = 0) -> CargoTrip:
	var trip := CargoTrip.new()
	var box: AABB = pod["box"]
	var local: AABB = pod["local"]
	trip.pod_name = pod["name"]
	trip.size = local.size
	trip.hull_basis = freighter_basis
	trip.roll = trip.pod_name.begins_with("tank")
	trip.wall_z = wall_z
	trip.sink_m = SINK_M
	var c0: Vector3 = box.get_center()
	var half: Vector3 = box.size * 0.5
	var across: Vector3 = c0 - hold
	across.z = 0.0
	var outboard: Vector3 = across.normalized() if across.length() > 1.0 else Vector3.UP
	var two: bool = local.size.z > LONG_POD_M
	var reach: float = half.z + HOLD_REACH_M
	trip.offsets = [axis * reach] as Array[Vector3]
	if two:
		trip.offsets.append(-axis * reach)
	# A pod on a spindle (the Bokmai's, Q131) slides off it on its own, aft between the engines and out past the stern, and is taken
	# there: the blocks behind it on the spindle are gone first, so first in, last out.
	var spindle: bool = float(pod.get("slide_m", 0.0)) > 0.0
	var at_hull: Array[bool] = []
	for off: Vector3 in trip.offsets:
		at_hull.append(not spindle and _clearance(c0 + off, obstacles) >= GRAB_CLEAR_M)
	if not spindle and not at_hull[0] and (not two or not at_hull[1]):
		error = "%s: neither end can be held on the hull" % trip.pod_name
		return null
	# Mounts reaching into the pod's front (a Saturn 3's pylons) are left behind by sliding it aft first; mounts along its side (the
	# arms, the braces) by lifting it off.
	var slide: float = 0.0
	var aside: Array[AABB] = []
	for other: AABB in obstacles:
		if other.intersects(box) and other.get_center().z < box.position.z:
			slide = maxf(slide, other.end.z - box.position.z + SWEEP_CLEAR_M)
		else:
			aside.append(other)
	if spindle:
		slide = maxf(slide, maxf(float(pod["slide_m"]), stern_z - box.position.z + SWEEP_CLEAR_M))
	var lift: float = -1.0
	for u: float in LIFTS_M:
		var moved := AABB(box.position + axis * slide + outboard * u, box.size)
		var swept: AABB = moved.merge(AABB(moved.position + axis * (stern_z - moved.position.z + STERN_MARGIN_M), moved.size))
		var ok: bool = true
		for other: AABB in aside:
			ok = ok and _gap(swept, other) >= SWEEP_CLEAR_M
		for k: int in trip.offsets.size():
			if not at_hull[k]:
				var held: Vector3 = c0 + axis * slide + (Vector3.ZERO if spindle else outboard * u) + trip.offsets[k]
				ok = ok and _clearance(held, obstacles) >= GRAB_CLEAR_M
		if ok:
			lift = u
			break
	if lift < 0.0:
		error = "%s: no lift off the hull clears the Saturn" % trip.pod_name
		return null
	var slid: Vector3 = c0 + axis * slide
	var p1: Vector3 = slid + outboard * lift
	var gate_z: float = stern_z + half.z + STERN_MARGIN_M
	var lane := Vector2(bay_mid.x, bay_mid.y)
	# Off the hull in straight moves (it stops at each corner), then a smooth way to the bay.
	var off := PackedVector3Array([c0])
	if slide > 0.0:
		off.append(slid)
	off.append(p1)
	# Evenly spaced, so the spline neither loops back at the corner nor swings wide.
	var points := PackedVector3Array()
	var legs: int = maxi(1, ceili((gate_z - p1.z) / (CARRY_BLEND_M / 3.0)))
	for k: int in legs + 1:
		points.append(Vector3(p1.x, p1.y, lerpf(p1.z, gate_z, float(k) / float(legs))))
	for k: int in 3:
		var t: float = float(k + 1) / 3.0
		var eased: float = t * t * (3.0 - 2.0 * t)
		points.append(Vector3(lerpf(p1.x, lane.x, eased), lerpf(p1.y, lane.y, eased), gate_z + CARRY_BLEND_M * t))
	var z: float = gate_z + CARRY_BLEND_M + SPACING_M
	while z < throat_z - 20.0 - 0.5 * SPACING_M:
		points.append(Vector3(lane.x, lane.y, z))
		z += SPACING_M
	points.append(Vector3(lane.x, lane.y, throat_z - 20.0))
	points.append(Vector3(lane.x, lane.y, wall_z - 8.0))
	points.append(Vector3(lane.x, lane.y, wall_z + SINK_M + half.z + (HOLD_REACH_M + CRAFT_HALF_M + 2.0 if two else 0.0)))
	trip.carry = BotRoute.joined([BotRoute.from_corners(off, 0.0), BotRoute.from_points(points)] as Array[BotRoute])
	trip.unberth_s = _s_nearest(trip.carry, p1)
	if slide > 0.0:
		trip.stops.append(_s_nearest(trip.carry, slid))
	trip.stops.append(trip.unberth_s)
	trip.commit_s = _s_at_z(trip.carry, throat_z - DROP_SHORT_M - half.z)
	trip.roll_to_z = throat_z - ROLL_DONE_M - half.z
	trip.roll_from_z = trip.roll_to_z - ROLL_LENGTH_M
	var taken_s: float = _s_nearest(trip.carry, slid) if spindle else trip.unberth_s
	# Every block off a spindle is taken at the same spot: past the first, each pod comes in by a spot of its own beside its way.
	var wait_off := Vector3.ZERO
	if spindle and rank > 0:
		wait_off = axis.cross(outboard).normalized() * WAIT_ASIDE_M * ceilf(float(rank) * 0.5) * (1.0 if rank % 2 == 1 else -1.0)
	for k: int in trip.offsets.size():
		trip.grab_s.append(0.0 if at_hull[k] else taken_s)
		var route: BotRoute = _approach(k, trip.bot_position(k, trip.grab_s[k]), trip.offsets[k].normalized(), outboard, obstacles,
				trip.pose_at(trip.grab_s[k]) * AABB(-local.size * 0.5, local.size), stern_z, wide, wait_off)
		if route == null:
			error = "%s: cargo pod %d finds no clear way to its hold" % [trip.pod_name, k]
			return null
		trip.out_routes.append(route)
		if wait_off != Vector3.ZERO:
			var pre: Vector3 = trip.bot_position(k, trip.grab_s[k]) + trip.offsets[k].normalized() * APPROACH_IN_M
			trip.wait_s.append(_s_nearest(route, pre + wait_off))
	return trip


# A pod's route from the bay's back wall to its hold `grab` (on lane `k`): down the lane, round behind the stern, in from the side
# to `APPROACH_IN_M` off the hold along `out` (from the block toward the hold) and straight in, nose first. It steps outboard until
# the way clears `obstacles` and the block `own` (only the last leg comes closer to `own` than a hold's clearance), and its way in
# from the side keeps `STAGE_CLEAR_M` off `wide`. With `aside`, it comes in by its waiting spot that far beside the hold's approach.
func _approach(k: int, grab: Vector3, out: Vector3, outboard: Vector3, obstacles: Array[AABB], own: AABB, stern_z: float,
		wide: Array[AABB] = [], aside: Vector3 = Vector3.ZERO) -> BotRoute:
	var pre: Vector3 = grab + out * APPROACH_IN_M
	var gate_z: float = maxf(stern_z + STERN_MARGIN_M, maxf(grab.z, pre.z) + 30.0)
	var around: Array[AABB] = obstacles.duplicate()
	around.append(own)
	for w: float in ([0.0] if aside != Vector3.ZERO else SIDESTEPS_M):
		var side: Vector3 = pre + outboard * w + aside
		var gate := Vector3(side.x, side.y, gate_z)
		# The way in from the side need only be as clear as the hold itself.
		var ok: bool = true
		for i: int in 41:
			var t: float = float(i) / 40.0
			ok = ok and _clearance(gate.lerp(side, t), around) >= BOT_CLEAR_M
			ok = ok and (wide.is_empty() or _clearance(gate.lerp(side, t), wide) >= STAGE_CLEAR_M)
			ok = ok and _clearance(side.lerp(pre, t), around) >= GRAB_CLEAR_M
			ok = ok and _clearance(pre.lerp(grab, t), obstacles) >= GRAB_CLEAR_M
		if not ok:
			continue
		var lane := _points(Vector2((-1.0 if k == 0 else 1.0) * LANE_X_M, lane_y + LANE_Y_M), gate)
		var near := PackedVector3Array([gate])
		if w > 0.0 or aside != Vector3.ZERO:
			near.append(side)
		near.append(pre)
		near.append(grab)
		return BotRoute.joined([BotRoute.from_points(lane), BotRoute.from_corners(near, CORNER_M)] as Array[BotRoute])
	return null


# The least distance from `p` to any of `boxes`.
static func _clearance(p: Vector3, boxes: Array[AABB]) -> float:
	var least: float = INF
	for b: AABB in boxes:
		var d: Vector3 = (b.position - p).max(p - b.end).max(Vector3.ZERO)
		least = minf(least, d.length())
	return least


# The gap between two boxes (0 when they touch or overlap).
static func _gap(a: AABB, b: AABB) -> float:
	var d: Vector3 = (b.position - a.end).max(a.position - b.end).max(Vector3.ZERO)
	return d.length()


static func _moved(xf: Transform3D, box: AABB) -> AABB:
	return xf * box


# A collision shape's box in the Saturn's frame (capsules and cylinders by their bounds).
static func _shape_box(entry: Dictionary) -> AABB:
	var size := Vector3.ZERO
	var shape: Variant = entry.get("shape")
	if shape is BoxShape3D:
		size = (shape as BoxShape3D).size
	elif shape is CapsuleShape3D:
		size = Vector3(2.0 * (shape as CapsuleShape3D).radius, (shape as CapsuleShape3D).height, 2.0 * (shape as CapsuleShape3D).radius)
	elif shape is CylinderShape3D:
		size = Vector3(2.0 * (shape as CylinderShape3D).radius, (shape as CylinderShape3D).height, 2.0 * (shape as CylinderShape3D).radius)
	else:
		return AABB()
	return (entry["transform"] as Transform3D) * AABB(-size * 0.5, size)


static func _s_nearest(route: BotRoute, p: Vector3) -> float:
	var best: float = INF
	var at: float = 0.0
	for i: int in route.samples.size():
		var d: float = route.samples[i].distance_squared_to(p)
		if d < best:
			best = d
			at = route.along[i]
	return at


# How far along `route` its z first reaches `z` (the route runs toward +Z).
static func _s_at_z(route: BotRoute, z: float) -> float:
	for i: int in route.samples.size():
		if route.samples[i].z >= z:
			return route.along[i]
	return route.length_m
