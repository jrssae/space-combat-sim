class_name HullWay
extends RefCounted
## A tender's way to a place on a ship's hull: straight there where nothing stands between, else out of the hull's outline, round it and in
## again square to the skin. Built once from where the tender is; the points lie in the frame of the piece of hull the place is on, so they
## go with it as the ship moves and turns. Never to a section that turns by itself, whose end no tender can keep up with, nor through what
## such a section sweeps. A ship that spins fast is taken along the axis she spins on (`along_spin`).

## How far from the hull the tender's middle passes, m, and how far off the outline it goes round.
const CLEAR_M: float = 9.0
const ROUND_M: float = 25.0
## A tender at its place has at least this much between its middle and the hull, m.
const FITS_M: float = 4.5
## Next to the hull this share of the gap there is kept: a grown hit box reaches 1.73 times as far at its corners, which must not block the
## way to one.
const NEAR_SHARE: float = 0.57
## How many damaged places are looked at, the nearest first.
const PLACES: int = 4
## The least a look along a station's skin goes on by, m, and the most looks along one line.
const STEP_M: float = 2.0
const STEPS: int = 80
const AXES: Array[Vector3] = [Vector3.RIGHT, Vector3.LEFT, Vector3.UP, Vector3.DOWN, Vector3.BACK, Vector3.FORWARD]

## The piece of hull the place is on, and the tender's pose there, in that piece's frame.
var on: Node3D = null
var pose: Transform3D = Transform3D.IDENTITY
## Where the tender's middle flies through, the last at `pose`, and how long that is, m.
var points: PackedVector3Array = PackedVector3Array()
## All points but the last go with the ship's center of mass and do not turn with her (World axes, from there).
var steady: bool = false
var length_m: float = 0.0


## The shortest way for a tender at `from` with its tool at `tool` (its frame), `gap_m` off the skin at the end, to a place on `body`
## where work gets something back; `parts` as for `WeldWork.is_open`. `near` is the place nearest the tool now. Null for no way.
static func find(body: Node3D, near: WeldWork, parts: CraftParts, from: Transform3D, tool: Vector3, gap_m: float) -> HullWay:
	var best: HullWay = null
	if is_still(near, parts) and near.distance_m > 0.01:
		var place: Transform3D = near.piece.global_transform
		best = _to(body, near.piece, near.point, (place.affine_inverse() * (from * tool) - near.point).normalized(), from, tool, gap_m, true)
	if best != null:
		return best  # nothing is nearer
	var tool_at: Vector3 = body.global_transform.affine_inverse() * (from * tool)
	var places: Array[Array] = _places(body)
	places.sort_custom(func(a: Array, b: Array) -> bool: return _gap(a[0], tool_at) < _gap(b[0], tool_at))
	for spot: Array in places.slice(0, PLACES):
		if best != null and _gap(spot[0], tool_at) >= best.length_m:
			break
		for out: Vector3 in spot[1]:
			var at: Variant = _skin(body, spot[0], out, tool_at)
			if at == null:
				continue
			var there: WeldWork = WeldWork.nearest_on(body, body.global_transform * ((at as Vector3) + out * 0.5))
			if there == null or there.piece != body or not is_still(there, parts):
				continue
			var way: HullWay = _to(body, body, at, out, from, tool, gap_m)
			if way != null and (best == null or way.length_m < best.length_m):
				best = way
	return best


