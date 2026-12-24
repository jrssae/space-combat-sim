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
## Boxes hung end to end leave no room there, so each is held by its outboard side instead: all of them can be taken hold of at the
## same time and leave together (`CargoFormation`).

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
## To a side it turns in from along the hull, so its way in is longer by the turn, m.
const SIDE_IN_M: float = 18.0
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
## A part of the Saturn's hull reaching over a block's end by up to this much is a socket (a Saturn 8 tanker's junction, round its
## tanks' ends): the block backs out of it, and this much farther, before it is lifted, m.
const SOCKET_M: float = 3.0
const SOCKET_CLEAR_M: float = 1.0
## A block sliding off its mounts eases this far outboard on the way, off the plates it hangs against, m.
const SLIDE_EASE_M: float = 1.0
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
## Behind cargo bay doors (the reference station's) the blocks lie side by side on lanes, blocks hung in line nose to tail on one
## where there are more than four: the lanes' offsets from the middle of the bay's clear box, (x, y) m. Wide apart enough for the
## widest block (a Saturn 3's, 45 m by 17 m) and clear of the free pods' lanes on the bay's line.
const SLOTS: Array[Vector2] = [Vector2(-38.0, 22.0), Vector2(38.0, 22.0), Vector2(-38.0, -22.0), Vector2(38.0, -22.0)]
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
## Whether the bay has doors, so its blocks take side-by-side lanes (`SLOTS`) rather than the bay's line.
var slotted: bool = false
## The stern's z (station frame), and beyond it (+Z) where every block's way has joined the bay's line.
var stern_z: float = 0.0
var line_z: float = 0.0

var _checks: CargoFerryConflicts = null
var _formation: CargoFormation = null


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
	points.append(Vector3(lane.x * 0.4, lane.y, wall_z + SINK_M))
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
	plan.slotted = bay.get("cargo_bay_doors") is Vector3
	var xf: Transform3D = plan.freighter_transform()
	var pods: Array[Dictionary] = []
	for entry: Dictionary in chunks:
		if FreighterCargo.is_cargo(String(entry["name"])):
			# A spindle's blocks come off aft (the plan's way off the hull); one that slides any other way cannot be planned.
			if float(entry.get("slide_m", 0.0)) > 0.0 and (entry.get("slide", Vector3.ZERO) as Vector3).dot(Vector3.BACK) < 0.999:
				plan.error = "%s slides off its spindle along %s, not aft" % [entry["name"], entry["slide"]]
				return plan
			pods.append({"name": entry["name"], "local": entry["box"], "box": _moved(xf, entry["box"]),
					"slide_m": entry.get("slide_m", 0.0),
					"socket_m": _socket(xf, entry["box"], chunks)})
	for pod: Dictionary in pods:
		pod["side_held"] = _end_to_end(pod, pods)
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
	plan._checks = CargoFerryConflicts.new(plan.trips, stern_z, plan.line_z)
	plan._formation = CargoFormation.new(plan.trips, plan.line_z)
	var obstacles_of: Array = []
	var slots: Array[int] = plan._slots_for(pods, order)
	for n: int in order.size():
		var obstacles: Array[AABB] = fixed.duplicate()
		for later: int in range(n + 1, order.size()):
			obstacles.append(pods[order[later]]["box"])
		obstacles_of.append(obstacles)
		var trip: CargoTrip = plan._trip(pods[order[n]], obstacles, stern_z, [], n, slots[n])
		if trip == null:
			return plan
		plan.trips.append(trip)
	plan.valid = true
	# One wave (Q134): the pods of a block in another's way whose ways give them nowhere to wait go round that one's work instead.
	for n: int in order.size():
		var wide: Array[AABB] = []
		for a: int in n:
			if plan.conflicts(a, n) and not plan.staged(a, n) and not plan.together(a, n):
				wide.append_array(plan._checks.sweep(plan.trips[a]))
		if wide.is_empty():
			continue
		var wider: CargoTrip = plan._trip(pods[order[n]], obstacles_of[n], stern_z, wide, n, slots[n])
		if wider != null:
			plan.trips[n] = wider
			plan._checks.reset()
			plan._formation.reset()
	plan.error = ""
	return plan


## Whether trips `a` and `b` (indices into `trips`, `a` coming off first) must be worked one after the other (`CargoFerryConflicts`).
func conflicts(a: int, b: int) -> bool:
	return _checks.conflicts(a, b)


## Whether trips `a` and `b` may leave as one formation (`CargoFormation`).
func together(a: int, b: int) -> bool:
	return _formation.together(a, b)


## Whether the blocks of trips `a` and `b` may fly level with each other all the way.
func abreast(a: int, b: int) -> bool:
	return _formation.abreast(a, b)


