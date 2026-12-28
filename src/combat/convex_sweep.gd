class_name ConvexSweep
extends RefCounted
## The convex hit volumes of the swept ram test (architecture §16 D32, M3-T04): boxes and capsules placed in a body's frame, as
## `Damageable` keeps them. The test itself, whether two of them meet while one moves in a straight line, is the native core's
## (`ScsRamSweep`, `ram_sweep.rs`), which `RamResolver` hands them to.
##
## A volume can be shrunk by the overlap that counts as a ram (`Convex.of(..., shrink)`: the points at least that deep inside
## it), so "they meet" means "a point of one is at least that deep inside the other".


## A box or a capsule placed in some frame.
class Convex extends RefCounted:
	var is_box: bool = true
	## True when shrinking left nothing (a part thinner than twice the shrink).
	var empty: bool = false
	var centre: Vector3 = Vector3.ZERO
	## Box: its axes (orthonormal columns) and half extents.
	var axes: Basis = Basis.IDENTITY
	var half: Vector3 = Vector3.ZERO
	## Capsule: the ends of its axis and its radius.
	var p0: Vector3 = Vector3.ZERO
	var p1: Vector3 = Vector3.ZERO
	var radius: float = 0.0
	## Radius of a sphere round `centre` that holds the volume.
	var reach: float = 0.0
	## The axis-aligned box that holds the volume, in its frame.
	var bounds: AABB = AABB()

	## `shape` (a body's hit volume) placed by `body_to_frame`, keeping only its points at least `shrink` deep inside it.
	static func of(shape: HitShape, body_to_frame: Transform3D, shrink: float = 0.0) -> Convex:
		var convex := Convex.new()
		var xform: Transform3D = body_to_frame * shape.transform
		convex.centre = xform.origin
		if shape.kind == HitShape.Kind.BOX:
			convex.axes = xform.basis.orthonormalized()
			convex.half = shape.half_extents - Vector3.ONE * shrink
			convex.empty = convex.half.x < 0.0 or convex.half.y < 0.0 or convex.half.z < 0.0
			convex.reach = convex.half.length()
		else:
			convex.is_box = false
			convex.p0 = xform * Vector3(0.0, -shape.half_segment, 0.0)
			convex.p1 = xform * Vector3(0.0, shape.half_segment, 0.0)
			convex.radius = shape.radius - shrink
			convex.empty = convex.radius < 0.0
			convex.reach = shape.half_segment + convex.radius
		convex.bounds = convex._bound()
		return convex

	## This volume moved by `xform` (a rigid motion: a pose in another frame).
	func placed(xform: Transform3D) -> Convex:
		var convex := Convex.new()
		convex.is_box = is_box
		convex.empty = empty
		convex.centre = xform * centre
		convex.axes = xform.basis * axes
		convex.half = half
		convex.p0 = xform * p0
		convex.p1 = xform * p1
		convex.radius = radius
		convex.reach = reach
		convex.bounds = convex._bound()
		return convex

	## This volume grown or shrunk by `factor` about its frame's origin (a ship scaled in a jump vortex's funnel, M6-T22). A shrunk
	## core is the whole core scaled, close to the scaled hull's own core.
	func scaled(factor: float) -> Convex:
		var convex := Convex.new()
		convex.is_box = is_box
		convex.empty = empty
		convex.centre = centre * factor
		convex.axes = axes
		convex.half = half * factor
		convex.p0 = p0 * factor
		convex.p1 = p1 * factor
		convex.radius = radius * factor
		convex.reach = reach * factor
		convex.bounds = AABB(bounds.position * factor, bounds.size * factor)
		return convex

	func _bound() -> AABB:
		var low := Vector3(support(Vector3.LEFT).x, support(Vector3.DOWN).y, support(Vector3.FORWARD).z)
		var high := Vector3(support(Vector3.RIGHT).x, support(Vector3.UP).y, support(Vector3.BACK).z)
		return AABB(low, high - low)

	## The point of the volume farthest along `n`.
	func support(n: Vector3) -> Vector3:
		if is_box:
			return (centre + axes.x * (half.x if axes.x.dot(n) >= 0.0 else -half.x)
					+ axes.y * (half.y if axes.y.dot(n) >= 0.0 else -half.y)
					+ axes.z * (half.z if axes.z.dot(n) >= 0.0 else -half.z))
		var end: Vector3 = p1 if (p1 - p0).dot(n) >= 0.0 else p0
		var length: float = n.length()
		return end + n * (radius / length) if length > 0.0 else end
