class_name BeamReach
extends RefCounted
## Whether a beam or a shot reaches what its pilot aims at. It ends on the first hull along its line, and the skin of a big ship may be in
## reach long before the middle that the pilot aims at. A beam is there at once; for a gun's shot all of it is where the target will be.


## Whether a beam or a flight `reach_m` long from `from` toward `at` strikes `body`, whose middle is at `origin` (all World): `at` lies within its
## reach, or a part of the hull on the way there does.
static func strikes(from: Vector3, at: Vector3, reach_m: float, body: Node3D, origin: Vector3) -> bool:
	var away: float = from.distance_to(at)
	if away <= reach_m:
		return true
	var hull: Damageable = Damageable.of(body) if body != null else null
	if hull == null or away - hull.bounding_radius - at.distance_to(origin) > reach_m:
		return false
	var place := Transform3D(body.global_basis.orthonormalized(), origin).affine_inverse()
	var a: Vector3 = place * from
	var b: Vector3 = place * (from + (at - from) * (reach_m / away))
	return hull.shapes.any(func(shape: HitShape) -> bool: return shape.sweep(a, b) >= 0.0)
