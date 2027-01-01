class_name RepairBerth
extends RefCounted
## Where a capital ship lies alongside Babylon 5 for repairs: beside the docking bay's mouth, the ship's whole turning circle clear of
## the docking lane with the ships that wait at it, the cargo bay's lane, the Cobra bays' ways out and the liners' spots, whatever
## its size. The far side serves when something big lies on the near one. Pure, in the station's frame.

## Room kept to another big ship, m.
const GAP_M: float = 200.0


## The place for a hull that reaches `reach_m` from its middle, on the side `side` (1: where the big ships start, -1: across).
static func place(mouth: Vector3, inward: Vector3, reach_m: float, side: float, rule: Dictionary) -> Vector3:
	var out: float = maxf(float(rule["ahead_m"]), reach_m + float(rule["cobra_gap_m"]) - (float(rule["cobra_z"]) - mouth.z))
	return mouth - inward * out + inward.cross(Vector3.UP).normalized() * side * (float(rule["side_m"]) + reach_m)


## The first of the places on `sides` that is free of `others` (`[middle, reach]` each, the station's frame);
## null with all taken.
static func free_place(mouth: Vector3, inward: Vector3, reach_m: float, others: Array[Array], rule: Dictionary, sides: Array[float] = [1.0, -1.0]) -> Variant:
	for side: float in sides:
		var at: Vector3 = place(mouth, inward, reach_m, side, rule)
		if others.all(func(other: Array) -> bool: return at.distance_to(other[0]) > reach_m + float(other[1]) + GAP_M):
			return at
	return null
