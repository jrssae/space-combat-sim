class_name RepairSpots
extends RefCounted
## Where small craft can work on a capital ship's hull and how they get from one place to another without touching it, in the ship's own
## frame (so a turn of the ship takes them along). Each place is found by looking straight in from outside the ship's box: the line back
## out is clear by that, however the hull is built. Between two places a craft backs off as far as it must to fly straight over, at most out
## of the box and round it. What turns on the hull is kept clear of through its whole turn. Pure but for reading the ship once.

## Half the size of a tender and of a bot, with what they keep off the hull, m.
const TENDER_M: float = 7.0
const BOT_M: float = 4.0
## Room for a craft that flies past, m.
const PASS_M: float = 12.0
## A place whose hull lies deeper than this beyond where the craft must stop is no place to work, m.
const TOOL_M: float = 9.0
## How far outside the box the way round leads, and what it keeps clear at the corners, m.
const OUT_M: float = 90.0
const VIA_M: float = 65.0
const CLEAR_M: float = 25.0
const LIFTS: Array[float] = [15.0, 40.0, 100.0, 250.0, 600.0]
const TRIES: int = 28


class Spot extends RefCounted:
	## The hull there, the way out from it, and where the two kinds of craft stop.
	var point: Vector3 = Vector3.ZERO
	var out: Vector3 = Vector3.UP
	var tender: Vector3 = Vector3.ZERO
	var bot: Vector3 = Vector3.ZERO
	## The end of the way out, outside the box.
	var outside: Vector3 = Vector3.ZERO

	func stop(is_tender: bool) -> Vector3:
		return tender if is_tender else bot


## What one solid of a turning part passes through in a whole turn: a disc about the axis.
class Turn extends RefCounted:
	var pivot: Vector3 = Vector3.ZERO
	var axis: Vector3 = Vector3.BACK
	var low: float = 0.0
	var high: float = 0.0
	var radius: float = 0.0

	func bound() -> AABB:
		var across: Vector3 = (Vector3.ONE - axis.abs()) * radius
		return AABB(pivot + axis * low - across, Vector3.ZERO).expand(pivot + axis * high + across).abs()

	func distance_to(p: Vector3) -> float:
		var along: float = (p - pivot).dot(axis)
		var off: float = (p - pivot - axis * along).length()
		return Vector2(maxf(off - radius, 0.0), maxf(maxf(low - along, along - high), 0.0)).length()

	## The share of the way from `a` to `b` where it comes within `room` of the disc; 1 when it never does.
	func entry(a: Vector3, b: Vector3, room: float) -> float:
		var z0: float = (a - pivot).dot(axis)
		var dz: float = (b - a).dot(axis)
		var p: Vector3 = a - pivot - axis * z0
		var d: Vector3 = b - a - axis * dz
		var first: float = 0.0
		var last: float = 1.0
		if absf(dz) < 1e-6:
			if z0 < low - room or z0 > high + room:
				return 1.0
		else:
			var t0: float = (low - room - z0) / dz
			var t1: float = (high + room - z0) / dz
			first = maxf(first, minf(t0, t1))
			last = minf(last, maxf(t0, t1))
		var qa: float = d.length_squared()
		var qb: float = p.dot(d)
		var qc: float = p.length_squared() - (radius + room) * (radius + room)
		if qa < 1e-9:
			return first if qc < 0.0 and first < last else 1.0
		var root: float = qb * qb - qa * qc
		if root <= 0.0:
			return 1.0
		first = maxf(first, (-qb - sqrt(root)) / qa)
		last = minf(last, (-qb + sqrt(root)) / qa)
		return first if first < last else 1.0


## One search for places (`seek`), a few looks at a time.
class Search extends RefCounted:
	var section: AABB = AABB()
	var count: int = 0
	var salt: String = ""
	var found: Array[Spot] = []
	var done: bool = false
	var looks: int = 0


var shapes: Array[HitShape] = []
## What the turning parts pass through.
var turning: Array[Turn] = []
## The whole ship.
var box: AABB = AABB()

var _middles := PackedVector3Array()
var _radii := PackedFloat32Array()


static func of_ship(ship: CapitalShip) -> RepairSpots:
	var turns: Array[Turn] = []
	for rotor: CapitalRotor in ship.rotors:
		turns.append_array(swept(rotor.hull.shapes, rotor.pivot, rotor.axis.normalized()))
	return make(ship.damageable.shapes, turns, ship.outline())


static func make(p_shapes: Array[HitShape], p_turning: Array[Turn], outline: AABB) -> RepairSpots:
	var out := RepairSpots.new()
	out.shapes = p_shapes
	out.turning = p_turning
	out.box = outline
	for shape: HitShape in p_shapes:
		var bound: AABB = bound_of(shape)
		out._middles.append(bound.get_center())
		out._radii.append(bound.size.length() * 0.5)
		out.box = out.box.merge(bound)
	for turn: Turn in p_turning:
		out.box = out.box.merge(turn.bound())
	return out


## The box of `shape`, its body's frame.
static func bound_of(shape: HitShape) -> AABB:
	var half: Vector3 = shape.half_extents if shape.kind == HitShape.Kind.BOX else Vector3(shape.radius, shape.half_segment + shape.radius, shape.radius)
	return shape.transform * AABB(-half, half * 2.0)


