class_name FleetLanes
extends RefCounted
## How a fleet comes out of one jump point: side by side, each ship and wing on a lane of its own across the mouth, all at the same
## time, then on to its place in the fleet. Pure.
##
## The ship that opens the point has the axis. Every other keeps the side it has in the fleet and moves out along it only as far
## as its hull needs, so the mouth stays as small as the group allows.

## The room between two hulls on their lanes, m.
const GAP_M: float = 100.0
const STEP_M: float = 10.0
const MAX_STEPS: int = 2000
## From the mouth to the fleet's own middle, m: the way on which the ships spread out to their places.
const RUN_OUT_M: float = 1200.0
## The fastest any ship flies from the mouth to its place, m/s.
const SPREAD_MPS: float = 60.0


## The ships at `places` with the opener `lead` first, then the nearer to it across the fleet the sooner: the one with the longer way
## out has the outer lane, so no ship crosses another's.
static func order(places: PackedVector3Array, lead: int) -> PackedInt32Array:
	var rest: Array[int] = []
	for i: int in places.size():
		if i != lead:
			rest.append(i)
	var off: Callable = func(i: int) -> float: return Vector2(places[i].x - places[lead].x, places[i].y - places[lead].y).length()
	rest.sort_custom(func(a: int, b: int) -> bool: return off.call(a) < off.call(b) if off.call(a) != off.call(b) else a < b)
	return PackedInt32Array([lead] + rest)


## How the capitals `ranks` (the opener first) of a fleet's `types` at `places`, and its `wings`, share one point: `{lanes, fit, mouth,
## spread_s}`, the mouth's middle in the fleet's frame. Pure.
static func plan(types: Array[StringName], places: PackedVector3Array, ranks: PackedInt32Array, wings: Array) -> Dictionary:
	var hulls := PackedVector3Array()
	var sides := PackedVector2Array()
	var lead: Vector3 = places[ranks[0]]
	var back_m: float = 0.0
	for i: int in ranks:
		hulls.append(FleetData.size_of(types[i]))
		sides.append(Vector2(places[i].x - lead.x, places[i].y - lead.y))
		back_m = maxf(back_m, places[i].z)
	for wing: Dictionary in wings:
		var box := AABB(wing["offset"], Vector3.ZERO)
		for place: Vector3 in FleetData.wing_places(wing):
			box = box.expand(place)
		var size: Vector3 = FleetData.size_of(wing["type"])
		# A second row flies under the first: in the mouth all are abreast.
		hulls.append(Vector3(box.size.x + size.x, 2.0 * box.size.z + size.y, size.z))
		sides.append(Vector2((wing["offset"] as Vector3).x - lead.x, (wing["offset"] as Vector3).y - lead.y))
	var halves := PackedVector2Array()
	for hull: Vector3 in hulls:
		halves.append(0.5 * Vector2(hull.x, hull.y))
	var lanes: PackedVector2Array = pack(halves, sides)
	var mouth := Vector3(lead.x, lead.y, back_m + RUN_OUT_M)
	var legs := PackedVector3Array()
	for k: int in ranks.size():
		legs.append(places[ranks[k]] - mouth - Vector3(lanes[k].x, lanes[k].y, 0.0))
	return {"lanes": lanes, "fit": fit_for(lanes, hulls), "mouth": mouth, "spread_s": spread_s(legs)}


## Each ship's lane across the mouth (x right, y up, m): `halves` are the half width and half height of what flies on it, `sides`
## the side it has in the fleet. The first has the axis.
static func pack(halves: PackedVector2Array, sides: PackedVector2Array) -> PackedVector2Array:
	var out := PackedVector2Array()
	for i: int in halves.size():
		var way: Vector2 = sides[i].normalized() if sides[i].length() > 1.0 else Vector2.UP * (1.0 if i % 2 == 1 else -1.0)
		var at := Vector2.ZERO
		if i > 0:
			for step: int in MAX_STEPS:
				at = way * STEP_M * float(step)
				if _is_clear(at, halves[i], out, halves):
					break
		out.append(at)
	return out


## The point's size for ships on `lanes`: `hulls` holds each one's span, height and length, the opener's first. Made as a ship's
## own point is, then widened for the others as the pool does.
static func fit_for(lanes: PackedVector2Array, hulls: PackedVector3Array) -> VortexFit:
	var fit: VortexFit = VortexFit.for_ship(maxf(hulls[0].x, hulls[0].y), hulls[0].z)
	for i: int in range(1, lanes.size()):
		fit.widen_for(lanes[i].length(), maxf(hulls[i].x, hulls[i].y))
		fit.depth_m = maxf(fit.depth_m, hulls[i].z)
	return fit


## How long the slowest of the group takes from the mouth to its place, s: `legs` are the ways from there to there.
static func spread_s(legs: PackedVector3Array) -> float:
	var longest: float = 0.0
	for leg: Vector3 in legs:
		longest = maxf(longest, leg.length())
	return maxf(longest / SPREAD_MPS, 1.0)


static func _is_clear(at: Vector2, half: Vector2, placed: PackedVector2Array, halves: PackedVector2Array) -> bool:
	for j: int in placed.size():
		var apart: Vector2 = (at - placed[j]).abs()
		var need: Vector2 = half + halves[j] + Vector2(GAP_M, GAP_M)
		if apart.x < need.x and apart.y < need.y:
			return false
	return true
