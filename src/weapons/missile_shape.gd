class_name MissileShape
extends RefCounted
## A guided round as it is drawn in flight: a small finned body, lit by the star, and its rocket's plume (`missile_plume.gdshader`): a glow
## at the nozzle, a flame and a short fading trail. One mesh with two surfaces, so `BoltMesh` draws every round of a look with one multimesh
## and nothing is done a round a frame. Like a bolt's drop its nose points down -Y and its tail runs up +Y.
##
## The body keeps its true size; only the plume keeps a least size on the screen. The plume burns from the launch until the round's row
## ends: a strike, an interceptor, or its burnout (`WeaponSpec.lifetime_s`).

const BODY_SHADER: Shader = preload("res://assets/shaders/missile_body.gdshader")
const PLUME_SHADER: Shader = preload("res://assets/shaders/missile_plume.gdshader")
const SIDES: int = 10
## The pieces of the trail's ribbon along its length.
const TRAIL_STEPS: int = 8
## The body's outline from the nose aft: how far along it (0 to 1), its radius against the round's, and its paint from there on.
const DARK := Color(0.05, 0.05, 0.055)
const PAINT := Color(0.55, 0.55, 0.53)
const BAND := Color(0.4, 0.04, 0.03)
const OUTLINE: Array[Array] = [[0.0, 0.0, DARK], [0.04, 0.72, DARK], [0.09, 1.0, PAINT], [0.22, 1.0, BAND], [0.27, 1.0, PAINT], [0.96, 1.0, DARK],
		[1.0, 0.8, DARK], [1.0, 0.0, DARK]]
## The four tail fins: how far aft they start, and how far out they reach, in radii.
const FIN_FROM: float = 0.8
const FIN_REACH: float = 2.0

static var _body_material: ShaderMaterial = null


## The mesh for rounds of `weapon`, which has a plume.
static func mesh(weapon: WeaponSpec) -> ArrayMesh:
	var out := ArrayMesh.new()
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _body(weapon.bolt_length_m, weapon.bolt_radius_m))
	out.surface_set_material(0, _body_paint())
	out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, _plume())
	out.surface_set_material(1, plume_material(weapon))
	return out


## How far a round of `weapon` with its whole plume reaches behind its middle, m.
static func reach_m(weapon: WeaponSpec) -> float:
	return 0.5 * weapon.bolt_length_m + weapon.trail_m


static func plume_material(weapon: WeaponSpec) -> ShaderMaterial:
	var out := ShaderMaterial.new()
	out.shader = PLUME_SHADER
	out.render_priority = Material.RENDER_PRIORITY_MAX - 1
	out.set_shader_parameter(&"tint", Vector3(weapon.plume_color.r, weapon.plume_color.g, weapon.plume_color.b))
	out.set_shader_parameter(&"nozzle_m", 0.5 * weapon.bolt_length_m)
	out.set_shader_parameter(&"trail_m", weapon.trail_m)
	out.set_shader_parameter(&"glow_m", weapon.plume_m)
	return out


static func _body_paint() -> ShaderMaterial:
	if _body_material == null:
		_body_material = ShaderMaterial.new()
		_body_material.shader = BODY_SHADER
	return _body_material


static func _body(length_m: float, radius_m: float) -> Array:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for k: int in OUTLINE.size() - 1:
		var from := Vector2(float(OUTLINE[k][1]) * radius_m, (float(OUTLINE[k][0]) - 0.5) * length_m)
		var to := Vector2(float(OUTLINE[k + 1][1]) * radius_m, (float(OUTLINE[k + 1][0]) - 0.5) * length_m)
		var out: Vector2 = Vector2(to.y - from.y, from.x - to.x).normalized()  # square to the outline, away from the axis
		tool.set_color(OUTLINE[k][2])
		for s: int in SIDES:
			var ring: Array[Vector3] = []
			var normals: Array[Vector3] = []
			for step: int in 2:
				var turn := Basis(Vector3.UP, TAU * float(s + step) / float(SIDES))
				normals.append(turn * Vector3(out.x, out.y, 0.0))
				ring.append_array([turn * Vector3(from.x, from.y, 0.0), turn * Vector3(to.x, to.y, 0.0)])
			for corner: int in [0, 1, 2, 2, 1, 3]:
				tool.set_normal(normals[corner / 2])
				tool.add_vertex(ring[corner])
	tool.set_color(PAINT)
	for fin: int in 4:
		var turn := Basis(Vector3.UP, 0.5 * PI * (float(fin) + 0.5))
		var root: Vector3 = Vector3(0.0, (FIN_FROM - 0.5) * length_m, 0.0)
		var foot: Vector3 = Vector3(0.0, 0.49 * length_m, 0.0)
		var tip: Vector3 = Vector3(FIN_REACH * radius_m, 0.49 * length_m, 0.0)
		for side: float in [1.0, -1.0]:
			tool.set_normal(turn * Vector3(0.0, 0.0, side))
			for corner: Vector3 in ([root, tip, foot] if side > 0.0 else [root, foot, tip]):
				tool.add_vertex(turn * corner)
	return tool.commit_to_arrays()


# The glow's square and the trail's ribbon, placed by the shader: UV is where on them, UV2.x which of the two.
static func _plume() -> Array:
	var points := PackedVector2Array([Vector2(-1, -1), Vector2(1, -1), Vector2(-1, 1), Vector2(1, 1)])
	var part := PackedVector2Array([Vector2.ZERO, Vector2.ZERO, Vector2.ZERO, Vector2.ZERO])
	var indices := PackedInt32Array([0, 1, 2, 2, 1, 3])
	for step: int in TRAIL_STEPS + 1:
		var first: int = points.size()
		points.append_array([Vector2(-1.0, float(step) / float(TRAIL_STEPS)), Vector2(1.0, float(step) / float(TRAIL_STEPS))])
		part.append_array([Vector2.RIGHT, Vector2.RIGHT])
		if step < TRAIL_STEPS:
			indices.append_array([first, first + 1, first + 2, first + 2, first + 1, first + 3])
	var places := PackedVector3Array()
	for point: Vector2 in points:
		places.append(Vector3(point.x, point.y, 0.0))
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = places
	arrays[Mesh.ARRAY_TEX_UV] = points
	arrays[Mesh.ARRAY_TEX_UV2] = part
	arrays[Mesh.ARRAY_INDEX] = indices
	return arrays
