class_name CargoFerryConflicts
extends RefCounted
## Which of a freighter plan's trips get in each other's way: whether two blocks must be worked one after the other, where a cargo
## pod waits while an earlier block is worked, and how far along the bay's line the later trip may go on. Answers are cached; the
## plan calls `reset` after it swaps a trip. The trips array is the plan's own (shared, so a replaced trip is seen).

var trips: Array[CargoTrip] = []
## The stern's z (station frame), and beyond it (+Z) where every block's way has joined the bay's line.
var stern_z: float = 0.0
var line_z: float = 0.0

var _conflicts: Dictionary = {}
var _stages: Dictionary = {}
var _clear_zs: Dictionary = {}


func _init(plan_trips: Array[CargoTrip], stern: float, line: float) -> void:
	trips = plan_trips
	stern_z = stern
	line_z = line


## Forgets every cached answer (a trip was replaced).
func reset() -> void:
	_conflicts.clear()
	_stages.clear()
	_clear_zs.clear()


## Whether trips `a` and `b` (indices into `trips`, `a` coming off first) must be worked one after the other each trip
## is planned with the blocks before it gone, so a convoy may not work `b` while `a` is still on the hull if `b`'s pods would fly
## or wait too near `a`'s block, nor carry `a` past where `b`'s pods wait, nor send either's pods past where the other's wait.
func conflicts(a: int, b: int) -> bool:
	var key: int = a * 1000 + b
	if not _conflicts.has(key):
		_conflicts[key] = _conflict(trips[a], trips[b])
	return bool(_conflicts[key])


## One wave: where cargo pod `k` of trip `b` waits on its way out while trip `a` (`conflicts(a, b)`, off first) is worked,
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
				at += CargoFerryPlan.ROUTE_STEP_M
			top = maxf(top, route.point_at(route.length_m).z)
		_clear_zs[key] = top + CargoFerryPlan.STAGE_CLEAR_M
	return float(_clear_zs[key])


# The last place on pod `k`'s way to `later`'s block before it would pass `first`'s block or pods waiting on the hull, past the
# lane and far from wherever `first` and its pods go.
func _stage(first: CargoTrip, later: CargoTrip, k: int) -> float:
	var route: BotRoute = later.out_routes[k]
	var box: Array[AABB] = [first.pose_at(0.0) * AABB(-first.size * 0.5, first.size)]
	var taken_at: PackedVector3Array = holds(first)
	var swept: Array[AABB] = sweep(first)
	var crew := PackedVector3Array()
	var s: float = 0.0
	while s <= first.carry.length_m and first.pose_at(s).origin.z - first.size.z * 0.5 <= line_z:
		for c: int in first.bot_count():
			if first.grab_s[c] <= s:
				crew.append(first.bot_position(c, s))
		s += CargoFerryPlan.SWEEP_STEP_M
	# Off a spindle: its own spot beside the way in, if the first block's work keeps clear of it.
	if k < later.wait_s.size():
		var spot: Vector3 = route.point_at(later.wait_s[k])
		var clear: bool = CargoFerryPlan._clearance(spot, swept) >= CargoFerryPlan.STAGE_CLEAR_M and nearest(spot, crew) >= CargoFerryPlan.STAGE_CLEAR_M
		return later.wait_s[k] if clear and nearest(spot, taken_at) >= CargoFerryPlan.CRAFT_CLEAR_M else -1.0
	var short_z: float = stern_z + CargoFerryPlan.STERN_MARGIN_M - CargoFerryJob.LANE_SHORT_M
	var best: float = -1.0
	var at: float = 0.0
	while true:
		var here: float = minf(at, route.length_m)
		var p: Vector3 = route.point_at(here)
		if CargoFerryPlan._clearance(p, box) < CargoFerryPlan.GRAB_CLEAR_M or nearest(p, taken_at) < CargoFerryPlan.CRAFT_CLEAR_M:
			break
		if p.z < short_z and CargoFerryPlan._clearance(p, swept) >= CargoFerryPlan.STAGE_CLEAR_M and nearest(p, crew) >= CargoFerryPlan.STAGE_CLEAR_M:
			best = here
		if here >= route.length_m:
			break
		at += CargoFerryPlan.ROUTE_STEP_M
	return best


# A trip's block along its way until it is on the bay's line.
func sweep(trip: CargoTrip) -> Array[AABB]:
	var out: Array[AABB] = []
	var s: float = 0.0
	while s <= trip.carry.length_m:
		var moved: AABB = trip.pose_at(s) * AABB(-trip.size * 0.5, trip.size)
		if moved.position.z > line_z:
			break
		out.append(moved)
		s += CargoFerryPlan.SWEEP_STEP_M
	return out


## The least distance from `p` to any of `points`.
static func nearest(p: Vector3, points: PackedVector3Array) -> float:
	var least: float = INF
	for q: Vector3 in points:
		least = minf(least, p.distance_to(q))
	return least


func _conflict(first: CargoTrip, later: CargoTrip) -> bool:
	var box: Array[AABB] = [first.pose_at(0.0) * AABB(-first.size * 0.5, first.size)]
	var holds_first: PackedVector3Array = holds(first)
	var holds_later: PackedVector3Array = holds(later)
	# The later block's pods flying out to it, or waiting there, too near the first block still on the hull.
	for route: BotRoute in later.out_routes:
		for p: Vector3 in _near_points(route):
			if CargoFerryPlan._clearance(p, box) < CargoFerryPlan.GRAB_CLEAR_M:
				return true
	# Either's pods flying past where the other's wait.
	for pair: Array in [[later.out_routes, holds_first], [first.out_routes, holds_later]]:
		for route: BotRoute in pair[0]:
			for p: Vector3 in _near_points(route, CargoFerryPlan.APPROACH_IN_M + 2.0):
				for h: Vector3 in pair[1]:
					if p.distance_to(h) < CargoFerryPlan.CRAFT_CLEAR_M:
						return true
	# The later block carried past the first one still on the hull (closer than it sits beside it there).
	var at: float = 0.0
	var beside: float = CargoFerryPlan._gap(later.pose_at(0.0) * AABB(-later.size * 0.5, later.size), box[0])
	while at <= later.carry.length_m:
		var moved: AABB = later.pose_at(at) * AABB(-later.size * 0.5, later.size)
		if moved.position.z > line_z:
			break
		var gap: float = CargoFerryPlan._gap(moved, box[0])
		if gap < CargoFerryPlan.SWEEP_CLEAR_M and gap < beside - 0.5:
			return true
		at += CargoFerryPlan.SWEEP_STEP_M
	# The first block, and its pods holding it, carried past where the later block's pods wait.
	var s: float = 0.0
	while s <= first.carry.length_m:
		var pose: Transform3D = first.pose_at(s)
		if pose.origin.z - first.size.z * 0.5 > line_z:
			break
		var swept: Array[AABB] = [pose * AABB(-first.size * 0.5, first.size)]
		for h: Vector3 in holds_later:
			if CargoFerryPlan._clearance(h, swept) < CargoFerryPlan.CRAFT_CLEAR_M:
				return true
			for k: int in first.bot_count():
				if first.grab_s[k] <= s and first.bot_position(k, s).distance_to(h) < CargoFerryPlan.CRAFT_CLEAR_M:
					return true
		s += CargoFerryPlan.SWEEP_STEP_M
	return false


## Where a trip's cargo pods take hold of its block (and, loading, let go of it).
static func holds(trip: CargoTrip) -> PackedVector3Array:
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
		at += CargoFerryPlan.ROUTE_STEP_M
	return out