## What trip `behind` keeps from trip `ahead` in one formation, m.
func file_gap(ahead: int, behind: int) -> float:
	return _formation.file_gap(ahead, behind)


## Where cargo pod `k` of trip `b` waits on its way out while trip `a` is worked, metres along that way; -1 when nowhere is.
func stage_s(a: int, b: int, k: int) -> float:
	return _checks.stage_s(a, b, k)


## Whether every cargo pod of trip `b` has somewhere to wait while trip `a` is worked.
func staged(a: int, b: int) -> bool:
	return _checks.staged(a, b)


## The station z beyond which trip `a`'s block and its pods keep clear of trip `b`'s block and pods.
func clear_z(a: int, b: int) -> float:
	return _checks.clear_z(a, b)


# Each block's lane behind the doors (in `order`), or -1 each for a bay without doors: the free lane on the block's own side of the
# Saturn, first come first served. With more than four, blocks hung in line share one, as many as each lane must take; one with
# nobody to share with takes the lanes again in turn.
func _slots_for(pods: Array[Dictionary], order: Array[int]) -> Array[int]:
	var out: Array[int] = []
	var taken: Array[int] = []
	var a_lane: int = ceili(float(order.size()) / float(SLOTS.size()))
	for n: int in order.size():
		if not slotted:
			out.append(-1)
			continue
		var shared: int = -1
		for before: int in n:
			if _in_line(pods[order[before]]["box"], pods[order[n]]["box"]) and out.count(out[before]) < a_lane:
				shared = out[before]
		if shared >= 0:
			out.append(shared)
			continue
		if taken.size() == SLOTS.size():
			out.append(out[n - SLOTS.size()])
			continue
		var across: Vector3 = (pods[order[n]]["box"] as AABB).get_center() - hold
		var side := Vector2(across.x, across.y).normalized()
		var best: int = -1
		for k: int in SLOTS.size():
			if not taken.has(k) and (best < 0 or SLOTS[k].normalized().dot(side) > SLOTS[best].normalized().dot(side) + 1e-6):
				best = k
		taken.append(best)
		out.append(best)
	return out


# Whether two blocks hang in line along the hull: one lies behind the other, seen along the bay's line.
static func _in_line(a: AABB, b: AABB) -> bool:
	var level: bool = a.position.z < b.end.z and b.position.z < a.end.z
	return not level and absf(a.get_center().x - b.get_center().x) < 0.5 * minf(a.size.x, b.size.x) \
			and absf(a.get_center().y - b.get_center().y) < 0.5 * minf(a.size.y, b.size.y)


# Whether `pod`, short enough for one cargo pod, hangs in line with another block so near that no cargo pods fit between their ends.
static func _end_to_end(pod: Dictionary, pods: Array[Dictionary]) -> bool:
	var box: AABB = pod["box"]
	if (pod["local"] as AABB).size.z > LONG_POD_M or float(pod["slide_m"]) > 0.0:
		return false
	for other: Dictionary in pods:
		if other != pod and _in_line(box, other["box"]) and _gap(box, other["box"]) < 2.0 * CREW_REACH_M:
			return true
	return false


