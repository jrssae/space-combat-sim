class_name VortexDrawing
extends RefCounted
## Puts a jump vortex's meshes, flash and light on its opening's current age (`JumpVortex.update_visuals_for`), and remembers what the funnel was
## last told: its detail, its veil and how its mouth unfolds are sent only when they change.

## Whether the funnel draws its coarse mesh now.
var coarse: bool = false

var _lod_a: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0)
var _lod_b: Vector4 = Vector4(-1.0, -1.0, -1.0, -1.0)
var _mouth_pinned: bool = false
var _veil: float = 0.0


## Draws `v` for a camera at `camera_position` with `px_per_unit`; `throat` is the open eye's share of the mouth, `closing_flash` the material of
## the flash it closes on.
func draw(v: JumpVortex, camera_position: Vector3, px_per_unit: float, throat: float, closing_flash: ShaderMaterial) -> void:
	var fit: VortexFit = v.fit
	var funnel: MeshInstance3D = v.funnel
	var grown: float = v.timing.growth(v.age_s)
	funnel.visible = grown > 0.0
	var now: VortexShape = v.shape()
	var depth_m: float = now.depth_m
	# Its eye is a share of what has unfolded, the full eye once open.
	var eye: float = lerpf(v.eye_share * now.shown, throat, smoothstep(0.5, 1.0, grown))
	funnel.scale = Vector3(fit.mouth_half_width_m, fit.mouth_radius_m, depth_m)
	var xform: Transform3D = v.global_transform if v.is_inside_tree() else v.transform
	var axis: Vector3 = xform.basis.z.normalized()
	# Seen from its base: a camera inside the funnel, following a ship down it, looks at the base from in front.
	var from_base: Vector3 = camera_position - xform * Vector3(0.0, 0.0, depth_m)
	var facing: float = (from_base + axis * 1e-3).normalized().dot(axis)
	# The base glows from the side and behind, and fades to black looking down the funnel from in front.
	funnel.set_instance_shader_parameter(&"vortex_state", Vector4(now.shown, smoothstep(-0.45, -0.05, facing), SimClock.now(), eye))
	# A camera deep down the funnel sees its walls lit to the base rather than the dark throat filling the picture.
	var cam_local: Vector3 = xform.affine_inverse() * camera_position
	var inside: float = 1.0 - smoothstep(0.8, 1.0, Vector2(cam_local.x / fit.mouth_half_width_m, cam_local.y / fit.mouth_radius_m).length())
	funnel.set_instance_shader_parameter(&"vortex_near", smoothstep(0.45, 0.85, cam_local.z / maxf(now.full_m, 1.0)) * inside)
	_tell_funnel(v, now.opening)
	if px_per_unit > 0.0:
		var scale_m: float = maxf(fit.mouth_half_width_m, fit.mouth_radius_m) * xform.basis.y.length()
		v.radius_px = VortexLod.projected_radius_px(scale_m, camera_position.distance_to(xform.origin), px_per_unit)
	else:
		v.radius_px = VortexLod.MAX_PX
	_set_detail(v)
	_draw_flash(v, now, grown, xform, cam_local, closing_flash)
	v.ruin.draw(v)


# The veil and the unfolding mouth.
func _tell_funnel(v: JumpVortex, opening: bool) -> void:
	if v.veil != _veil:
		_veil = v.veil
		v.funnel.set_instance_shader_parameter(&"vortex_veil",
				Vector2(lerpf(1.0, JumpPassageRules.BEHIND_ALPHA, _veil), lerpf(1.0, JumpPassageRules.RIM_ALPHA, _veil)))
	if opening != _mouth_pinned:
		_mouth_pinned = opening
		v.funnel.set_instance_shader_parameter(&"vortex_mouth", 1.0 if opening else 0.0)


# It opens on the starburst and closes on its opener's round flash; the light follows them.
func _draw_flash(v: JumpVortex, now: VortexShape, grown: float, xform: Transform3D, cam_local: Vector3, closing_flash: ShaderMaterial) -> void:
	var level: float = v.timing.flash(v.age_s)
	var shown_material: ShaderMaterial = VortexParts.burst_material() if now.opening else closing_flash
	if v.flash_quad.material_override != shown_material:
		v.flash_quad.material_override = shown_material
	v.flash_quad.visible = level > 0.0
	if now.opening:
		v.burst.draw(v, level, now.depth_m, cam_local)
	else:
		v.burst.clear_walls(v.funnel)
		v.flash_quad.position = Vector3(0.0, 0.0, now.depth_m)
		v.flash_quad.scale = Vector3.ONE * v.fit.mouth_radius_m * v.flash_size * maxf(level, 1e-3)
		v.flash_quad.set_instance_shader_parameter(&"level", level)
	v.emitter.energy = JumpVortex.LIGHT_PEAK_ENERGY * maxf(level * (0.5 if now.opening else 1.0), grown * 0.5)
	# The closing flash's lens flare, when it is large enough on screen to earn one; the brightest flash in view gets it. The
	# opening starburst has none: its own haze is its glow. Nor has a burst.
	if not now.opening and level > 0.0 and v.is_inside_tree() and v.timing.ruin(v.age_s) == 0.0:
		var near: float = FlashFlare.by_size(v.radius_px, JumpVortex.FLARE_FROM_PX, JumpVortex.FLARE_FULL_PX)
		if near > 0.0:
			FlashFlare.offer(xform * v.flash_quad.position, v.centre_colour, v.flare_level * level * near)


# Hands the funnel its layers' weights and mesh, only when they change.
func _set_detail(v: JumpVortex) -> void:
	var w: PackedFloat32Array = v.detail()
	v.lod_level = VortexLod.level(v.radius_px) if v.forced_level < 0 else v.forced_level
	var a := Vector4(w[0], w[1], w[2], w[3])
	var b := Vector4(w[4], w[5], 0.0, 0.0)
	if a != _lod_a:
		_lod_a = a
		v.funnel.set_instance_shader_parameter(&"vortex_lod_a", a)
	if b != _lod_b:
		_lod_b = b
		v.funnel.set_instance_shader_parameter(&"vortex_lod_b", b)
	var is_coarse: bool = VortexLod.coarse_mesh(v.radius_px, coarse) and v.forced_level < 0
	if is_coarse != coarse:
		coarse = is_coarse
		v.funnel.mesh = VortexParts.coarse_funnel_mesh() if coarse else VortexParts.funnel_mesh()
