class_name PlumeMeshes
extends RefCounted
## The thruster plumes' shared meshes and materials (architecture §7.1), built once and shared by every ship's
## `ThrusterVisuals`: the unit cone, the core disc, the instanced plume that bakes both into one surface, and the plume
## material per engine colour.

const PLUME_MATERIAL: Material = preload("res://assets/materials/thruster_plume.tres")
const CORE_MATERIAL: Material = preload("res://assets/materials/thruster_glow.tres")
## Sides of the cone, and rings along it (the rings carry the fade, so more of them make a smoother one).
const CONE_SEGMENTS: int = 16
const CONE_RINGS: int = 6
## Radius at the far end of the cone as a fraction of the radius at the nozzle.
const CONE_TIP_RADIUS: float = 0.3
## Vertex alpha along the cone is `(1 - t) ^ CONE_FADE_POWER` for t = 0 at the nozzle to 1 at the far end.
const CONE_FADE_POWER: float = 1.6
## The instanced core's offset as a share of the plume's length (its instance is scaled by the length): 0.05 m at a main
## nozzle's full level.
const CORE_OFFSET_SHARE: float = 0.02
## Diameter of the core disc as a multiple of the plume radius.
const CORE_DIAMETER_PER_RADIUS: float = 2.6
## The core texture's falloff, baked into the instanced disc's vertex colours: (radius share, level).
const CORE_FALLOFF: Array[Vector2] = [Vector2(0.0, 1.0), Vector2(0.3, 0.55), Vector2(1.0, 0.0)]

static var _cone_mesh: ArrayMesh = null
static var _core_mesh: QuadMesh = null
static var _plume_mesh: ArrayMesh = null
# Instanced ships share one plume material per engine colour.
static var _instanced_materials: Dictionary[Color, Material] = {}


## A basis whose +Y axis is `exhaust` (any length; zero falls back to +Z) and whose other axes are arbitrary but
## orthonormal and right-handed.
static func plume_basis(exhaust: Vector3) -> Basis:
	var y: Vector3 = exhaust.normalized() if exhaust.length_squared() > 1e-12 else Vector3.BACK
	var helper: Vector3 = Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD
	var x: Vector3 = helper.cross(y).normalized()
	return Basis(x, y, x.cross(y))


## The shared unit cone: base (radius 1, alpha 1) at the origin, axis +Y to y = 1, far-end radius `CONE_TIP_RADIUS`
## with alpha 0. Vertex colours carry the fade, so one material serves every plume.
static func cone_mesh() -> ArrayMesh:
	if _cone_mesh != null:
		return _cone_mesh
	var arrays: Array = _cone_arrays()
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, PLUME_MATERIAL)
	_cone_mesh = mesh
	return _cone_mesh


## The shared unit disc quad (soft radial falloff in the material's texture), facing +Z in its own frame.
static func core_mesh() -> QuadMesh:
	if _core_mesh != null:
		return _core_mesh
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = CORE_MATERIAL
	_core_mesh = quad
	return _core_mesh


## The instanced plume: the unit cone and the core disc in one surface, drawn with the plume material. The disc lies across
## +Y at `CORE_OFFSET_SHARE` of the length, its radius `CORE_DIAMETER_PER_RADIUS / 2` of the cone's, its texture's falloff
## baked into vertex colours, so an instance scaled (radius, length, radius) draws both parts as the nodes do.
static func plume_mesh() -> ArrayMesh:
	if _plume_mesh != null:
		return _plume_mesh
	var arrays: Array = _cone_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var centre: int = vertices.size()
	var disc_radius: float = CORE_DIAMETER_PER_RADIUS * 0.5
	vertices.append(Vector3(0.0, CORE_OFFSET_SHARE, 0.0))
	normals.append(Vector3.UP)
	colors.append(Color(1.0, 1.0, 1.0, 1.0))
	for ring: int in range(1, CORE_FALLOFF.size()):
		var share: Vector2 = CORE_FALLOFF[ring]
		for segment: int in CONE_SEGMENTS:
			var angle: float = TAU * float(segment) / float(CONE_SEGMENTS)
			vertices.append(Vector3(cos(angle), 0.0, sin(angle)) * disc_radius * share.x + Vector3(0.0, CORE_OFFSET_SHARE, 0.0))
			normals.append(Vector3.UP)
			colors.append(Color(share.y, share.y, share.y, share.y))
	for segment: int in CONE_SEGMENTS:
		var next: int = (segment + 1) % CONE_SEGMENTS
		indices.append_array(PackedInt32Array([centre, centre + 1 + segment, centre + 1 + next]))
	for ring: int in range(1, CORE_FALLOFF.size() - 1):
		var inner: int = centre + 1 + (ring - 1) * CONE_SEGMENTS
		var outer: int = inner + CONE_SEGMENTS
		for segment: int in CONE_SEGMENTS:
			var next: int = (segment + 1) % CONE_SEGMENTS
			indices.append_array(PackedInt32Array([inner + segment, outer + segment, inner + next, inner + next, outer + segment, outer + next]))
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	_plume_mesh = mesh
	return _plume_mesh


## The plume material in `color`, shared by every instanced ship of that colour: the instance colour (the level) multiplies
## its vertex colours.
static func instanced_material(color: Color) -> Material:
	if not _instanced_materials.has(color):
		var copy := PLUME_MATERIAL.duplicate() as StandardMaterial3D
		copy.albedo_color = color
		copy.emission = color
		copy.vertex_color_use_as_albedo = true
		_instanced_materials[color] = copy
	return _instanced_materials[color]


## An own copy of `base` in `color`.
static func tinted(base: Material, color: Color) -> Material:
	var copy := base.duplicate() as StandardMaterial3D
	copy.albedo_color = color
	copy.emission = color
	return copy


static func _cone_arrays() -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	for ring: int in CONE_RINGS + 1:
		var t: float = float(ring) / float(CONE_RINGS)
		var radius: float = lerpf(1.0, CONE_TIP_RADIUS, t)
		var alpha: float = pow(1.0 - t, CONE_FADE_POWER)
		for segment: int in CONE_SEGMENTS:
			var angle: float = TAU * float(segment) / float(CONE_SEGMENTS)
			var around := Vector3(cos(angle), 0.0, sin(angle))
			vertices.append(around * radius + Vector3(0.0, t, 0.0))
			normals.append(around)
			colors.append(Color(1.0, 1.0, 1.0, alpha))
	for ring: int in CONE_RINGS:
		for segment: int in CONE_SEGMENTS:
			var next: int = (segment + 1) % CONE_SEGMENTS
			var a: int = ring * CONE_SEGMENTS + segment
			var b: int = ring * CONE_SEGMENTS + next
			var c: int = (ring + 1) * CONE_SEGMENTS + segment
			var d: int = (ring + 1) * CONE_SEGMENTS + next
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
