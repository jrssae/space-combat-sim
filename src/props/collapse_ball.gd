class_name CollapseBall
extends MeshInstance3D
## The ball of energy a battlecrab fires into a jump point, as it is drawn: a blue-white, spiky glow and the light it casts. Its owner
## places it every physics tick (`show_at`); it moves with the World's rebases like any object in it.

const SHADER: Shader = preload("res://src/props/collapse_ball.gdshader")
const LIGHT_COLOR := Color(0.62, 0.7, 1.0)
const LIGHT_ENERGY: float = 9.0
## The light's reach, ball radii.
const LIGHT_REACH: float = 40.0
## The quad's half width, ball radii: the core fills `core_at` of it.
const QUAD_RADII: float = 5.0

static var _quad: QuadMesh = null
static var _material: ShaderMaterial = null

var emitter: LightEmitter = LightEmitter.new("collapse ball", LightEmitter.PRIORITY_EXPLOSION, LIGHT_COLOR)
var radius_m: float = 15.0
var _rig: LightRig = null
var _seconds: float = 0.0
var _placed: bool = false


func _init(p_radius_m: float) -> void:
	radius_m = p_radius_m
	add_to_group(WorldFrame.SHIFTABLE_GROUP)
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	if _quad == null:
		_quad = QuadMesh.new()
		_quad.size = Vector2(2.0, 2.0)
		_material = ShaderMaterial.new()
		_material.shader = SHADER
	mesh = _quad
	material_override = _material
	custom_aabb = AABB(-Vector3.ONE, 2.0 * Vector3.ONE)


func _ready() -> void:
	_rig = LightRig.of(self)
	emitter.anchor = self
	emitter.omni_range = LIGHT_REACH * radius_m
	if _rig != null:
		_rig.add_emitter(emitter)


func _exit_tree() -> void:
	if is_instance_valid(_rig):
		_rig.remove_emitter(emitter)


## Puts it at `at` (World), `size` (0 to 1) of its full size and `level` (0 to 1) as bright.
func show_at(at: Vector3, size: float, level: float, delta: float) -> void:
	_seconds += delta
	transform = Transform3D(Basis.from_scale(Vector3.ONE * maxf(size, 0.01) * QUAD_RADII * radius_m), at)
	set_instance_shader_parameter(&"level", level)
	set_instance_shader_parameter(&"seconds", _seconds)
	emitter.energy = LIGHT_ENERGY * size * level
	if not _placed:
		_placed = true
		reset_physics_interpolation()