## The way to a ship `hull` that spins too fast for a place on her side: round what she sweeps to the nearer end of the axis she spins on,
## and in along it, where her hull turns but goes nowhere. The rest as for `find`.
static func along_spin(hull: RigidBody3D, parts: CraftParts, from: Transform3D, tool: Vector3, gap_m: float) -> HullWay:
	var middle: Vector3 = hull.global_transform * hull.center_of_mass
	var aside: Vector3 = from.origin - middle
	var axis: Vector3 = hull.angular_velocity.normalized()
	if aside.dot(axis) < 0.0:
		axis = -axis
	var box: AABB = _outline(hull)
	var sweep_m: float = 0.0
	for i: int in 8:
		sweep_m = maxf(sweep_m, box.get_endpoint(i).distance_to(hull.center_of_mass))
	var clear_m: float = sweep_m + ROUND_M
	var there: WeldWork = WeldWork.nearest_on(hull, middle + axis * clear_m)
	if there == null or not is_still(there, parts):
		return null
	var way := HullWay.new()
	way.on = there.piece
	way.steady = true
	way.pose = _pose_at(there.piece, there.point, there.piece.global_basis.orthonormalized().transposed() * axis, from, tool, gap_m)
	if _off(hull, there.piece.global_transform.orthonormalized() * way.pose.origin) < FITS_M:
		return null
	if aside.length() < clear_m:
		way.points.append(aside.normalized() * clear_m)
	way.points.append((aside.normalized() + axis).normalized() * clear_m)
	way.points.append(axis * clear_m)
	way.points.append(way.pose.origin)
	return way


## Whether anything on `body` wants work that a tender can be flown to.
static func has_place(body: Node3D, near: WeldWork, parts: CraftParts) -> bool:
	return is_still(near, parts) or not _places(body).is_empty()


## Whether a tender may take hold at `near`: there is work, or the ship is to be towed, and the hull there does not turn by itself.
static func is_still(near: WeldWork, parts: CraftParts) -> bool:
	var rotor := near.piece as CapitalRotor
	return (near.is_open(parts) or StoppedShips.can_be_towed(near.ship)) and not near.is_turning() and (rotor == null or not rotor.turns())


## Whether the hull of `body` comes nearer than `clear_m` to the line from `a` to `b` (World).
static func blocked(body: Node3D, a: Vector3, b: Vector3, clear_m: float) -> bool:
	return _first_hit(body, a, b, clear_m) >= 0.0


## Whether a tender's middle can go straight from `a` to `b` (World). Next to the hull it need only not come nearer still, by `NEAR_SHARE`.
static func is_clear(body: Node3D, a: Vector3, b: Vector3) -> bool:
	return not blocked(body, a, b, minf(CLEAR_M, NEAR_SHARE * minf(_off(body, a), _off(body, b))))


# The way to the skin's `point` in the frame of `piece`, `out` square off it; null when the tender does not fit there or cannot get there.
static func _to(body: Node3D, piece: Node3D, point: Vector3, out: Vector3, from: Transform3D, tool: Vector3, gap_m: float, straight: bool = false) -> HullWay:
	var frame: Transform3D = piece.global_transform.orthonormalized()
	var way := HullWay.new()
	way.on = piece
	way.pose = _pose_at(piece, point, out, from, tool, gap_m)
	var goal: Vector3 = frame * way.pose.origin
	if is_clear(body, from.origin, goal):
		way.points = [way.pose.origin]
	elif straight:
		return null
	elif _off(body, goal) < FITS_M:
		return null
	else:
		way.points = _round(body, from.origin, goal, out)
	if way.points.is_empty():
		return null
	var at: Vector3 = frame.affine_inverse() * from.origin
	for p: Vector3 in way.points:
		way.length_m += at.distance_to(p)
		at = p
	return way


# The tender's pose in the frame of `piece`, its tool `gap_m` off the skin's `point` along `out`, its nose at it and turned as little as can be.
static func _pose_at(piece: Node3D, point: Vector3, out: Vector3, from: Transform3D, tool: Vector3, gap_m: float) -> Transform3D:
	var up: Vector3 = piece.global_basis.orthonormalized().transposed() * from.basis.y
	up -= out * up.dot(out)
	if up.length_squared() < 1e-3:
		up = out.cross(Vector3.RIGHT if absf(out.x) < 0.9 else Vector3.UP)
	var basis := Basis.looking_at(-out, up)
	return Transform3D(basis, point + out * gap_m - basis * tool)


