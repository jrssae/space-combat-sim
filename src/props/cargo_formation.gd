class_name CargoFormation
extends RefCounted
## Which blocks of a freighter plan's trips leave together, as one formation, and how they fly it. Blocks may go together when every
## cargo pod can fly to its hold, and wait there, with all of them still on the hull, and they lift off side by side without closing
## on each other (`together`). Going together they are taken hold of at the same time and carried as they hung: blocks hung in
## line follow each other nose to tail (`file_gap`), blocks hung side by side keep level (`abreast`). The rule asks nothing about
## the hull, so a Saturn 3's three boxes, a Saturn 8's eight and a tanker's tanks all go by it. Answers are cached; the plan calls
## `reset` after it swaps a trip, whose array is the plan's own.

## What blocks in line keep between them, past the pods holding the ends that face each other, m.
const FILE_GAP_M: float = 5.0
## How much nearer than they hung two blocks may come as they lift, m.
const HUNG_SLACK_M: float = 0.5

var trips: Array[CargoTrip] = []
## Beyond this station z every block's way has joined the bay's line, or its lane there.
var line_z: float = 0.0

var _together: Dictionary = {}
var _abreast: Dictionary = {}


func _init(plan_trips: Array[CargoTrip], line: float) -> void:
	trips = plan_trips
	line_z = line


## Forgets every cached answer (a trip was replaced).
func reset() -> void:
	_together.clear()
	_abreast.clear()


## Whether trips `a` and `b` (indices into `trips`) may leave as one formation.
func together(a: int, b: int) -> bool:
	if a == b:
		return true
	var key: int = mini(a, b) * 1000 + maxi(a, b)
	if not _together.has(key):
		_together[key] = _may_go_together(trips[mini(a, b)], trips[maxi(a, b)])
	return bool(_together[key])


## Whether trips `a` and `b` keep to ways of their own from the hull into the bay, so their blocks may fly level.
func abreast(a: int, b: int) -> bool:
	var key: int = mini(a, b) * 1000 + maxi(a, b)
	if not _abreast.has(key):
		_abreast[key] = a != b and _apart_all_the_way(trips[a], trips[b])
	return bool(_abreast[key])


## What the block of trip `behind` keeps from the back of the one of trip `ahead` (toward the bay) in one formation, m.
func file_gap(ahead: int, behind: int) -> float:
	return FILE_GAP_M + _reach(trips[ahead], -1.0) + _reach(trips[behind], 1.0)


# How far the pods of `trip` reach past its block's end toward the bay (`way` 1) or away from it (-1).
static func _reach(trip: CargoTrip, way: float) -> float:
	for off: Vector3 in trip.offsets:
		if off.z * way > 0.5 * trip.size.z:
			return CargoFerryPlan.CREW_REACH_M
	return 0.0


func _may_go_together(a: CargoTrip, b: CargoTrip) -> bool:
	# Off a spindle one goes after the other, all taken at one spot.
	if a.on_spindle or b.on_spindle:
		return false
	return _pods_reach(a, b) and _pods_reach(b, a) and _lift_apart(a, b)


# Whether `b`'s pods can fly to their holds while `a`'s block hangs on the hull and its pods wait at theirs.
func _pods_reach(a: CargoTrip, b: CargoTrip) -> bool:
	var box: Array[AABB] = [_box(a, 0.0)]
	var holds: PackedVector3Array = CargoFerryConflicts.holds(a)
	for route: BotRoute in b.out_routes:
		var at: float = 0.0
		while at <= route.length_m + CargoFerryPlan.ROUTE_STEP_M:
			var p: Vector3 = route.point_at(minf(at, route.length_m))
			at += CargoFerryPlan.ROUTE_STEP_M
			if p.z > line_z:
				continue
			if CargoFerryPlan._clearance(p, box) < CargoFerryPlan.GRAB_CLEAR_M or CargoFerryConflicts.nearest(p, holds) < CargoFerryPlan.CRAFT_CLEAR_M:
				return false
	return true


# Whether the two, wherever each is on its lift off the hull, keep as far apart as they hung (or well clear), and off each other's
# pods waiting to take hold.
static func _lift_apart(a: CargoTrip, b: CargoTrip) -> bool:
	var hung: float = CargoFerryPlan._gap(_box(a, 0.0), _box(b, 0.0))
	var least: float = minf(hung, CargoFerryPlan.SWEEP_CLEAR_M) - HUNG_SLACK_M
	var of_a: PackedFloat64Array = _lift_steps(a)
	var of_b: PackedFloat64Array = _lift_steps(b)
	for sa: float in of_a:
		for sb: float in of_b:
			if CargoFerryPlan._gap(_box(a, sa), _box(b, sb)) < least:
				return false
	return _keeps_off_holds(a, of_a, b) and _keeps_off_holds(b, of_b, a)


static func _keeps_off_holds(moving: CargoTrip, steps: PackedFloat64Array, other: CargoTrip) -> bool:
	var holds: PackedVector3Array = CargoFerryConflicts.holds(other)
	for s: float in steps:
		var box: Array[AABB] = [_box(moving, s)]
		for h: Vector3 in holds:
			if CargoFerryPlan._clearance(h, box) < CargoFerryPlan.GRAB_CLEAR_M:
				return false
	return true


static func _lift_steps(trip: CargoTrip) -> PackedFloat64Array:
	var out := PackedFloat64Array()
	var s: float = 0.0
	while s < trip.unberth_s:
		out.append(s)
		s += CargoFerryPlan.SWEEP_STEP_M
	out.append(trip.unberth_s)
	return out


# Whether the ways of the two, past their lifts, stay clear of each other across the bay's line wherever along it each is.
static func _apart_all_the_way(a: CargoTrip, b: CargoTrip) -> bool:
	var reach: float = (a.size.z + b.size.z) * 0.5
	var from_z: float = maxf(a.centre_at(a.unberth_s).z, b.centre_at(b.unberth_s).z)
	var to_z: float = maxf(maxf(a.lane_from_z, b.lane_from_z), from_z)
	var z: float = from_z
	while z <= to_z + reach:
		var box: Rect2 = _across(a, z)
		for near: float in [z - reach, z, z + reach]:
			if _rect_gap(box, _across(b, near)) < CargoFerryPlan.SWEEP_CLEAR_M:
				return false
		z += CargoFerryPlan.ROUTE_STEP_M * 5.0
	return true


# The block of `trip` seen along the bay's line with its centre at station z `z`.
static func _across(trip: CargoTrip, z: float) -> Rect2:
	var s: float = maxf(CargoFerryPlan._s_at_z(trip.carry, z), trip.unberth_s)
	var box: AABB = _box(trip, s)
	return Rect2(box.position.x, box.position.y, box.size.x, box.size.y)


static func _rect_gap(a: Rect2, b: Rect2) -> float:
	return (b.position - a.end).max(a.position - b.end).max(Vector2.ZERO).length()


static func _box(trip: CargoTrip, s: float) -> AABB:
	return trip.pose_at(s) * AABB(-trip.size * 0.5, trip.size)
