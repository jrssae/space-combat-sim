class_name RadarMarks
extends RefCounted
## The radar's contact marks: one shape per category, so friend and foe read apart by outline as well as colour,
## and a station's rectangle. The shapes are numbered as `radar_kernel::SHAPE_*`, in the order the painter draws them: a
## station under the ships, an enemy on top. Each is a unit mesh in units of the radar's dot radius (3 px at 1080p), filled
## for a plain mark and as an outline band for a hollow one (a broadcast beyond the sensors).

const STATION: int = 0
## Unknown: an X.
const CROSS: int = 1
## Navigation: a plus.
const PLUS: int = 2
## Neither friend nor foe (a civilian, or a neutral people's military): a triangle, point up.
const TRIANGLE: int = 3
## Ally: a circle.
const CIRCLE: int = 4
## Enemy: a diamond.
const DIAMOND: int = 5
const COUNT: int = 6

## The station rectangle's half-width and half-height in dot radii: today's size, which a near station's real extent outgrows
## (`RadarModel.mark_scale`).
const STATION_HALF_WIDTH: float = 6.5 / 3.0
const STATION_HALF_HEIGHT: float = 3.5 / 3.0
## How much larger the selected contact's mark is drawn.
const SELECTED_SCALE: float = 1.4
## Sides of the circle: round at its few pixels.
const CIRCLE_SEGMENTS: int = 16

static var _filled: Dictionary = {}
# Outline bands by shape and thickness (over the dot radius, in thousandths).
static var _outlines: Dictionary = {}


## The shape of a category as the kernel picks it (`radar_kernel::shape`): tests and readouts.
static func of_category(category: TargetCategories.Category, station: bool = false) -> int:
	match category:
		TargetCategories.Category.UNKNOWN:
			return CROSS
		TargetCategories.Category.NAVIGATION:
			return PLUS
	if station:
		return STATION
	match category:
		TargetCategories.Category.ENEMIES:
			return DIAMOND
		TargetCategories.Category.CIVILIAN, TargetCategories.Category.MILITARY:
			return TRIANGLE
	return CIRCLE


## The outline of `shape` in units of the dot radius, as the design sheet drew it at 1080p (radius 3 px).
static func outline(shape: int) -> PackedVector2Array:
	match shape:
		STATION:
			return _rect(STATION_HALF_WIDTH, STATION_HALF_HEIGHT)
		CROSS:
			return _rotated(_plus(1.5, 1.1 / 3.0), PI / 4.0)
		PLUS:
			return _plus(1.5, 1.25 / 3.0)
		TRIANGLE:
			var t := PackedVector2Array()
			for a: float in [-90.0, 30.0, 150.0]:
				t.append(Vector2.from_angle(deg_to_rad(a)) * 1.6)
			return t
		DIAMOND:
			return PackedVector2Array([Vector2(0.0, -1.5), Vector2(1.5, 0.0), Vector2(0.0, 1.5), Vector2(-1.5, 0.0)])
	var c := PackedVector2Array()
	for i: int in CIRCLE_SEGMENTS:
		c.append(Vector2.from_angle(TAU * float(i) / float(CIRCLE_SEGMENTS)) * (3.5 / 3.0))
	return c


## `shape` filled, as a unit mesh. Kept.
static func filled_mesh(shape: int) -> ArrayMesh:
	if _filled.has(shape):
		return _filled[shape]
	var points: PackedVector2Array = outline(shape)
	var mesh: ArrayMesh = _mesh(points, Geometry2D.triangulate_polygon(points))
	_filled[shape] = mesh
	return mesh


## `shape`'s outline as a band `thickness` wide (over the dot radius), centred on the outline, with mitred corners. Kept per
## thickness.
static func outline_mesh(shape: int, thickness: float) -> ArrayMesh:
	var key: int = shape * 1000000 + roundi(thickness * 1000.0)
	if _outlines.has(key):
		return _outlines[key]
	var points: PackedVector2Array = outline(shape)
	var n: int = points.size()
	var outward: float = -1.0 if Geometry2D.is_polygon_clockwise(points) else 1.0
	var vertices := PackedVector2Array()
	var indices := PackedInt32Array()
	for i: int in n:
		var before: Vector2 = points[i] - points[(i + n - 1) % n]
		var after: Vector2 = points[(i + 1) % n] - points[i]
		var n1: Vector2 = Vector2(before.y, -before.x).normalized() * outward
		var n2: Vector2 = Vector2(after.y, -after.x).normalized() * outward
		var mid: Vector2 = (n1 + n2).normalized()
		var miter: Vector2 = mid / maxf(mid.dot(n1), 0.25)
		vertices.append(points[i] - miter * thickness * 0.5)
		vertices.append(points[i] + miter * thickness * 0.5)
		var j: int = (i + 1) % n
		indices.append_array(PackedInt32Array([2 * i, 2 * i + 1, 2 * j + 1, 2 * i, 2 * j + 1, 2 * j]))
	var mesh: ArrayMesh = _mesh(vertices, indices)
	_outlines[key] = mesh
	return mesh


## The waypoint's mark on the radar: a square bracket pair, `[ ]`, `half` px from the contact, as two polylines.
static func waypoint_brackets(at: Vector2, half: float) -> Array[PackedVector2Array]:
	var serif: float = half * 0.45
	var left := PackedVector2Array([at + Vector2(-half + serif, -half), at + Vector2(-half, -half), at + Vector2(-half, half),
			at + Vector2(-half + serif, half)])
	var right := PackedVector2Array([at + Vector2(half - serif, -half), at + Vector2(half, -half), at + Vector2(half, half),
			at + Vector2(half - serif, half)])
	return [left, right]


static func _rect(hx: float, hy: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(-hx, -hy), Vector2(hx, -hy), Vector2(hx, hy), Vector2(-hx, hy)])


# A plus of arms `h` long from the centre and `t` thick on each side of their axis.
static func _plus(h: float, t: float) -> PackedVector2Array:
	return PackedVector2Array([Vector2(-t, -h), Vector2(t, -h), Vector2(t, -t), Vector2(h, -t), Vector2(h, t), Vector2(t, t),
			Vector2(t, h), Vector2(-t, h), Vector2(-t, t), Vector2(-h, t), Vector2(-h, -t), Vector2(-t, -t)])


static func _rotated(points: PackedVector2Array, angle: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Vector2 in points:
		out.append(p.rotated(angle))
	return out


static func _mesh(vertices: PackedVector2Array, indices: PackedInt32Array) -> ArrayMesh:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
