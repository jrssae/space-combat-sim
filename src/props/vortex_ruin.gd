class_name VortexRuin
extends RefCounted
## What is seen of a jump vortex from a hit from outside to its burst, one per vortex: the walls buckle and tear, from the place of the hit
## outward, into a fine net of golden threads along which small flashes run; at the collapse a flash deep in the throat blows the net out and
## forward through the mouth, with a shock ring and burning shreds (`blast`), in place of the closing flash. A picture only: who may pass and
## who is caught do not ask it. All of it is a function of `VortexTiming.ruin` and the place of the hit, worked out in the shaders
## (`vortex_wound.gdshaderinc` and those that include it), so an opening nothing hit pays nothing for it.
##
## A sound for the burst starts where `_flew` is set: once for each vortex, at the tick of the collapse.

const BLAST_SHADER: Shader = preload("res://src/props/vortex_blast.gdshader")
const WOUND: StringName = &"vortex_wound"
## The blast's pieces, numbered by kind in the shader: the flash, the ring's grid and the shreds, each of `SHRED_PARTS`.
const RING_AROUND: int = 96
const RING_DOWN: int = 6
const SHREDS: int = 110
const SHRED_PARTS: int = 5
## How far the burst reaches from the mouth's middle, mouth radii and depths: the drawn bounds.
const REACH: float = 4.0
static var BLAST_FROM_PX: float = VortexLook.number("ruin", "blast_from_px", 4.0)
static var LIGHT_ENERGY: float = VortexLook.number("ruin", "light_energy", 5.0)
static var LIGHT_COLOUR: Color = VortexLook.colour(VortexLook.section("ruin").get("light_colour"), Color(1.0, 0.72, 0.36))
static var BURST_ENERGY: float = VortexLook.number("ruin", "burst_energy", 26.0)
static var BURST_COLOUR: Color = VortexLook.colour(VortexLook.section("ruin").get("burst_colour"), Color(1.0, 0.7, 0.82))

static var _mesh: ArrayMesh = null
static var _material: ShaderMaterial = null

## The burst's flash, ring and shreds, there from the hit until the burst is over.
var blast: MeshInstance3D = null
var _whole: ShaderMaterial = null  # the funnel's own material
var _path: BallPath = null
var _on: bool = false
var _flew: bool = false  # it has burst


## The ball on `path` has just come in at the mouth.
func strike(path: BallPath) -> void:
	_path = path


## Puts `vortex`'s walls, blast and light on its age, after everything else of it is drawn.
func draw(vortex: JumpVortex) -> void:
	var share: float = vortex.timing.ruin(vortex.age_s)
	if share <= 0.0:
		clear(vortex.funnel)
		return
	_on = true
	var fit: VortexFit = vortex.fit
	var full := Vector3(fit.mouth_half_width_m, fit.mouth_radius_m, fit.depth_m)
	var hit: Vector3 = (_path.at(1.0) if _path != null else Vector3(0.0, -BallPath.OFF_AXIS * fit.mouth_radius_m, 0.0)) / full
	var since_s: float = vortex.age_s - vortex.timing.hit_at_s
	var wound := Vector4(share, hit.x, hit.y, since_s)
	var funnel: MeshInstance3D = vortex.funnel
	funnel.set_instance_shader_parameter(WOUND, wound)
	if blast == null:
		blast = make_blast()
		vortex.add_child(blast)
		_whole = funnel.material_override as ShaderMaterial
		funnel.material_override = VortexParts.torn_material(_whole)
		funnel.extra_cull_margin = REACH * maxf(full.x, full.y)
		funnel.sorting_offset = 2.0 * (full.x + full.z)  # drawn over the blast's flash: a thread's faint edge must not cut it out
	blast.visible = vortex.radius_px >= BLAST_FROM_PX
	blast.scale = full
	blast.set_instance_shader_parameter(WOUND, wound)
	if share < 1.0:
		vortex.emitter.color = LIGHT_COLOUR
		vortex.emitter.energy = LIGHT_ENERGY * flicker(since_s) * smoothstep(0.0, 0.1, share)
		return
	if not _flew:
		_flew = true
		funnel.reset_physics_interpolation()
	# The timing has no funnel left, only its closing flash, which gives way to the burst.
	vortex.flash_quad.visible = false
	funnel.visible = true
	funnel.scale = full
	funnel.set_instance_shader_parameter(&"vortex_state", Vector4(1.0, 0.0, SimClock.now(), 0.01))
	vortex.emitter.color = BURST_COLOUR
	vortex.emitter.energy = BURST_ENERGY * pow(2.0 - share, 3.0)


