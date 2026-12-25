class_name JumpFields
extends RefCounted
## No jump point opens in an asteroid field: neither its mouth and funnel nor the way before the mouth may lie in one. A field is a box
## round its rocks (`StaticRows.register_field`), a point the room round a line through its mouth (`Way`).
##
## - **Leaving**, a ship opens its point only where that is clear (`is_open_way`). In a field, or close to one with its bow to it, it
##   turns to where there is room, or flies out of the field first (`way_to_open`).
## - **Arriving**, a point is moved the shortest way to where it is clear (`room`), a fleet's all together.
##
## Asked per event, never per tick. No randomness.

## Room kept between a point, or its ship's way, and a field, m.
const ROOM_M: float = 200.0
## An arriving ship's way out of its mouth: so many of its lengths.
const OUT_LENGTHS: float = 2.0


## A line and the room round it: a point's funnel, its mouth and the way before it.
class Way:
	extends RefCounted
	var from: Vector3
	var to: Vector3
	var radius_m: float

	func _init(p_from: Vector3, p_to: Vector3, p_radius_m: float) -> void:
		from = p_from
		to = p_to
		radius_m = p_radius_m


## The way of a point as big as `fit` whose mouth is `mouth` (World, -Z the way out), with `out_m` kept clear before it.
static func of_point(mouth: Transform3D, fit: VortexFit, out_m: float) -> Way:
	var out: Vector3 = -mouth.basis.z.normalized()
	return Way.new(mouth.origin + out * out_m, mouth.origin - out * fit.depth_m, fit.mouth_radius_m + ROOM_M)


## The ways of the point `ship` would open for itself with its bow along `bow`: its own to the mouth, and the funnel.
static func of_ship(ship: CapitalBody, bow: Vector3) -> Array[Way]:
	var fit: VortexFit = VortexFit.for_ship(ship.widest_m(), ship.length_m())
	var mouth: Vector3 = ship.global_position + bow * JumpRun.mouth_m(ship)
	return [Way.new(ship.global_position, mouth, ship.cross_radius_m() + ROOM_M), Way.new(mouth, mouth + bow * fit.depth_m, fit.mouth_radius_m + ROOM_M)]


## The way of a point a ship `body` comes out of at `at` (World), flying along `ahead`: whole and as far out again as it is long.
static func of_arrival(body: Node3D, at: Vector3, ahead: Vector3) -> Way:
	var length_m: float = JumpCapability.length_of(body)
	var mouth: Vector3 = at - ahead * 0.5 * JumpCapability.widest_of(body)
	var up: Vector3 = Vector3.UP if absf(ahead.dot(Vector3.UP)) < 0.99 else Vector3.BACK
	return of_point(Transform3D(Basis.looking_at(ahead, up), mouth), VortexFit.for_ship(JumpCapability.widest_of(body), length_m), OUT_LENGTHS * length_m)


## Whether no field lies in `ways`, moved `by`.
static func are_clear(ways: Array[Way], by: Vector3 = Vector3.ZERO) -> bool:
	return not StaticRows.field_boxes().any(func(field: Dictionary) -> bool: return _is_in(ways, by, field))


static func is_open_way(ship: CapitalBody, bow: Vector3) -> bool:
	return StaticRows.field_rocks().is_empty() or are_clear(of_ship(ship, bow))


## The shortest move that takes `ways` together clear of every field: straight along one of the fields' axes until none is left in the way.
## ZERO where they are clear.
static func room(ways: Array[Way]) -> Vector3:
	var fields: Array[Dictionary] = StaticRows.field_boxes()
	if ways.is_empty() or are_clear(ways):
		return Vector3.ZERO
	var best := Vector3.INF
	for field: Dictionary in fields:
		var axes: Basis = (field["place"] as Transform3D).basis
		for way: Vector3 in [axes.y, -axes.y, axes.x, -axes.x, axes.z, -axes.z]:
			var by: Vector3 = _past_all(ways, way, fields)
			best = by if by.length() < best.length() - 0.01 else best
	return best


