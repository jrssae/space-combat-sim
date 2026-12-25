class_name CarrierPlaces
extends RefCounted
## Where a carrier's fighters fly round it, in the carrier's frame. Pure.
##
## - **Four places** round the hull, dealt by the number of wings out: the first wing takes starboard, the second port, a third
##   is split above and below, and with four each has one. A wing alone makes the whole formation: up to `SIDE_MOST` on each side,
##   what is left above and below. Further wings double up on starboard and port in turn.
## - **Room to get away**: a hull at full rate comes half round in seven seconds, and a Starfury flies some 60 m off its place in
##   the first three. So on both sides the fighters stand off the hull's level (`RISE_M`), and above and below ahead of its
##   middle: from there each can be clear of the hull whichever way it swings. Nobody stands farther off than just outside the
##   circle the hull makes, where it cannot reach at all.
## - Every place is clear of each bay's way out and in, of the others, and of the line of the guns locked ahead at the bow.

enum Side { STARBOARD, PORT, ABOVE, BELOW }

## The fighters a wing alone puts on each side before any go above and below.
const SIDE_MOST: int = 4
## The nearest fighter's gap to the hull's widest point on its sides, and to its highest or lowest above and below, m.
const SIDE_GAP_M: float = 350.0
const OVER_GAP_M: float = 450.0
## How far above the hull's level those on its sides fly (below it where a bay's way out is above), m.
const RISE_M: float = 150.0
## How far ahead of the hull's middle those above and below fly, in shares of its half length.
const OVER_AHEAD: float = 0.5
## How far outside the circle the hull makes as it turns a place needs to be to be out of its reach, m.
const OUTSIDE_M: float = 60.0
## The room between two groups' places, m.
const GROUP_GAP_M: float = 120.0
## What a bay needs clear ahead of its mouth, m: how far out, to each side, down and up (its launches climb, its returning
## craft wait beside its lanes).
const LANE_OUT_M: float = 600.0
const LANE_SIDE_M: float = 200.0
const LANE_DOWN_M: float = 60.0
const LANE_UP_M: float = 250.0
## Where along the hull a group stands when its first place is taken, in shares of the half length from there.
const ALONG: PackedFloat32Array = [0.0, -0.25, 0.25, -0.5, 0.5]
## And for a small hull, whose turn reaches no place: aft of its bays, which may launch to all sides.
const PAST: PackedFloat32Array = [0.75, 1.0, 1.25, 1.5]
## How many groups deep a place is tried, each farther out than the last.
const DEEP: int = 4


## How many fighters of wing `index`, `size` strong, take each place (by `Side`) with `wings` wings out.
static func share(wings: int, index: int, size: int) -> PackedInt32Array:
	var out := PackedInt32Array([0, 0, 0, 0])
	if wings == 1:
		var beside: int = mini(size, 2 * SIDE_MOST)
		out[Side.STARBOARD] = ceili(beside * 0.5)
		out[Side.PORT] = floori(beside * 0.5)
		out[Side.ABOVE] = ceili((size - beside) * 0.5)
		out[Side.BELOW] = floori((size - beside) * 0.5)
	elif wings == 3 and index == 2:
		out[Side.ABOVE] = ceili(size * 0.5)
		out[Side.BELOW] = floori(size * 0.5)
	else:
		out[index if index < 4 else index % 2] = size
	return out


static func mean(points: PackedVector3Array) -> Vector3:
	var sum := Vector3.ZERO
	for p: Vector3 in points:
		sum += p
	return sum / maxf(points.size(), 1.0)


## The wing dealt the place opposite wing `index`'s with `wings` wings out, or -1: starboard's is port's, above's is below's. A third wing
## has both of its own.
static func opposite(wings: int, index: int) -> int:
	var other: int = index + 1 if index % 2 == 0 else index - 1
	return other if other < wings else -1