## What `parts` (frame of a piece that turns about `axis` through its origin, at `pivot` on the ship) pass through in a whole turn.
static func swept(parts: Array[HitShape], pivot: Vector3, axis: Vector3) -> Array[Turn]:
	var out: Array[Turn] = []
	for shape: HitShape in parts:
		var bound: AABB = bound_of(shape)
		var turn := Turn.new()
		turn.pivot = pivot
		turn.axis = axis
		turn.low = INF
		turn.high = -INF
		for k: int in 8:
			var corner: Vector3 = bound.get_endpoint(k)
			var along: float = corner.dot(axis)
			turn.low = minf(turn.low, along)
			turn.high = maxf(turn.high, along)
			turn.radius = maxf(turn.radius, (corner - axis * along).length())
		if out.all(func(o: Turn) -> bool: return o.low > turn.low + 1.0 or o.high < turn.high - 1.0 or o.radius < turn.radius - 1.0):
			out.append(turn)
	return out


## The share of the way from `a` to `b` a ball of `radius` comes before it touches the ship; 1 when it never does.
func reach(a: Vector3, b: Vector3, radius: float) -> float:
	var first: float = turn_reach(a, b, radius)
	for i: int in shapes.size():
		var r: float = _radii[i] + radius
		if Geometry3D.get_closest_point_to_segment(_middles[i], a, b).distance_squared_to(_middles[i]) > r * r:
			continue
		var t: float = shapes[i].sweep(a, b, radius)
		if t >= 0.0 and t < first:
			first = t
	return first


# `reach` for the turning parts alone.
func turn_reach(a: Vector3, b: Vector3, radius: float) -> float:
	var first: float = 1.0
	for turn: Turn in turning:
		first = minf(first, turn.entry(a, b, radius))
	return first


## A search for up to `count` places inside `section` (a section's box), told apart by `salt`; near it or anywhere on the ship when it has none.
func seek(section: AABB, count: int, salt: String) -> Search:
	var out := Search.new()
	out.section = section
	out.count = count
	out.salt = salt
	return out


## The next `looks` looks of `search`.
func look_on(search: Search, looks: int) -> void:
	for k: int in looks:
		if search.done:
			return
		var stage: int = search.looks / TRIES
		var near: AABB = [search.section, search.section.grow(maxf(search.section.size.length() * 0.5, 60.0)), box][stage]
		var apart: float = clampf(near.size.length() * 0.15, 8.0, 120.0)
		var spot: Spot = _look_in(near, search.salt, search.looks)
		search.looks += 1
		if spot != null and search.found.all(func(other: Spot) -> bool: return other.point.distance_to(spot.point) > apart):
			search.found.append(spot)
		search.done = search.found.size() >= search.count or search.looks % TRIES == 0 and (not search.found.is_empty() or search.looks >= TRIES * 3)


# From one side of the ship straight in; the sides take turns. Never from ahead or astern, where guns fire and drives burn.
func _look_in(section: AABB, salt: String, n: int) -> Spot:
	var way: Vector3 = [Vector3.LEFT, Vector3.DOWN, Vector3.RIGHT, Vector3.UP][(n + salt.hash()) % 4]
	var at: Vector3 = section.get_center()
	for axis: int in 3:
		at[axis] += (BotTripPlanner.unit([salt, n, axis]) - 0.5) * 0.8 * section.size[axis]
	var side: int = way.abs().max_axis_index()
	var from: Vector3 = at
	from[side] = (box.position[side] - OUT_M) if way[side] > 0.0 else (box.end[side] + OUT_M)
	var to: Vector3 = at
	to[side] = section.end[side] if way[side] > 0.0 else section.position[side]
	var length: float = from.distance_to(to)
	var hull: float = reach(from, to, 0.0) * length
	if hull >= length or hull <= 0.0 or hull >= turn_reach(from, to, 0.0) * length or not section.grow(15.0).has_point(from + way * hull):
		return null
	var tender_stop: float = reach(from, to, TENDER_M) * length
	var bot_stop: float = reach(from, to, BOT_M) * length
	if hull - tender_stop > TENDER_M + TOOL_M or hull - bot_stop > BOT_M + TOOL_M:
		return null
	var spot := Spot.new()
	spot.point = from + way * hull
	spot.out = -way
	spot.tender = from + way * (tender_stop - 0.5)
	spot.bot = from + way * (bot_stop - 0.5)
	spot.outside = from
	return spot


## The corners of the way from `a` to `b` for a craft of either kind, both ends included.
func way_between(a: Spot, b: Spot, is_tender: bool) -> PackedVector3Array:
	for lift: float in LIFTS:
		var up: Vector3 = a.stop(is_tender).move_toward(a.outside, lift)
		var over: Vector3 = b.stop(is_tender).move_toward(b.outside, lift)
		if reach(up, over, PASS_M) >= 1.0:
			return PackedVector3Array([a.stop(is_tender), up, over, b.stop(is_tender)])
	return PackedVector3Array([a.stop(is_tender), a.outside]) + _round(a.outside, b.outside) + PackedVector3Array([b.stop(is_tender)])


## From `from`, outside the box, to the place `b`.
func way_in(from: Vector3, b: Spot, is_tender: bool) -> PackedVector3Array:
	return PackedVector3Array([from]) + _round(from, b.outside) + PackedVector3Array([b.stop(is_tender)])


## From the place `a` to `to`, outside the box.
func way_out(a: Spot, to: Vector3, is_tender: bool) -> PackedVector3Array:
	return PackedVector3Array([a.stop(is_tender), a.outside]) + _round(a.outside, to)


# Round the box, without the start.
func _round(from: Vector3, to: Vector3) -> PackedVector3Array:
	return DockKeepOut.build([box], to, CLEAR_M, VIA_M).way(from)