## The light of the torn walls `since_s` after the hit, 0.6 to 1: it flickers with the net.
static func flicker(since_s: float) -> float:
	var step: float = floorf(since_s * 15.0)
	return 0.6 + 0.4 * fposmod(sin(step * 12.9898) * 43758.5453, 1.0)


## Leaves nothing of it on `funnel` or in the scene.
func clear(funnel: MeshInstance3D) -> void:
	if not _on:
		return
	_on = false
	_flew = false
	_path = null
	funnel.set_instance_shader_parameter(WOUND, Vector4.ZERO)
	funnel.material_override = _whole
	funnel.sorting_offset = 0.0
	funnel.extra_cull_margin = 0.0
	if blast != null:
		blast.queue_free()
		blast = null


## Hidden nodes with the materials it draws with, for the shader warm-up to find.
static func warm_nodes() -> Array[MeshInstance3D]:
	var torn := MeshInstance3D.new()
	torn.name = "TornFunnel"
	torn.mesh = VortexParts.funnel_mesh()
	torn.material_override = VortexParts.torn_material(VortexParts.funnel_material(JumpVortex.DEFAULT_COLOURS, JumpVortex.Direction.DEPARTURE))
	torn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	torn.visible = false
	return [make_blast(), torn]


## A hidden node that draws the blast.
static func make_blast() -> MeshInstance3D:
	if _mesh == null:
		_mesh = _pieces()
		_material = ShaderMaterial.new()
		_material.shader = BLAST_SHADER
		_material.set_shader_parameter(&"well", VortexLook.number("look", "well", VortexParts.WELL))
	var node := MeshInstance3D.new()
	node.name = "Blast"
	node.mesh = _mesh
	node.material_override = _material
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.custom_aabb = AABB(-REACH * Vector3.ONE, 2.0 * REACH * Vector3.ONE)
	node.visible = false
	return node


# The blast's vertices, numbered for the shader, which places them.
static func _pieces() -> ArrayMesh:
	var uvs := PackedVector2Array()
	var numbers := PackedVector2Array()
	var indices := PackedInt32Array()
	_add_grid(Vector2i(1, 1), Vector2(0.0, 0.0), uvs, numbers, indices)
	_add_grid(Vector2i(RING_AROUND, RING_DOWN), Vector2(0.0, 1.0), uvs, numbers, indices)
	for n: int in SHREDS:
		_add_grid(Vector2i(SHRED_PARTS, 1), Vector2(n, 2.0), uvs, numbers, indices)
	var vertices := PackedVector3Array()
	vertices.resize(uvs.size())
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_TEX_UV2] = numbers
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


# One piece of `cells` cells, every vertex with the piece's `number`.
static func _add_grid(cells: Vector2i, number: Vector2, uvs: PackedVector2Array, numbers: PackedVector2Array, indices: PackedInt32Array) -> void:
	var first: int = uvs.size()
	var row: int = cells.x + 1
	for j: int in cells.y + 1:
		for i: int in row:
			uvs.append(Vector2(float(i) / cells.x, float(j) / cells.y))
			numbers.append(number)
	for j: int in cells.y:
		for i: int in cells.x:
			var at: int = first + j * row + i
			indices.append_array([at, at + 1, at + row, at + 1, at + row + 1, at + row])
