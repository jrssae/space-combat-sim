class_name WeldArc
extends Node3D
## What the welder looks and sounds like, on the ship that carries it: a small flame at the tool, and while it works on a hull an arc
## across to it, a glare and a light there, and drops of glowing metal off it. Visual time only.

const SOUND: StringName = &"weld_arc"
const GLARE_M: float = 2.6
const FAR_CULL_M: float = 60.0
const FLAME_M: float = 0.9
const SPATTER_S: float = 0.09
const LIGHT_M: float = 16.0
const LIGHT_ENERGY: float = 9.0
const LIGHT_COLOR := Color(0.62, 0.8, 1.0)
## The light sits so far off the hull that it washes over some of it, m.
const LIGHT_OFF_M: float = 1.0
## The arc's strip bulges so far past the line between the two points.
const MARGIN_M: float = 0.5

## The glare is no smaller than this share of the way to the eye, so a welder far off still shows as a spark; 0: its own size.
var far_share: float = 0.0:
	set(value):
		far_share = value
		((_glare.mesh as QuadMesh).material as ShaderMaterial).set_shader_parameter(&"far_share", value)
		_glare.extra_cull_margin = FAR_CULL_M if value > 0.0 else 0.0
var fx: FxPool = null
var audio: AudioDirector = null
## Whose it is: the player's own tender's plays on her ship's bus.
var bus: StringName = AudioBuses.WORLD

var _tool: Vector3 = Vector3.ZERO
var _on: bool = false
var _piece: Node3D = null
var _point: Vector3 = Vector3.ZERO
var _burned_s: float = 0.0
var _spatter_in_s: float = 0.0
var _arc: MeshInstance3D = null
var _glare: MeshInstance3D = null
var _flame: MeshInstance3D = null
var _light := LightEmitter.new("welder", LightEmitter.PRIORITY_PLAYER_OWN, LIGHT_COLOR, 0.0, LIGHT_M, 1.3)
var _voice: AudioStreamPlayer3D = null


func _init() -> void:
	name = "WeldArc"
	_arc = _quad("Arc", preload("res://assets/shaders/weld_arc.gdshader"))
	_glare = _quad("Glare", preload("res://assets/shaders/weld_glow.gdshader"))
	_flame = _quad("Flame", preload("res://assets/shaders/weld_glow.gdshader"))
	_glare.scale = Vector3.ONE * GLARE_M
	_flame.scale = Vector3.ONE * FLAME_M


## Hidden, for the shader warm-up to find before any welder burned.
static func stand_in() -> WeldArc:
	var out := WeldArc.new()
	out.name = "WeldArcWarmup"
	out.visible = false
	out.set_process(false)
	return out


## Puts it on `ship`, its tool at `tool` (body frame).
func reparent_to(ship: Node3D, tool: Vector3) -> void:
	if get_parent() != null:
		get_parent().remove_child(self)
	_tool = tool
	ship.add_child(self)
	transform = Transform3D.IDENTITY
	_flame.position = tool


## Burning or not, on the place `work` has under the tool (null: in the open).
func burn(on: bool, work: WeldWork) -> void:
	_piece = work.piece if on and work != null else null
	_point = work.point if _piece != null else Vector3.ZERO
	if on != _on:
		_on = on
		_spatter_in_s = 0.0
		set_process(true)


func is_burning() -> bool:
	return _on


## Where it strikes the hull, World frame; null while it strikes none.
func strikes_at() -> Variant:
	return _piece.get_global_transform_interpolated() * _point if _piece != null and is_instance_valid(_piece) and _piece.is_inside_tree() else null


func _process(delta: float) -> void:
	visible = _on
	_sound()
	if not _on:
		_light.energy = 0.0
		set_process(false)
		return
	_burned_s += delta
	var own: Transform3D = get_global_transform_interpolated()
	var struck: Variant = strikes_at()
	_arc.visible = struck != null
	_glare.visible = struck != null
	for part: MeshInstance3D in [_arc, _glare, _flame]:
		((part.mesh as QuadMesh).material as ShaderMaterial).set_shader_parameter(&"burned_s", _burned_s)
	var tool_at: Vector3 = own * _tool
	var lit: Vector3 = tool_at
	if struck != null:
		var local: Vector3 = own.affine_inverse() * (struck as Vector3)
		_glare.position = local
		var strip := (_arc.mesh as QuadMesh).material as ShaderMaterial
		strip.set_shader_parameter(&"from", _tool)
		strip.set_shader_parameter(&"to", local)
		_arc.custom_aabb = AABB(_tool, Vector3.ZERO).expand(local).grow(MARGIN_M)
		var off: Vector3 = tool_at - (struck as Vector3)
		var away: Vector3 = off.normalized() if off.length() > 0.05 else own.basis.z.normalized()
		lit = (struck as Vector3) + away * minf(LIGHT_OFF_M, maxf(off.length(), 0.3))
		_spatter_in_s -= delta
		if _spatter_in_s <= 0.0 and fx != null:
			_spatter_in_s = SPATTER_S
			fx.burst(FxSpecs.WELD, struck, away, _piece.get(&"linear_velocity") if _piece is RigidBody3D else Vector3.ZERO)
	_light.position = lit
	var flicker: float = 0.6 + 0.4 * absf(sin(_burned_s * 91.0) * sin(_burned_s * 47.0))
	_light.energy = LIGHT_ENERGY * flicker * (1.0 if struck != null else 0.25)
	var rig: LightRig = LightRig.of(self)
	if rig != null:
		rig.add_emitter(_light)


func _exit_tree() -> void:
	_light.energy = 0.0
	if _voice != null:
		_voice.stop()
		_voice.stream = null
	var rig: LightRig = LightRig.of(self)
	if rig != null:
		rig.remove_emitter(_light)


func _sound() -> void:
	if _voice == null:
		if audio == null or not _on or audio.loop_of(SOUND) == null:
			return
		_voice = SoundReach.voice(self, "WelderVoice", bus)
	_voice.position = _tool
	if _voice.stream == null and audio != null:
		_voice.stream = audio.loop_of(SOUND)
	var at: Vector3 = _voice.global_position
	SoundReach.set_level(_voice, SoundMix.level_db(SOUND) + (0.0 if _piece != null else -8.0), audio.ear.distance_to(at) if audio != null else 0.0,
			audio.ear.camera_distance_to(at) if audio != null else 0.0, SoundMix.UNIT_SIZE_M[&"weld"])
	if _on != _voice.playing:
		if _on:
			_voice.play()
		else:
			_voice.stop()


func _quad(label: String, shader: Shader) -> MeshInstance3D:
	var out := MeshInstance3D.new()
	out.name = label
	var quad := QuadMesh.new()
	quad.material = ShaderMaterial.new()
	(quad.material as ShaderMaterial).shader = shader
	out.mesh = quad
	out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(out)
	return out
