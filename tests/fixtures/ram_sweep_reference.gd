class_name RamSweepReference
extends RefCounted
## The ram resolver's swept test as GDScript ran it before M10-T68 moved it into the native core (`ram_sweep.rs`): every
## volume of one hull against every volume of the other, no tree. The reference the native test must match bit for bit.

## Volumes placed in the other hull's frame so far (`RamResolver.volumes_placed`).
var volumes_placed: int = 0


## `RamResolver._sweep_pair` as it was: {point} for a ram, empty for none.
func sweep_pair(first: Dictionary, second: Dictionary, deep: bool) -> Dictionary:
	var to_second: Basis = second["to_body"]
	var second_start: Vector3 = second["start"]
	var second_move: Vector3 = (second["end"] as Vector3) - second_start
	var start: Vector3 = to_second * ((first["start"] as Vector3) - second_start)
	var move: Vector3 = to_second * ((first["end"] as Vector3) - (first["start"] as Vector3) - second_move)
	var mine: Damageable = first["damageable"]
	var theirs: Damageable = second["damageable"]
	if SweepMath.segment_sphere(start, start + move, Vector3.ZERO, mine.bounding_radius + theirs.bounding_radius) < 0.0:
		return {}
	if not _sphere_reaches(start, mine.bounding_radius, move, theirs.ram_bounds):
		return {}
	var pose := Transform3D(to_second * (first["basis"] as Basis), start)
	for i: int in mine.ram_volumes.size():
		var volume: ConvexSweep.Convex = mine.ram_volumes[i]
		if not _sphere_reaches(pose * volume.centre, volume.reach, move, theirs.ram_bounds):
			continue
		volumes_placed += 1
		var a: ConvexSweep.Convex = volume.placed(pose)
		var swept: AABB = a.swept_bounds(move)
		if not swept.intersects(theirs.ram_bounds):
			continue
		var a_core: ConvexSweep.Convex = null
		for j: int in theirs.ram_volumes.size():
			var b: ConvexSweep.Convex = theirs.ram_volumes[j]
			if not swept.intersects(b.bounds) or not ConvexSweep.overlaps(a, move, b):
				continue
			if deep:
				if a_core == null:
					a_core = mine.ram_cores[i].placed(pose)
				if not (ConvexSweep.overlaps(a, move, theirs.ram_cores[j]) or ConvexSweep.overlaps(a_core, move, b)):
					continue
			var t: float = maxf(ConvexSweep.spheres_meet(a, move, b), 0.0)
			return {"point": second_start + second_move * t + (second["basis"] as Basis) * ((a.centre + move * t + b.centre) * 0.5)}
	return {}


static func _sphere_reaches(centre: Vector3, radius: float, move: Vector3, box: AABB) -> bool:
	var r: float = radius + RamResolver.SWEEP_CULL_PAD_M
	var held := AABB(centre - Vector3(r, r, r), Vector3(r, r, r) * 2.0)
	return held.merge(AABB(held.position + move, held.size)).intersects(box)