# Out of the outline, round it and in along `out`, in the body's frame; empty when the hull is in the way in or out.
static func _round(body: Node3D, from: Vector3, goal: Vector3, out: Vector3) -> PackedVector3Array:
	var frame: Transform3D = body.global_transform.orthonormalized()
	var inverse: Transform3D = frame.affine_inverse()
	var box: AABB = _outline(body)
	var wide: AABB = box.grow(ROUND_M)
	var last: Vector3 = inverse * goal
	var gate: Vector3 = _leave(wide, last, out)
	if not is_clear(body, goal, frame * gate):
		return PackedVector3Array()
	var start: Vector3 = inverse * from
	var first: Vector3 = start
	if wide.has_point(start):
		var least: float = INF
		for axis: Vector3 in AXES:
			var exit: Vector3 = _leave(wide, start, axis)
			var gap: float = exit.distance_to(start)
			if gap < least and is_clear(body, from, frame * exit):
				least = gap
				first = exit
		if least == INF:
			return PackedVector3Array()
	var points: PackedVector3Array = [first]
	points.append_array(DockKeepOut.build([box], gate, CLEAR_M, ROUND_M).way(first))
	points.append(last)
	return points


# Where a line from `p` along the axis `out` is just outside `box`.
static func _leave(box: AABB, p: Vector3, out: Vector3) -> Vector3:
	var to: Vector3 = p
	var k: int = out.abs().max_axis_index()
	to[k] = maxf(box.end[k] + 0.1, p[k]) if out[k] > 0.0 else minf(box.position[k] - 0.1, p[k])
	return to


# The places on the hull that want work, or all of a ship that is to be towed: `[box, the ways off the skin there]`, in the body's frame. Never one that turns.
static func _places(body: Node3D) -> Array[Array]:
	var out: Array[Array] = []
	var cap := body as CapitalShip
	if cap != null:
		for s: CapitalSection in cap.damage.sections.values():
			if s.piece == CapitalSections.HULL and (EngineMending.mendable(cap, s.name) or StoppedShips.can_be_towed(cap)):
				out.append([s.box, AXES])
	var station := body as Station
	if station != null:
		var areas: PackedInt32Array = StationMend.hurt_areas(station)
		if areas.is_empty():  # every part is whole, yet the hull may miss some: any part that stands still will do
			for area: int in station.sections.count():
				if StationMend.is_open(station, area):
					areas.append(area)
		for area: int in areas:
			if not StationMend.is_mount(station, area):
				out.append([station.sections.sections[area]["aabb"] as AABB, AXES])
				continue
			var faces: Dictionary = station.bots.crew.areas.target(area) if station.bots != null else {}
			out.append([AABB(StationMend.middle_of(station, area), Vector3.ZERO), [_axis(faces["out"])] if faces.has("out") else AXES])
	return out


# The skin of `body` straight below the middle of the part of `box` nearest `tool`, looking against `out`; null for none.
static func _skin(body: Node3D, box: AABB, out: Vector3, tool: Vector3) -> Variant:
	var inner: AABB = box.grow(-0.2 * box.get_shortest_axis_size())
	var q: Vector3 = tool.clamp(inner.position, inner.end)
	var k: int = out.max_axis_index() if out[out.max_axis_index()] > 0.5 else out.min_axis_index()
	q[k] = box.get_center()[k]
	var top: Vector3 = _leave(_outline(body).grow(1.0), q, out)
	var share: float = _first_hit(body, body.global_transform * top, body.global_transform * q, 0.05)
	return top.lerp(q, share) if share > 0.0 else null


# The axis nearest `way`.
static func _axis(way: Vector3) -> Vector3:
	var k: int = way.abs().max_axis_index()
	var out := Vector3.ZERO
	out[k] = signf(way[k])
	return out


static func _gap(box: AABB, p: Vector3) -> float:
	return p.distance_to(p.clamp(box.position, box.end))


static func _outline(body: Node3D) -> AABB:
	if body is Station:
		return AABB(-(body as Station).half_extent, 2.0 * (body as Station).half_extent)
	if body is not CapitalShip:
		return Damageable.of(body).ram_bounds
	var out: AABB = (body as CapitalShip).outline()
	for swept: Array in _swept(body as CapitalShip):
		out = out.merge(swept[0])
	return out


