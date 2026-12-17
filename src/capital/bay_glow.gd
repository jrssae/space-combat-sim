class_name BayGlow
extends RefCounted
## The dim glow in the corners of a bay's hall while its door is open: the pure rules. The generator leaves the glow as a light
## of the role `corner_glow` in `hardpoints.json`, standing at the hall's middle: the hall's cross-section (`outline`, counter-
## clockwise seen from the bow, relative to the light), the corners the glow lies in (`corners`, on that outline), how far it
## reaches round each (`radius_m`), half the hall's depth and its colour and strength. No lamp is drawn and none is lit: the
## glow is patches of added colour on the walls, brightest in the corner and gone at its reach, at both ends of the hall. A
## real light per corner would take most of the light rig's few slots.

const ROLE: String = "corner_glow"
## The patches float this far off the walls, m.
const INSET_M: float = 0.06
## A patch is cut into steps this share of its reach, along the wall and into the hall.
const STEP_SHARE: float = 0.2
## The patch on the end wall has this many spokes.
const SPOKES: int = 24


## The glow of `bay` in a hardpoints dictionary (empty when it has none).
static func of(hardpoints: Dictionary, bay: String) -> Dictionary:
	for light: Variant in hardpoints.get("lights", []) if hardpoints.get("lights") is Array else []:
		if light is Dictionary and str((light as Dictionary).get("role", "")) == ROLE and str((light as Dictionary).get("name", "")) == bay + "_glow":
			return light
	return {}


## How brightly a patch glows `distance` from its corner, 0 to 1: full in the corner, falling smoothly to nothing at its reach.
static func falloff(distance: float, radius: float) -> float:
	var t: float = clampf(1.0 - distance / maxf(radius, 1e-3), 0.0, 1.0)
	return t * t


## The patches as triangles in the glow's own frame (x across the hall, y up, z along it): `vertices` and, per vertex, how
## brightly it glows (`levels`, 0 to 1). The end wall is at +z; the mouth, at -z, has none.
static func patches(glow: Dictionary) -> Dictionary:
	var vertices := PackedVector3Array()
	var levels := PackedFloat32Array()
	var outline: PackedVector2Array = _points(glow.get("outline"))
	var radius: float = float(glow.get("radius_m", 0.0))
	var half_depth: float = float(glow.get("half_depth_m", 0.0))
	if outline.size() < 3 or radius <= 0.0:
		return {"vertices": vertices, "levels": levels}
	var starts := PackedFloat32Array()  # where each side of the outline starts, along the outline
	var around: float = 0.0
	for i: int in outline.size():
		starts.append(around)
		around += outline[i].distance_to(outline[(i + 1) % outline.size()])
	for corner: Vector2 in _points(glow.get("corners")):
		var at: float = _along(outline, starts, corner)
		for end: float in [-1.0, 1.0]:
			_wall_patch(vertices, levels, outline, starts, around, at, end * half_depth, -end, radius)
		_end_patch(vertices, levels, outline, corner, half_depth - INSET_M, radius)
	return {"vertices": vertices, "levels": levels}


