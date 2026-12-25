class_name GateFit
extends RefCounted
## Whether a hull goes through a jumpgate: its cross-section about the line it is flown along, against the gate's mouth less a
## margin all round. A capital is flown with the middle of its cross-section on the gate's axis, not its origin, and rolled to the
## gate's up. Its data can rule gates out whatever its size (`CapitalData.uses_gates`). Pure but for `of_capital`, which reads a
## built ship.

## The least room between the hull and the rim, m: the run-in's own error off the axis, with some to spare. The arms, their fins
## and lamps all stand outside the rim.
const MARGIN_M: float = 50.0
## A turning section sweeps a circle: drawn round it with this many corners.
const SWEEP_CORNERS: int = 32
const TOO_LARGE: String = "this ship is too large for the gate"
const NO_GATES: String = "this ship cannot use a jumpgate"

## The outline's corners (x right, y up), about its middle.
var outline := PackedVector2Array()
## The middle of the cross-section in the ship's frame.
var middle: Vector3 = Vector3.ZERO
var uses_gates: bool = true


## The fit of a hull whose cross-section is spanned by `points` (ship frame, x right and y up).
static func of_points(points: PackedVector2Array, p_uses_gates: bool = true) -> GateFit:
	var fit := GateFit.new()
	fit.uses_gates = p_uses_gates
	if points.is_empty():
		return fit
	var box := Rect2(points[0], Vector2.ZERO)
	for p: Vector2 in points:
		box = box.expand(p)
	var center: Vector2 = box.get_center()
	fit.middle = Vector3(center.x, center.y, 0.0)
	var hull: PackedVector2Array = Geometry2D.convex_hull(points) if points.size() > 3 else points
	for p: Vector2 in hull:
		fit.outline.append(p - center)
	return fit


## The fit of a built capital: what it collides with, its turning sections swept round, and whatever is drawn beyond that (masts).
static func of_capital(ship: CapitalShip) -> GateFit:
	var points := PackedVector2Array()
	for child: Node in ship.get_children():
		if child is CollisionShape3D:
			for p: Vector3 in corners(child as CollisionShape3D):
				points.append(Vector2(p.x, p.y))
	var solid := Rect2(points[0], Vector2.ZERO) if not points.is_empty() else Rect2()
	for p: Vector2 in points:
		solid = solid.expand(p)
	var drawn: Mesh = ship.drawn_mesh()
	if drawn != null:
		var box: AABB = drawn.get_aabb()
		var seen := Rect2(box.position.x, box.position.y, box.size.x, box.size.y)
		if not solid.grow(1.0).encloses(seen):
			points.append_array([seen.position, seen.end, Vector2(seen.position.x, seen.end.y), Vector2(seen.end.x, seen.position.y)])
	for rotor: CapitalRotor in ship.rotors:
		var reach: float = 0.0
		for child: Node in rotor.get_children():
			if child is CollisionShape3D:
				for p: Vector3 in corners(child as CollisionShape3D):
					var places: PackedVector3Array = rotor.places_of(p)
					for at: Vector3 in places:
						points.append(Vector2(at.x, at.y))
					if not places.is_empty():
						continue
					reach = maxf(reach, (p - rotor.axis * p.dot(rotor.axis)).length() if absf(rotor.axis.z) > 0.99 else p.length())
		for i: int in SWEEP_CORNERS if reach > 0.0 else 0:
			points.append(Vector2(rotor.pivot.x, rotor.pivot.y) + Vector2.from_angle(TAU * i / SWEEP_CORNERS) * reach / cos(PI / SWEEP_CORNERS))
	return of_points(points, CapitalData.uses_gates(ship.type_id))


## The room left between the hull and the rim of `mouth`, m, measured as the rim drawn in all round; negative: it does not pass.
func room_m(mouth: VortexFit) -> float:
	var axes: Vector2 = mouth.semi_axes()
	var low: float = -1e5
	var high: float = minf(axes.x, axes.y) - 1.0
	for _i: int in 48:
		var between: float = 0.5 * (low + high)
		if _inside(axes - Vector2(between, between)):
			low = between
		else:
			high = between
	return low


## Why the hull may not go through `mouth`, "" when it may.
func refusal(mouth: VortexFit) -> String:
	if not uses_gates:
		return NO_GATES
	return "" if _inside(mouth.semi_axes() - Vector2(MARGIN_M, MARGIN_M)) else TOO_LARGE


func _inside(axes: Vector2) -> bool:
	for p: Vector2 in outline:
		if (p / axes).length_squared() > 1.0:
			return false
	return true


## The corners of a collision shape in its body's frame: a hull's own points, any other shape's box.
static func corners(node: CollisionShape3D) -> PackedVector3Array:
	var out := PackedVector3Array()
	if node.shape is ConvexPolygonShape3D:
		out = (node.shape as ConvexPolygonShape3D).points
	elif node.shape != null:
		var box: AABB = node.shape.get_debug_mesh().get_aabb()
		for i: int in 8:
			out.append(box.get_endpoint(i))
	return node.transform * out
