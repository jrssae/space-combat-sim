class_name PlumeMeshes
extends RefCounted
## The thruster plumes' shared meshes and materials (architecture §7.1), built once and shared by every ship's
## `ThrusterVisuals`: the unit cone, the core disc, the instanced plume that bakes both into one surface, and the plume
## material per engine colour. A big ship's (`CapitalPlumes`) are a mesh and a shader of their own.

const PLUME_MATERIAL: Material = preload("res://assets/materials/thruster_plume.tres")
const CORE_MATERIAL: Material = preload("res://assets/materials/thruster_glow.tres")
const CAPITAL_SHADER: Shader = preload("res://assets/shaders/capital_plume.gdshader")
## Sides of the light across a big ship's nozzle, and sides and rings of the tail behind it.
const CAPITAL_DISC_SEGMENTS: int = 48
const CAPITAL_SEGMENTS: int = 24
const CAPITAL_RINGS: int = 10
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
# The plumes of mouths with corners, by outline.
static var _mouth_meshes: Dictionary[PackedVector2Array, ArrayMesh] = {}
static var _capital_mesh: ArrayMesh = null
# Instanced ships share one plume material per engine colour.
static var _instanced_materials: Dictionary[Color, Material] = {}
# Big ships share one per engine color and heart.
static var _capital_materials: Dictionary[Array, Material] = {}


## A basis whose +Y axis is `exhaust` (any length; zero falls back to +Z) and whose other axes are arbitrary but
## orthonormal and right-handed.
static func plume_basis(exhaust: Vector3) -> Basis:
	var y: Vector3 = exhaust.normalized() if exhaust.length_squared() > 1e-12 else Vector3.BACK
	var helper: Vector3 = Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD
	var x: Vector3 = helper.cross(y).normalized()
	return Basis(x, y, x.cross(y))


## The axes of an opening with a width and a height, for its (unit) `exhaust`: X across the ship, Y the exhaust, Z along its height, so an
## oval or a slot stands upright however the engine is tilted. Straight up or down there is no upright. `up` leans it over.
static func seat_basis(exhaust: Vector3, up: Vector3 = Vector3.UP) -> Basis:
	var across: Vector3 = up.cross(exhaust)
	if across.length_squared() < 1e-6:
		return plume_basis(exhaust)
	across = across.normalized()
	return Basis(across, exhaust, across.cross(exhaust))


## The shared unit cone: base (radius 1, alpha 1) at the origin, axis +Y to y = 1, far-end radius `CONE_TIP_RADIUS`
## with alpha 0. Vertex colours carry the fade, so one material serves every plume.
static func cone_mesh() -> ArrayMesh:
	if _cone_mesh != null:
		return _cone_mesh
	var arrays: Array = _cone_arrays(_circle())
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
	if _plume_mesh == null:
		_plume_mesh = _plume_of(_circle(), Vector2.ONE * CORE_DIAMETER_PER_RADIUS * 0.5)
	return _plume_mesh


## The plume of `mouth` in the same form, for an instance scaled (half its width, length, half its height) along `NozzleMouth.basis`: the
## round one for an oval, else one of the mouth's own outline, shared by every mouth of that shape. The core stands out past the outline by the
## same margin all round, as far as past a round nozzle as wide as the slot is narrow.
static func mouth_mesh(mouth: NozzleMouth) -> ArrayMesh:
	if mouth.is_oval():
		return plume_mesh()
	var outline := PackedVector2Array()
	for point: Vector2 in mouth.outline():
		outline.append(Vector2(point.x, -point.y).snappedf(0.001))
	if not _mouth_meshes.has(outline):
		var margin: float = (CORE_DIAMETER_PER_RADIUS * 0.5 - 1.0) * minf(mouth.half_m.x, mouth.half_m.y)
		_mouth_meshes[outline] = _plume_of(outline, Vector2.ONE + Vector2.ONE * margin / mouth.half_m)
	return _mouth_meshes[outline]


# A plume whose cross-section at the nozzle is `outline` (x, z), its core that outline scaled by `core`.
static func _plume_of(outline: PackedVector2Array, core: Vector2) -> ArrayMesh:
	var arrays: Array = _cone_arrays(outline)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var centre: int = vertices.size()
	var sides: int = outline.size()
	vertices.append(Vector3(0.0, CORE_OFFSET_SHARE, 0.0))
	normals.append(Vector3.UP)
	colors.append(Color(1.0, 1.0, 1.0, 1.0))
	for ring: int in range(1, CORE_FALLOFF.size()):
		var share: Vector2 = CORE_FALLOFF[ring]
		for point: Vector2 in outline:
			vertices.append(Vector3(point.x * core.x * share.x, CORE_OFFSET_SHARE, point.y * core.y * share.x))
			normals.append(Vector3.UP)
			colors.append(Color(share.y, share.y, share.y, share.y))
	for segment: int in sides:
		indices.append_array(PackedInt32Array([centre, centre + 1 + segment, centre + 1 + (segment + 1) % sides]))
	for ring: int in range(1, CORE_FALLOFF.size() - 1):
		var inner: int = centre + 1 + (ring - 1) * sides
		var outer: int = inner + sides
		for segment: int in sides:
			var next: int = (segment + 1) % sides
			indices.append_array(PackedInt32Array([inner + segment, outer + segment, inner + next, inner + next, outer + segment, outer + next]))
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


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