## The places of wings of `sizes` fighters, by wing, round a hull of `half` extents with bays `cradles`, the fighters `spacing_m`
## apart. A wing's places alternate between its groups, so one that shrinks from the back stays even.
static func deal(half: Vector3, cradles: CarrierCradles, sizes: PackedInt32Array, spacing_m: float) -> Array[PackedVector3Array]:
	var lanes: Array[AABB] = _lanes(cradles)
	var taken: Array[AABB] = []
	var out: Array[PackedVector3Array] = []
	for k: int in sizes.size():
		var shares: PackedInt32Array = share(sizes.size(), k, sizes[k])
		var groups: Array[PackedVector3Array] = []
		for side: int in shares.size():
			groups.append(_group(side as Side, shares[side], half, lanes, taken, spacing_m))
		var places := PackedVector3Array()
		for pair: int in 2:  # the sides are filled before those above and below
			for i: int in maxi(shares[2 * pair], shares[2 * pair + 1]):
				for side: int in [2 * pair, 2 * pair + 1]:
					if i < shares[side]:
						places.append(groups[side][i])
		out.append(places)
	return out


# The places of `count` fighters on `side`, a V about the group's middle, clear of the `lanes` and of the groups `taken` so far,
# which it joins.
static func _group(side: Side, count: int, half: Vector3, lanes: Array[AABB], taken: Array[AABB], spacing_m: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	if count <= 0:
		return out
	var shape := Formation.new(Formation.Shape.FINGER_FOUR, spacing_m)
	var wide: float = 0.0
	var deep: float = 0.0
	for slot: int in count:
		var at: Vector3 = shape.offset(slot, count - 1)
		out.append(at)
		wide = maxf(wide, absf(at.x))
		deep = maxf(deep, at.z)
	var edge: float = 0.5 * spacing_m
	var room := AABB(Vector3(-wide - edge, -edge, -0.5 * deep - edge), Vector3(2.0 * (wide + edge), 2.0 * edge, deep + 2.0 * edge))
	var middle: Vector3 = _stand(side, room, half, lanes, taken)
	taken.append(AABB(room.position + middle, room.size))
	for slot: int in count:
		out[slot] += middle - Vector3(0.0, 0.0, 0.5 * deep)
	return out


# Where the middle of a group filling `room` stands on `side`: the first of the places tried that is clear, else the last.
static func _stand(side: Side, room: AABB, half: Vector3, lanes: Array[AABB], taken: Array[AABB]) -> Vector3:
	var beside: bool = side == Side.STARBOARD or side == Side.PORT
	var across: float = half.x if beside else half.y
	var outside: float = Vector2(across, half.z).length() + OUTSIDE_M - across
	var gap: float = SIDE_GAP_M if beside else OVER_GAP_M
	var levels := PackedFloat32Array([0.0])
	if beside:
		levels = PackedFloat32Array([RISE_M, -RISE_M] if outside > gap else [0.0, RISE_M, -RISE_M])
	var alongs: PackedFloat32Array = ALONG if outside > gap else ALONG + PAST
	var first: float = across + minf(gap, outside)
	var step: float = room.size.x + GROUP_GAP_M if beside else room.size.y + GROUP_GAP_M
	var out := Vector3.ZERO
	for row: int in DEEP:
		for along: float in alongs:
			for level: float in levels:
				var off: float = first + step * row
				if beside:
					off += 0.5 * room.size.x
					out = Vector3(off if side == Side.STARBOARD else -off, level, half.z * along)
				else:
					out = Vector3(0.0, off if side == Side.ABOVE else -off, half.z * (along - OVER_AHEAD))
				var box := AABB(room.position + out, room.size)
				if not lanes.any(func(lane: AABB) -> bool: return lane.intersects(box)) \
						and not taken.any(func(other: AABB) -> bool: return other.grow(GROUP_GAP_M).intersects(box)):
					return out
	return out


# What each bay needs clear, in the carrier's frame.
static func _lanes(cradles: CarrierCradles) -> Array[AABB]:
	var out: Array[AABB] = []
	for i: int in cradles.count():
		var up: Vector3 = cradles.bases[i].y
		var aside: Vector3 = cradles.out_axis(i).cross(up).normalized()
		var box := AABB(cradles.positions[i], Vector3.ZERO)
		for along: float in [0.0, cradles.approach_m[i] + LANE_OUT_M]:  # what bends lies between its ends
			for across: float in [-LANE_SIDE_M, LANE_SIDE_M]:
				for level: float in [-LANE_DOWN_M, LANE_UP_M]:
					box = box.expand(cradles.lane_point(i, along) + aside * across + up * level)
		out.append(box)
	return out
