class_name VortexHull
extends RefCounted
## A big hull's outline along its length, and the largest size at which all of it stands inside a jump vortex's funnel. A ship is
## scaled by the funnel's width where its middle is (`VortexTransit`), but a long hull reaches far down the funnel, where that is
## narrower, and past its base. Pure but for `of_capital`, which reads a built ship once a type.

## The outline is read at this many places from bow to stern.
const PLACES: int = 25
## A turning section sweeps a circle: drawn round it with this many corners.
const SWEEP_CORNERS: int = 8
## The hull keeps this share of the mouth's radius from the wall: what is drawn beyond its solid parts, and the wall's soft edge.
const CLEAR: float = 0.03
const HALVINGS: int = 9

## Places along the hull, m behind its middle (+Z, astern), and how far it reaches from its axis there, m, measured in the mouth's
## height: across an elliptical mouth a meter counts for less.
var along := PackedFloat32Array()
var reach := PackedFloat32Array()

static var _known: Dictionary = {}  # type and mouth's aspect -> its outline


## The outline of `points` (the ship's frame), each group a solid part, for a mouth `aspect` times as wide as it is high.
static func of_parts(parts: Array[PackedVector3Array], aspect: float) -> VortexHull:
	var made := VortexHull.new()
	var from: float = INF
	var to: float = -INF
	for part: PackedVector3Array in parts:
		for p: Vector3 in part:
			from = minf(from, p.z)
			to = maxf(to, p.z)
	if from > to:
		return made
	for i: int in PLACES:
		made.along.append(lerpf(from, to, float(i) / (PLACES - 1)))
	made.reach.resize(PLACES)
	for part: PackedVector3Array in parts:
		made._add(part, aspect)
	return made


## The outline of a built capital: what it collides with, its turning sections swept round.
static func of_capital(ship: CapitalShip, fit: VortexFit) -> VortexHull:
	var key: String = "%s %.3f" % [ship.type_id, fit.aspect()]
	if _known.has(key):
		return _known[key]
	var parts: Array[PackedVector3Array] = []
	for child: Node in ship.get_children():
		if child is CollisionShape3D:
			parts.append(GateFit.corners(child as CollisionShape3D))
	for rotor: CapitalRotor in ship.rotors:
		for child: Node in rotor.get_children():
			if child is CollisionShape3D:
				var swept := PackedVector3Array()
				for p: Vector3 in GateFit.corners(child as CollisionShape3D):
					var places: PackedVector3Array = rotor.places_of(p)
					swept.append_array(places)
					if not places.is_empty():
						continue
					for i: int in SWEEP_CORNERS:
						swept.append(rotor.pivot + p.rotated(rotor.axis.normalized(), TAU * i / SWEEP_CORNERS) / cos(PI / SWEEP_CORNERS))
				parts.append(swept)
	_known[key] = of_parts(parts, fit.aspect())
	return _known[key]


## How far it reaches from its middle along its length, m: more than half of it for a hull whose middle is not halfway.
func reach_m() -> float:
	var most: float = 0.0
	for at: float in along:
		most = maxf(most, absf(at))
	return most


## The largest scale up to `most` at which all of it stands inside `shape`, its middle at `at` in the vortex's frame, its stern
## pointing down the funnel (`astern` 1) or out of it (-1); 0 when its middle is outside already.
func largest(shape: VortexShape, at: Vector3, aspect: float, astern: float, most: float) -> float:
	return _largest(shape, at.z, Vector2(at.x / aspect, at.y).length(), 0.0, astern, most)


## The same for one that closes on the axis as it shrinks, its middle `lane_m` off it at its whole size: ships side by side stay so.
func largest_closing(shape: VortexShape, depth_m: float, lane_m: float, astern: float, most: float) -> float:
	return _largest(shape, depth_m, 0.0, lane_m, astern, most)


func _largest(shape: VortexShape, depth_m: float, off_m: float, lane_m: float, astern: float, most: float) -> float:
	if is_inside(shape, depth_m, off_m + lane_m * most, astern, most):
		return most
	var low: float = 0.0
	var high: float = most
	for _i: int in HALVINGS:
		var between: float = 0.5 * (low + high)
		if is_inside(shape, depth_m, off_m + lane_m * between, astern, between):
			low = between
		else:
			high = between
	return low


## Whether all of it stands inside `shape` at `factor` of its size, its middle `depth_m` down the funnel and `off_m` off the axis.
func is_inside(shape: VortexShape, depth_m: float, off_m: float, astern: float, factor: float) -> bool:
	for i: int in along.size():
		var deep_m: float = depth_m + astern * along[i] * factor
		if deep_m > 0.0 and deep_m > shape.wall_m((off_m + reach[i] * factor) / shape.radius_m + CLEAR):
			return false
	return true


## How deep its middle gets at `factor` of its size, `off_m` off the axis, before it would stand outside `shape`, m.
func deepest_m(shape: VortexShape, factor: float, astern: float, off_m: float = 0.0) -> float:
	var low: float = 0.0
	var high: float = shape.depth_m
	for _i: int in HALVINGS:
		var between: float = 0.5 * (low + high)
		if is_inside(shape, between, off_m, astern, factor):
			low = between
		else:
			high = between
	return low


# One solid part: at each place the straight line between its corners farthest out.
func _add(part: PackedVector3Array, aspect: float) -> void:
	var points := PackedVector2Array()
	for p: Vector3 in part:
		points.append(Vector2(p.z, Vector2(p.x / aspect, p.y).length()))
		points.append(Vector2(p.z, 0.0))
	var hull: PackedVector2Array = Geometry2D.convex_hull(points)
	var step: float = (along[-1] - along[0]) / (PLACES - 1)
	for k: int in hull.size() - 1:
		var a: Vector2 = hull[k] if hull[k].x <= hull[k + 1].x else hull[k + 1]
		var b: Vector2 = hull[k + 1] if hull[k].x <= hull[k + 1].x else hull[k]
		for i: int in PLACES:
			# A place stands for the stretch halfway to its neighbors.
			var from: float = maxf(along[i] - 0.5 * step, a.x)
			var to: float = minf(along[i] + 0.5 * step, b.x)
			if from <= to:
				var width: float = maxf(b.x - a.x, 1e-3)
				reach[i] = maxf(reach[i], maxf(lerpf(a.y, b.y, (from - a.x) / width), lerpf(a.y, b.y, (to - a.x) / width)))
