class_name TransitFlashes
extends RefCounted
## The white flashes at the rings of the jump vortices (`VortexTransits`), one per ship that comes out or goes through.
##
## They are one multimesh (`MOST` at once, nothing made per flash), so a wave of a hundred points bringing in hundreds of ships costs one draw
## call. It is a rendering-server instance, not a node: each flash is kept in its vortex's frame and placed from it every tick, so a rebase
## moves it with its vortex.

const SHADER: Shader = preload("res://src/props/transit_flash.gdshader")
const MOST: int = 256

## Flashes shown so far.
var shown: int = 0

var _mesh: QuadMesh = null  # the multimesh's mesh and material, kept alive with it
var _material: ShaderMaterial = null
var _multimesh := RID()
var _instance := RID()
var _visible: bool = false
var _vortex: Array[JumpVortex] = []  # each flash's vortex, which it moves with
var _at := PackedVector3Array()  # in its vortex's frame
var _radius := PackedFloat32Array()
var _age := PackedFloat32Array()
var _hold := PackedFloat32Array()  # how long each holds at its peak, s
var _rise := PackedFloat32Array()  # how long each takes to reach its peak, s
var _color := PackedColorArray()


## Flashes showing now.
func count() -> int:
	return _age.size()


## The level of the brightest one showing now, 0..1 (0 with none).
func brightest() -> float:
	var best: float = 0.0
	for k: int in _age.size():
		best = maxf(best, _level(k))
	return best


## Shows one at `at` (World) in `vortex`, sized to its ring and in its flash color, rising over `rise_s` and held at its peak `hold_s`.
func add(vortex: JumpVortex, at: Vector3, hold_s: float, rise_s: float) -> void:
	shown += 1
	if _age.size() >= MOST:
		return  # the oldest still fading keeps its slot; this one is lost in the crowd
	_vortex.append(vortex)
	_at.append(vortex.true_frame().affine_inverse() * at)
	_radius.append(VortexTransit.flash_radius_m(vortex.fit))
	_age.append(0.0)
	_hold.append(maxf(hold_s, 0.0))
	_rise.append(maxf(rise_s, VortexTransit.FLASH_RISE_S))
	_color.append(vortex.flash_colour)


## Moves them `delta` sim seconds on and draws them.
func step(delta: float) -> void:
	var i: int = 0
	while i < _age.size():
		_age[i] += delta
		if _level(i) <= 0.0 or not is_instance_valid(_vortex[i]):
			_vortex.remove_at(i)
			_at.remove_at(i)
			_radius.remove_at(i)
			_age.remove_at(i)
			_hold.remove_at(i)
			_rise.remove_at(i)
			_color.remove_at(i)
			continue
		i += 1
	if _multimesh.is_valid():
		_draw()


func _draw() -> void:
	# Flashes on one vortex at once (a group coming out in one tick) read as one flash: together no brighter than its brightest.
	var total: Dictionary = {}  # vortex id -> the sum of its flashes' levels
	var peak: Dictionary = {}  # and the brightest
	for k: int in _age.size():
		var id: int = _vortex[k].get_instance_id()
		total[id] = float(total.get(id, 0.0)) + _level(k)
		peak[id] = maxf(float(peak.get(id, 0.0)), _level(k))
	for k: int in _age.size():
		var level: float = _level(k)
		var id: int = _vortex[k].get_instance_id()
		var share: float = float(peak[id]) / maxf(float(total[id]), 1e-4)
		var size: float = _radius[k] * maxf(sqrt(level), 1e-3)
		RenderingServer.multimesh_instance_set_transform(_multimesh, k,
				Transform3D(Basis.from_scale(Vector3.ONE * size), _vortex[k].true_frame() * _at[k]))
		var c: Color = _color[k]
		c.a = level * share
		RenderingServer.multimesh_instance_set_color(_multimesh, k, c)
	RenderingServer.multimesh_set_visible_instances(_multimesh, _age.size())
	if _age.is_empty() == _visible:
		_visible = not _age.is_empty()
		RenderingServer.instance_set_visible(_instance, _visible)


# The `k`-th flash's level now.
func _level(k: int) -> float:
	return VortexTransit.flash_level(_age[k], _hold[k], _rise[k])


## Makes what draws them, in `scenario`.
func build(scenario: RID) -> void:
	_mesh = QuadMesh.new()
	_mesh.size = Vector2(2.0, 2.0)
	_material = ShaderMaterial.new()
	_material.shader = SHADER
	_material.set_shader_parameter(&"tint", Vector3(3.0, 3.0, 3.0))
	_material.set_shader_parameter(&"lift", 0.0)
	_material.render_priority = 1  # after the funnels it sits in (all flashes share one far-reaching box, so sorting cannot tell)
	_multimesh = RenderingServer.multimesh_create()
	RenderingServer.multimesh_allocate_data(_multimesh, MOST, RenderingServer.MULTIMESH_TRANSFORM_3D, true)
	RenderingServer.multimesh_set_mesh(_multimesh, _mesh.get_rid())
	RenderingServer.multimesh_set_visible_instances(_multimesh, 0)
	# Flashes are placed in global coordinates every tick, so the instance sits at the identity.
	_instance = RenderingServer.instance_create2(_multimesh, scenario)
	RenderingServer.instance_geometry_set_material_override(_instance, _material.get_rid())
	RenderingServer.instance_geometry_set_cast_shadows_setting(_instance, RenderingServer.SHADOW_CASTING_SETTING_OFF)
	RenderingServer.instance_set_custom_aabb(_instance, AABB(-Vector3.ONE * 1.0e6, Vector3.ONE * 2.0e6))  # anywhere in play
	RenderingServer.instance_set_visible(_instance, false)


## Frees it.
func free_drawn() -> void:
	for rid: RID in [_instance, _multimesh]:
		if rid.is_valid():
			RenderingServer.free_rid(rid)
	_instance = RID()
	_multimesh = RID()