## A big ship's engine, drawn by `capital_plume.gdshader`: the disc across the nozzle's mouth and the tail's tube, both of radius 1
## round +Y, the tail from 0 to 1. UV.x says which part a corner is of (0 the disc), UV.y how far along the tail it is.
static func capital_mesh() -> ArrayMesh:
	if _capital_mesh != null:
		return _capital_mesh
	var vertices := PackedVector3Array([Vector3.ZERO])
	var uvs := PackedVector2Array([Vector2.ZERO])
	var indices := PackedInt32Array()
	for segment: int in CAPITAL_DISC_SEGMENTS:
		var angle: float = TAU * float(segment) / float(CAPITAL_DISC_SEGMENTS)
		vertices.append(Vector3(cos(angle), 0.0, sin(angle)))
		uvs.append(Vector2.ZERO)
		indices.append_array(PackedInt32Array([0, 1 + segment, 1 + (segment + 1) % CAPITAL_DISC_SEGMENTS]))
	for ring: int in CAPITAL_RINGS + 1:
		var along: float = float(ring) / float(CAPITAL_RINGS)
		for segment: int in CAPITAL_SEGMENTS:
			var angle: float = TAU * float(segment) / float(CAPITAL_SEGMENTS)
			vertices.append(Vector3(cos(angle), along, sin(angle)))
			uvs.append(Vector2(1.0, along))
	for ring: int in CAPITAL_RINGS:
		var a: int = 1 + CAPITAL_DISC_SEGMENTS + ring * CAPITAL_SEGMENTS
		var b: int = a + CAPITAL_SEGMENTS
		for segment: int in CAPITAL_SEGMENTS:
			var next: int = (segment + 1) % CAPITAL_SEGMENTS
			indices.append_array(PackedInt32Array([a + segment, b + segment, a + next, a + next, b + segment, b + next]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	_capital_mesh = ArrayMesh.new()
	_capital_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return _capital_mesh


## The material of `capital_mesh` in `color`, its heart so white (1: all white), shared by every big ship of that light.
static func capital_material(color: Color, heart_white: float = 1.0) -> Material:
	var key: Array = [color, heart_white]
	if not _capital_materials.has(key):
		var made := ShaderMaterial.new()
		made.shader = CAPITAL_SHADER
		made.set_shader_parameter(&"glow", color)
		made.set_shader_parameter(&"heart_white", heart_white)
		_capital_materials[key] = made
	return _capital_materials[key]


## An own copy of `base` in `color`.
static func tinted(base: Material, color: Color) -> Material:
	var copy := base.duplicate() as StandardMaterial3D
	copy.albedo_color = color
	copy.emission = color
	return copy


static func _circle() -> PackedVector2Array:
	var out := PackedVector2Array()
	for segment: int in CONE_SEGMENTS:
		out.append(Vector2.from_angle(TAU * float(segment) / float(CONE_SEGMENTS)))
	return out


# The cone whose base is `outline` (x, z), a point a side.
static func _cone_arrays(outline: PackedVector2Array) -> Array:
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	var sides: int = outline.size()
	for ring: int in CONE_RINGS + 1:
		var t: float = float(ring) / float(CONE_RINGS)
		var radius: float = lerpf(1.0, CONE_TIP_RADIUS, t)
		var alpha: float = pow(1.0 - t, CONE_FADE_POWER)
		for point: Vector2 in outline:
			var around := Vector3(point.x, 0.0, point.y)
			vertices.append(around * radius + Vector3(0.0, t, 0.0))
			normals.append(around.normalized())
			colors.append(Color(1.0, 1.0, 1.0, alpha))
	for ring: int in CONE_RINGS:
		for segment: int in sides:
			var next: int = (segment + 1) % sides
			var a: int = ring * sides + segment
			var b: int = ring * sides + next
			var c: int = (ring + 1) * sides + segment
			var d: int = (ring + 1) * sides + next
			indices.append_array(PackedInt32Array([a, c, b, b, c, d]))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
