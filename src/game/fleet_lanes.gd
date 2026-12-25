class_name FleetLanes
extends RefCounted
## How a fleet shares out its jump points, and the lanes of those that go through one: side by side, each ship and wing on a lane of its
## own across the mouth, where that has room, else one row behind another. Pure.
##
## The ship that opens a point has the axis, and the point is its own: it is no wider for the others. They keep the side they have in the
## fleet and move out along it only as far as their hulls need. The largest ship that can opens the first point; a further one opens only
## when the points so far have no room or time for everybody, and each ship then goes with the nearest that has.

## The room between two hulls on their lanes, m, and the least of it, where the mouth is too narrow for that.
const GAP_M: float = 100.0
const LEAST_GAP_M: float = 50.0
## Every hull lies wholly within this share of the mouth's radius.
const RIM_SHARE: float = 0.95
const GAP_STEP_M: float = 5.0
const STEP_M: float = 10.0
const MAX_STEPS: int = 2000
## With no room on its own side a ship tries round the axis, degrees.
const TURNS_DEG: Array[float] = [0.0, 30.0, -30.0, 60.0, -60.0, 90.0, -90.0, 120.0, -120.0, 150.0, -150.0, 180.0]
## From the mouth to the fleet's own middle, m: the way on which the ships spread out to their places.
const RUN_OUT_M: float = 1200.0
## Between the funnels of two points of one fleet, m.
const APART_M: float = 300.0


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


## How the capitals of these `types` at `places` and their `wings` come in: a share for each point, one if that has room and time for all,
## and those left over with every point open: `{shares, left, left_wings}`. No shares when no hull opens a point.
static func shares(types: Array[StringName], places: PackedVector3Array, wings: Array) -> Dictionary:
	var leads: PackedInt32Array = FleetData.openers(types)
	var out: Dictionary = {"shares": [] as Array[FleetShare], "left": PackedInt32Array(range(types.size())), "left_wings": PackedInt32Array(range(wings.size()))}
	for n: int in range(1, leads.size() + 1):
		out = _share_out(types, places, wings, leads.slice(0, n))
		if (out["left"] as PackedInt32Array).is_empty() and (out["left_wings"] as PackedInt32Array).is_empty():
			break
	_set_mouths(out["shares"], places)
	return out


static func _share_out(types: Array[StringName], places: PackedVector3Array, wings: Array, leads: PackedInt32Array) -> Dictionary:
	var made: Array[FleetShare] = []
	for lead: int in leads:
		made.append(FleetShare.opened_by(lead, types[lead], places[lead]))
	var left := PackedInt32Array()
	for i: int in order(places, leads[0]):
		var took: Callable = func(share: FleetShare) -> bool:
			return share.add_capital(i, FleetData.size_of(types[i]), _side(places[i], places[share.lead]))
		if not leads.has(i) and not _nearest(made, places, places[i]).any(took):
			left.append(i)
	var left_wings := PackedInt32Array()
	for w: int in wings.size():
		var at: Vector3 = wings[w]["offset"]
		var took: Callable = func(share: FleetShare) -> bool: return share.add_wing(w, _wing_size(wings[w]), _side(at, places[share.lead]))
		if not _nearest(made, places, at).any(took):
			left_wings.append(w)
	return {"shares": made, "left": left, "left_wings": left_wings}


static func _side(at: Vector3, lead: Vector3) -> Vector2:
	return Vector2(at.x - lead.x, at.y - lead.y)


static func _nearest(made: Array[FleetShare], places: PackedVector3Array, at: Vector3) -> Array[FleetShare]:
	var out: Array[FleetShare] = made.duplicate()
	out.sort_custom(func(a: FleetShare, b: FleetShare) -> bool: return _side(at, places[a.lead]).length() < _side(at, places[b.lead]).length())
	return out