## The same for the point `body` comes out of at `at` (World) along `ahead`.
static func room_for(body: Node3D, at: Vector3, ahead: Vector3) -> Vector3:
	return room([of_arrival(body, at, ahead)] as Array[Way])


## Whether `at` (World) lies in a field, or within `ROOM_M` of one.
static func holds(at: Vector3) -> bool:
	return not are_clear([Way.new(at, at, ROOM_M)] as Array[Way])


## Why the player's `own` may open no point at `mouth`: an asteroid field round the ship, or in the way of the point or of the ship coming
## out of it again; "" when none is.
static func refusal(own: CapitalBody, mouth: Transform3D) -> String:
	if StaticRows.field_rocks().is_empty():
		return ""
	if holds(own.global_position):
		return "not inside an asteroid field, fly clear of it first"
	var out_m: float = maxf(JumpRun.mouth_m(own), OUT_LENGTHS * own.length_m())
	if are_clear([of_point(mouth, VortexFit.for_ship(own.widest_m(), own.length_m()), out_m)] as Array[Way]):
		return ""
	return "no room, an asteroid field is too close: turn away from it"


## The bow `ship` turns to for its own point, World: the nearest to where it points with a clear way, else straight away from the field, until
## the point has room.
static func way_to_open(ship: CapitalBody) -> Vector3:
	var axes: Basis = ship.global_basis.orthonormalized()
	if is_open_way(ship, -axes.z):
		return -axes.z
	for deg: float in CapitalRetreat.LOOK_DEG:
		for side: Vector3 in [axes.y, -axes.y, axes.x, -axes.x]:
			var way: Vector3 = (-axes.z).rotated(side, deg_to_rad(deg))
			if is_open_way(ship, way):
				return way
	var wide_m: float = VortexFit.for_ship(ship.widest_m(), ship.length_m()).mouth_radius_m + ROOM_M
	var out: Vector3 = room([Way.new(ship.global_position, ship.global_position, wide_m)] as Array[Way])
	return out.normalized() if out != Vector3.ZERO else -axes.z


# How far `ways` move along `way` until no field is in theirs. It ends: a field left behind along a straight line stays there.
static func _past_all(ways: Array[Way], way: Vector3, fields: Array[Dictionary]) -> Vector3:
	var by := Vector3.ZERO
	var passed: bool = true
	while passed:
		passed = false
		for field: Dictionary in fields:
			if _is_in(ways, by, field):
				by += way * _past_m(ways, by, way, field)
				passed = true
	return by


static func _is_in(ways: Array[Way], by: Vector3, field: Dictionary) -> bool:
	var into: Transform3D = (field["place"] as Transform3D).affine_inverse()
	var half: Vector3 = field["half"]
	for way: Way in ways:
		var grown: AABB = AABB(-half, 2.0 * half).grow(way.radius_m)
		var a: Vector3 = into * (way.from + by)
		if grown.has_point(a) or grown.intersects_segment(a, into * (way.to + by)) != null:
			return true
	return false


# How far along `way` the whole of `ways`, moved `by`, is out of `field`: past the first of its faces that it clears, m.
static func _past_m(ways: Array[Way], by: Vector3, way: Vector3, field: Dictionary) -> float:
	var into: Transform3D = (field["place"] as Transform3D).affine_inverse()
	var half: Vector3 = field["half"]
	var low := Vector3.INF
	var high := -Vector3.INF
	for each: Way in ways:
		var a: Vector3 = into * (each.from + by)
		var b: Vector3 = into * (each.to + by)
		low = low.min(a.min(b) - Vector3.ONE * each.radius_m)
		high = high.max(a.max(b) + Vector3.ONE * each.radius_m)
	var along: Vector3 = into.basis * way
	var out: float = INF
	for axis: int in 3:
		if absf(along[axis]) > 1e-3:
			out = minf(out, (half[axis] - low[axis] if along[axis] > 0.0 else -half[axis] - high[axis]) / along[axis])
	return maxf(out, 0.0) + 1.0
