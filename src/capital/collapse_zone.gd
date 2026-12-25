class_name CollapseZone
extends RefCounted
## Whom a collapsing jump point takes with it, in the point's frame (origin the mouth's middle, +Z down the funnel). Pure.
##
## A ship is caught when its middle is within one mouth radius of the mouth's middle (an elliptical mouth's radius that way), or when any part
## of it, bow to stern, is in the funnel.

## How many places along a hull are looked at.
const ALONG: int = 9
## The pilot near a point that was hit is warned within this many mouth radii.
const WARN_RADII: float = 3.0


## Whether a ship with its pose `at` in the point's frame, reaching `half_m` from its middle to its bow and its stern, is caught.
static func catches(fit: VortexFit, at: Transform3D, half_m: float) -> bool:
	if is_near(fit, at.origin, 1.0):
		return true
	var along: Vector3 = at.basis.z.normalized() * half_m
	for k: int in ALONG:
		if VortexHazard.inside(fit, at.origin + along * (2.0 * k / (ALONG - 1) - 1.0)):
			return true
	return false


## Whether `at` is within `radii` mouth radii of the mouth's middle.
static func is_near(fit: VortexFit, at: Vector3, radii: float) -> bool:
	var axes: Vector2 = fit.semi_axes() * radii
	return Vector3(at.x / axes.x, at.y / axes.y, at.z / axes.y).length() <= 1.0


## Whether a ship moving at `velocity` can be out of reach in `seconds` by braking and pushing itself aside, its bow where it is (there is no
## time to turn a big hull); without a `capability` it only drifts.
static func can_get_clear(fit: VortexFit, at: Transform3D, velocity: Vector3, half_m: float, capability: ShipCapability, seconds: float) -> bool:
	var drifted: Vector3 = at.origin + velocity * seconds
	if capability != null:
		var share: float = 0.5 * seconds * seconds
		drifted += at.basis.z.normalized() * capability.a_retro * share + _aside(at) * minf(capability.a_rcs.x, capability.a_rcs.y) * share
	return not catches(fit, Transform3D(at.basis, drifted), half_m)


## The way pieces fly from `at`: from the funnel's far end out through the mouth.
static func outward(fit: VortexFit, at: Vector3) -> Vector3:
	var way: Vector3 = at - Vector3(0.0, 0.0, fit.depth_m * 1.25)
	return way.normalized() if way.z < 0.0 and absf(way.z) > 0.6 * way.length() else (Vector3(way.x, way.y, 0.0).normalized() * 0.7 + Vector3(0.0, 0.0, -1.0)).normalized()


# Out from the point's axis, square to the ship's nose.
static func _aside(at: Transform3D) -> Vector3:
	var nose: Vector3 = at.basis.z.normalized()
	var out: Vector3 = Vector3(at.origin.x, at.origin.y, 0.0)
	out -= nose * out.dot(nose)
	return out.normalized() if out.length() > 1.0 else at.basis.x.normalized()