# One pod's trip, keeping clear of `obstacles` (the Saturn's boxes and the pods still on it, station frame), its pods' ways in
# from the side kept wide of `wide` (another block's way off the hull); `rank` is its place in the plan's order. Null and `error`
# when no lift off the hull clears them.
func _trip(pod: Dictionary, obstacles: Array[AABB], stern_z: float, wide: Array[AABB] = [], rank: int = 0, slot: int = -1) -> CargoTrip:
	var trip := CargoTrip.new()
	trip.slot = slot
	var box: AABB = pod["box"]
	var local: AABB = pod["local"]
	trip.pod_name = pod["name"]
	trip.size = local.size
	trip.hull_basis = freighter_basis
	trip.roll = trip.pod_name.begins_with("tank")
	trip.wall_z = wall_z
	trip.sink_m = SINK_M
	trip.mouth_z = throat_z
	trip.side_held = bool(pod["side_held"])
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
	# Its pods fly out on its own side of the bay's line, so two sides' pods leave side by side.
	trip.out_side = 1 if across.x > 1.0 else -1
	if trip.side_held:
		trip.offsets = [Vector3(float(trip.out_side) * (half.x + HOLD_REACH_M), 0.0, 0.0)] as Array[Vector3]
	# A pod on a spindle (the Bokmai's, Q131) slides off it on its own, aft between the engines and out past the stern, and is taken
	# there: the blocks behind it on the spindle are gone first, so first in, last out.
	var spindle: bool = float(pod.get("slide_m", 0.0)) > 0.0
	trip.on_spindle = spindle
	var at_hull: Array[bool] = []
	for off: Vector3 in trip.offsets:
		at_hull.append(not spindle and _clearance(c0 + off, obstacles) >= GRAB_CLEAR_M)
	if not spindle and not at_hull[0] and (not two or not at_hull[1]):
		error = "%s: neither end can be held on the hull" % trip.pod_name
		return null
	# Mounts reaching into the pod's front (a Saturn 3's pylons) are left behind by sliding it aft first, a socket round an end by
	# backing out of it; mounts along its side (the arms, the braces) by lifting it off.
	var slide: float = 0.0
	var aside: Array[AABB] = []
	for other: AABB in obstacles:
		if other.intersects(box) and other.get_center().z < box.position.z:
			slide = maxf(slide, other.end.z - box.position.z + SWEEP_CLEAR_M)
		else:
			aside.append(other)
	if slide == 0.0:
		slide = float(pod.get("socket_m", 0.0))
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
	var slid: Vector3 = c0 + axis * slide + (Vector3.ZERO if spindle or slide == 0.0 else outboard * SLIDE_EASE_M)
	var p1: Vector3 = c0 + axis * slide + outboard * lift
	var gate_z: float = stern_z + half.z + STERN_MARGIN_M
	var lane := Vector2(bay_mid.x, bay_mid.y) + (SLOTS[slot] if slot >= 0 else Vector2.ZERO)
	trip.lane_from_z = gate_z + CARRY_BLEND_M
	# Off the hull in straight moves (it stops at each corner), then a smooth way to the bay.
	var off := PackedVector3Array([c0])
	if slide != 0.0:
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
	if slide != 0.0:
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
		var route: BotRoute = _approach(trip.out_side, trip.bot_position(k, trip.grab_s[k]), trip.offsets[k].normalized(), outboard, obstacles,
				trip.pose_at(trip.grab_s[k]) * AABB(-local.size * 0.5, local.size), stern_z, wide, wait_off)
		if route == null:
			error = "%s: cargo pod %d finds no clear way to its hold" % [trip.pod_name, k]
			return null
		trip.out_routes.append(route)
		if wait_off != Vector3.ZERO:
			var pre: Vector3 = trip.bot_position(k, trip.grab_s[k]) + trip.offsets[k].normalized() * APPROACH_IN_M
			trip.wait_s.append(_s_nearest(route, pre + wait_off))
	return trip


# A pod's route from the bay's back wall to its hold `grab` (on the lane on side `way` of the bay's line, -1 or 1): down the lane,
# round behind the stern, in from the side to `APPROACH_IN_M` off the hold along `out` (from the block toward the hold) and straight
# in, nose first. It steps outboard until the way clears `obstacles` and the block `own` (only the last leg comes closer to `own`
# than a hold's clearance), and its way in from the side keeps `STAGE_CLEAR_M` off `wide`. With `aside`, it comes in by its waiting
# spot that far beside the hold's approach.
func _approach(way: int, grab: Vector3, out: Vector3, outboard: Vector3, obstacles: Array[AABB], own: AABB, stern_z: float,
		wide: Array[AABB] = [], aside: Vector3 = Vector3.ZERO) -> BotRoute:
	var pre: Vector3 = grab + out * (APPROACH_IN_M if absf(out.z) > 0.5 else SIDE_IN_M)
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
		var lane := _points(Vector2(float(way) * LANE_X_M, lane_y + LANE_Y_M), gate)
		var near := PackedVector3Array([gate])
		if w > 0.0 or aside != Vector3.ZERO:
			near.append(side)
		near.append(pre)
		near.append(grab)
		return BotRoute.joined([BotRoute.from_points(lane), BotRoute.from_corners(near, CORNER_M)] as Array[BotRoute])
	return null


# How far the block in `local` slides along the bay's line to leave the sockets round its ends (`SOCKET_M`), by the drawn boxes of the
# hull's `chunks` that lie round its middle line: aft (+) out of one at its front, forward (-) out of one at its back, 0 without any.
static func _socket(xf: Transform3D, local: AABB, chunks: Array[Dictionary]) -> float:
	var box: AABB = _moved(xf, local)
	var middle: Vector3 = box.get_center()
	for entry: Dictionary in chunks:
		var part: AABB = _moved(xf, entry["box"])
		var round_it: bool = part.has_point(Vector3(middle.x, middle.y, clampf(middle.z, part.position.z, part.end.z - 0.01)))
		if FreighterCargo.is_cargo(String(entry["name"])) or not part.intersects(box) or not round_it:
			continue
		var front: float = part.end.z - box.position.z
		var back: float = box.end.z - part.position.z
		if part.position.z < box.position.z and front <= SOCKET_M:
			return front + SOCKET_CLEAR_M
		if part.end.z > box.end.z and back <= SOCKET_M:
			return -(back + SOCKET_CLEAR_M)
	return 0.0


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