# What each turning section of `cap` can sweep, in the ship's frame: `[the box round it, the axis it turns on (0 to 2)]`, a cylinder.
static func _swept(cap: CapitalShip) -> Array[Array]:
	var out: Array[Array] = []
	for rotor: CapitalRotor in cap.rotors:
		if not rotor.turns():
			continue
		var k: int = rotor.axis.abs().max_axis_index()
		var reach_m: float = rotor.sweep_m if rotor.sweep_m > 0.0 else rotor.hull.ram_bounds.get_longest_axis_size()
		var from: Vector3 = Vector3.ONE * -reach_m
		var to: Vector3 = Vector3.ONE * reach_m
		from[k] = rotor.hull.ram_bounds.position[k]
		to[k] = rotor.hull.ram_bounds.end[k]
		out.append([AABB(rotor.pivot + from, to - from), k])
	return out


# The share of the line from `a` to `b` at which it comes within `clear_m` of the cylinder in `box` along the axis `k`, 0 from inside, -1 for never.
static func _into_round(a: Vector3, b: Vector3, box: AABB, k: int, clear_m: float) -> float:
	var half: Vector3 = 0.5 * box.size
	var at: Vector3 = a - box.get_center()
	var way: Vector3 = b - a
	var enters: float = 0.0
	var leaves: float = 1.0
	var long_m: float = half[k] + clear_m
	if absf(way[k]) > 1e-6:
		var one: float = (-long_m - at[k]) / way[k]
		var other: float = (long_m - at[k]) / way[k]
		enters = maxf(enters, minf(one, other))
		leaves = minf(leaves, maxf(one, other))
	elif absf(at[k]) > long_m:
		return -1.0
	var wide_m: float = half[(k + 1) % 3] + clear_m
	at[k] = 0.0
	way[k] = 0.0
	var qa: float = way.length_squared()
	var qb: float = at.dot(way)
	var qc: float = at.length_squared() - wide_m * wide_m
	if qa > 1e-9:
		var root: float = qb * qb - qa * qc
		if root < 0.0:
			return -1.0
		enters = maxf(enters, (-qb - sqrt(root)) / qa)
		leaves = minf(leaves, (-qb + sqrt(root)) / qa)
	elif qc > 0.0:
		return -1.0
	return enters if enters <= leaves else -1.0


# How far the hull is from `p` (World), m.
static func _off(body: Node3D, p: Vector3) -> float:
	var found: WeldWork = WeldWork.nearest_on(body, p)
	return found.distance_m if found != null else INF


# The share of the line from `a` to `b` (World) at which it first comes within `clear_m` of the hull, -1 for never.
static func _first_hit(body: Node3D, a: Vector3, b: Vector3, clear_m: float) -> float:
	var station := body as Station
	if station != null:
		return _along_skin(station, a, b, clear_m)
	var first: float = INF
	for hull: Damageable in WeldWork.hulls_of(body):
		var rotor := hull.body() as CapitalRotor
		if rotor != null and rotor.turns():
			continue  # all it sweeps is looked at below
		var inverse: Transform3D = hull.body().global_transform.affine_inverse()
		for shape: HitShape in hull.shapes:
			var at: float = shape.sweep(inverse * a, inverse * b, clear_m)
			if at >= 0.0:
				first = minf(first, at)
	if body is CapitalShip:
		var ship: Transform3D = body.global_transform.affine_inverse()
		for swept: Array in _swept(body as CapitalShip):
			var at: float = _into_round(ship * a, ship * b, swept[0], swept[1], clear_m)
			if at >= 0.0:
				first = minf(first, at)
	return first if first < INF else -1.0


# The same for a station, whose skin only the core knows: from each place on by as much as nothing is near.
static func _along_skin(station: Station, a: Vector3, b: Vector3, clear_m: float) -> float:
	var length: float = a.distance_to(b)
	var places: Array[Transform3D] = station.radar_places()
	var gone: float = 0.0
	for _step: int in STEPS:
		var found: PackedFloat64Array = station.surfaces.radar_hull.nearest_skin(places, a.lerp(b, gone / maxf(length, 1e-6)))
		if found.is_empty():
			return -1.0
		if found[0] < clear_m:
			return gone / maxf(length, 1e-6)
		if gone >= length:
			return -1.0
		gone = minf(gone + maxf(found[0] - clear_m, minf(STEP_M, clear_m)), length)
	return gone / maxf(length, 1e-6)
