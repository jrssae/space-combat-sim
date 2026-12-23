class_name CarrierPlaces
extends RefCounted
## Where a carrier's wings fly beside it: each wing's leader's place in the carrier's frame, its fighters round it as in any
## formation (`Formation.offset`). The wings stand level with the hull, to starboard and port in turn, clear of its skin, of each
## other and of every bay's way out and in, and behind the guns locked ahead at its bow. Pure.

## The nearest fighter's gap to the hull's widest point, m: outside its hold places' and avoidance's reach.
const HULL_GAP_M: float = 150.0
## The room between two wings' places, m.
const WING_GAP_M: float = 120.0
## What a bay needs clear ahead of its mouth, m: how far out, to each side, down and up (its launches climb, its returning
## craft wait beside its lanes).
const LANE_OUT_M: float = 600.0
const LANE_SIDE_M: float = 200.0
const LANE_DOWN_M: float = 60.0
const LANE_UP_M: float = 250.0
## The places tried along the hull, in shares of its half length (aft positive), nearest its middle first.
const ALONG: PackedFloat32Array = [0.1, -0.2, 0.35, -0.45, 0.6, -0.7, 0.85, 1.1, 1.4]
## And the levels tried: beside the hull, then under it by this share of its half height more than its own.
const BELOW: PackedFloat32Array = [0.0, 1.0, 2.0]


## The leaders' places of wings of `sizes` fighters, by wing, for a hull of `half` extents with bays `cradles`, the fighters
## `spacing_m` apart.
static func leaders(half: Vector3, cradles: CarrierCradles, sizes: PackedInt32Array, spacing_m: float) -> PackedVector3Array:
	var lanes: Array[AABB] = _lanes(cradles)
	var out := PackedVector3Array()
	var taken: Array[AABB] = []
	for k: int in sizes.size():
		var room: AABB = _room(sizes[k], spacing_m)
		var side: float = 1.0 if k % 2 == 0 else -1.0
		var x: float = side * (half.x + HULL_GAP_M - room.position.x)  # a formation is as wide on both sides
		var at := Vector3(x, 0.0, half.z * ALONG[ALONG.size() - 1])
		for try_no: int in BELOW.size() * ALONG.size():
			var below: float = BELOW[try_no / ALONG.size()]
			var tried := Vector3(x, -below * (half.y + HULL_GAP_M), half.z * ALONG[try_no % ALONG.size()])
			var box := AABB(room.position + tried, room.size)
			if lanes.any(func(lane: AABB) -> bool: return lane.intersects(box)) \
					or taken.any(func(other: AABB) -> bool: return other.grow(WING_GAP_M).intersects(box)):
				continue
			at = tried
			break
		out.append(at)
		taken.append(AABB(room.position + at, room.size))
	return out


# The box round a wing of `size` fighters, from its leader's place; as wide to both sides, so an uneven wing is centered.
static func _room(size: int, spacing_m: float) -> AABB:
	var shape := Formation.new(Formation.Shape.FINGER_FOUR, spacing_m)
	var wide: float = 0.0
	var deep: float = 0.0
	for slot: int in range(1, maxi(size, 1)):
		var at: Vector3 = shape.offset(slot, size - 1)
		wide = maxf(wide, absf(at.x))
		deep = maxf(deep, at.z)
	var edge: float = 0.5 * spacing_m
	return AABB(Vector3(-wide - edge, -edge, -edge), Vector3(2.0 * (wide + edge), 2.0 * edge, deep + 2.0 * edge))


# What each bay needs clear, in the carrier's frame.
static func _lanes(cradles: CarrierCradles) -> Array[AABB]:
	var out: Array[AABB] = []
	for i: int in cradles.count():
		var way: Vector3 = cradles.out_axis(i)
		var up: Vector3 = cradles.bases[i].y
		var aside: Vector3 = way.cross(up).normalized()
		var box := AABB(cradles.positions[i], Vector3.ZERO)
		for along: float in [0.0, cradles.approach_m[i] + LANE_OUT_M]:
			for across: float in [-LANE_SIDE_M, LANE_SIDE_M]:
				for level: float in [-LANE_DOWN_M, LANE_UP_M]:
					box = box.expand(cradles.positions[i] + way * along + aside * across + up * level)
		out.append(box)
	return out