# What a wing takes of the mouth: a second row flies under the first there, so that all are abreast.
static func _wing_size(wing: Dictionary) -> Vector3:
	var box := AABB(wing["offset"], Vector3.ZERO)
	for place: Vector3 in FleetData.wing_places(wing):
		box = box.expand(place)
	var size: Vector3 = FleetData.size_of(wing["type"])
	return Vector3(box.size.x + size.x, 2.0 * box.size.z + size.y, size.z)


# Every mouth lies behind the whole fleet and in line with its opener's place, the later ones further out where two would touch.
static func _set_mouths(made: Array[FleetShare], places: PackedVector3Array) -> void:
	var back_m: float = 0.0
	for share: FleetShare in made:
		for i: int in share.capitals:
			back_m = maxf(back_m, places[i].z + share.out_m(i))
	for k: int in made.size():
		var at: Vector2 = _side(places[made[k].lead], Vector3.ZERO)
		var out: Vector2 = _side(places[made[k].lead], places[made[0].lead])
		out = out.normalized() if out.length() > 1.0 else Vector2.RIGHT
		var steps: int = 0
		while steps < MAX_STEPS and made.slice(0, k).any(func(other: FleetShare) -> bool:
				return at.distance_to(Vector2(other.mouth.x, other.mouth.y)) < other.fit.mouth_radius_m + made[k].fit.mouth_radius_m + APART_M):
			at += out * STEP_M
			steps += 1
		made[k].mouth = Vector3(at.x, at.y, back_m + RUN_OUT_M)


## Each ship's lane across a mouth of `radius_m` (x right, y up, m): `halves` are the half width and half height of what flies on it,
## `sides` the side it has in the fleet. The first has the axis; one with no room gets `Vector2.INF`.
static func pack(halves: PackedVector2Array, sides: PackedVector2Array, radius_m: float = INF) -> PackedVector2Array:
	var out := PackedVector2Array()
	var placed := PackedVector2Array()
	var theirs := PackedVector2Array()
	for i: int in halves.size():
		out.append(lane_for(sides[i], halves[i], placed, theirs, radius_m))
		if out[i] != Vector2.INF:
			placed.append(out[i])
			theirs.append(halves[i])
	return out


## The lane for one more hull of half size `half` beside those `placed`, on its own `side` if that has room: as near the axis as it goes,
## or, for one that `stays_out`, as near where it is. `least_m`: the least gap it does with.
static func lane_for(side: Vector2, half: Vector2, placed: PackedVector2Array, halves: PackedVector2Array, radius_m: float,
		stays_out: bool = false, least_m: float = LEAST_GAP_M) -> Vector2:
	var way: Vector2 = side.normalized() if side.length() > 1.0 else Vector2.UP * (1.0 if placed.size() % 2 == 1 else -1.0)
	var most: int = mini(ceili(radius_m / STEP_M), MAX_STEPS) if radius_m < INF else MAX_STEPS
	for k_gap: int in range(roundi((GAP_M - least_m) / GAP_STEP_M), -1, -1):  # as much room as there is
		var gap_m: float = least_m + GAP_STEP_M * float(k_gap)
		for deg: float in TURNS_DEG:
			var along: Vector2 = way.rotated(deg_to_rad(deg))
			var from: int = clampi(floori(side.length() / STEP_M), 0, most) if stays_out else 0
			for k: int in most + 1:
				var at: Vector2 = along * STEP_M * float(k if not stays_out else (from - k if k <= from else k))
				if (at.abs() + half).length() <= RIM_SHARE * radius_m and _is_clear(at, half, placed, halves, gap_m):
					return at
	return Vector2.INF


static func _is_clear(at: Vector2, half: Vector2, placed: PackedVector2Array, halves: PackedVector2Array, gap_m: float) -> bool:
	for j: int in placed.size():
		var apart: Vector2 = (at - placed[j]).abs()
		var need: Vector2 = half + halves[j] + Vector2(gap_m, gap_m)
		if apart.x < need.x and apart.y < need.y:
			return false
	return true