# The patch on the walls round the corner `at` along the outline, from the hall's end at `z_end` `inward` (+1 or -1) into it.
static func _wall_patch(vertices: PackedVector3Array, levels: PackedFloat32Array, outline: PackedVector2Array, starts: PackedFloat32Array,
		around: float, at: float, z_end: float, inward: float, radius: float) -> void:
	var step: float = STEP_SHARE * radius
	# Cuts along the outline: even steps, and every bend within reach, so no piece spans two walls.
	var cuts: Array[float] = []
	var n: int = ceili(1.0 / STEP_SHARE)
	for k: int in range(-n, n + 1):
		cuts.append(float(k) * step)
	for start: float in starts:
		var off: float = wrapf(start - at, -0.5 * around, 0.5 * around)
		if absf(off) < radius:
			cuts.append(off)
	cuts.sort()
	for i: int in cuts.size() - 1:
		var a: float = cuts[i]
		var b: float = cuts[i + 1]
		if b - a < 1e-4:
			continue
		var side: int = _side_at(starts, around, wrapf(at + 0.5 * (a + b), 0.0, around))
		var from: Vector2 = outline[side]
		var along: Vector2 = (outline[(side + 1) % outline.size()] - from).normalized()
		var into: Vector2 = Vector2(-along.y, along.x) * INSET_M  # the outline runs counter-clockwise: its inside is to the left
		var pa: Vector2 = from + along * (wrapf(at + a, 0.0, around) - starts[side]) + into
		var pb: Vector2 = pa + along * (b - a)
		for row: int in n:
			var d0: float = float(row) * step
			var d1: float = d0 + step
			var quad: Array[Vector3] = [Vector3(pa.x, pa.y, z_end + inward * d0), Vector3(pb.x, pb.y, z_end + inward * d0),
					Vector3(pb.x, pb.y, z_end + inward * d1), Vector3(pa.x, pa.y, z_end + inward * d1)]
			var glow: Array[float] = [falloff(Vector2(a, d0).length(), radius), falloff(Vector2(b, d0).length(), radius),
					falloff(Vector2(b, d1).length(), radius), falloff(Vector2(a, d1).length(), radius)]
			for k: int in [0, 1, 2, 0, 2, 3]:
				vertices.append(quad[k])
				levels.append(glow[k])


# The patch on the end wall round `corner`: a fan of spokes, the pieces outside the hall's outline left out.
static func _end_patch(vertices: PackedVector3Array, levels: PackedFloat32Array, outline: PackedVector2Array, corner: Vector2, z: float,
		radius: float) -> void:
	var rings: int = ceili(1.0 / STEP_SHARE)
	for spoke: int in SPOKES:
		var d0: Vector2 = Vector2.from_angle(TAU * float(spoke) / float(SPOKES))
		var d1: Vector2 = Vector2.from_angle(TAU * float(spoke + 1) / float(SPOKES))
		for ring: int in rings:
			var r0: float = radius * float(ring) / float(rings)
			var r1: float = radius * float(ring + 1) / float(rings)
			var quad: Array[Vector2] = [corner + d0 * r0, corner + d1 * r0, corner + d1 * r1, corner + d0 * r1]
			var glow: Array[float] = [falloff(r0, radius), falloff(r0, radius), falloff(r1, radius), falloff(r1, radius)]
			for tri: Array in [[0, 1, 2], [0, 2, 3]]:
				var middle: Vector2 = (quad[tri[0]] + quad[tri[1]] + quad[tri[2]]) / 3.0
				if quad[tri[0]].is_equal_approx(quad[tri[1]]) or not Geometry2D.is_point_in_polygon(middle, outline):
					continue
				for k: int in tri:
					vertices.append(Vector3(quad[k].x, quad[k].y, z))
					levels.append(glow[k])


# How far along the outline the point of it nearest `point` lies.
static func _along(outline: PackedVector2Array, starts: PackedFloat32Array, point: Vector2) -> float:
	var best: float = 0.0
	var nearest: float = INF
	for i: int in outline.size():
		var on: Vector2 = Geometry2D.get_closest_point_to_segment(point, outline[i], outline[(i + 1) % outline.size()])
		if on.distance_to(point) < nearest:
			nearest = on.distance_to(point)
			best = starts[i] + on.distance_to(outline[i])
	return best


# The side of the outline that holds the place `at` along it.
static func _side_at(starts: PackedFloat32Array, around: float, at: float) -> int:
	for i: int in range(starts.size() - 1, -1, -1):
		if at >= starts[i] - 1e-5:
			return i
	return 0 if at < around else starts.size() - 1


static func _points(raw: Variant) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Variant in raw if raw is Array else []:
		if p is Array and (p as Array).size() == 2:
			out.append(Vector2(float(p[0]), float(p[1])))
	return out
