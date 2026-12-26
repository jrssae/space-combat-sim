class_name SparkleGuardEffect
extends CompositorEffect
## Takes the sparkles off distant hulls (`settings.sparkle_guard`, `sparkle_guard.glsl`): a highlight on an edge thinner than a pixel
## comes and goes as the ship moves, so a hull pixel is held to the second brightest of its neighbors and the light it loses is spread
## around it. It runs between the sky and the transparent things, so bolts, lamps, drive flames and stars keep their light.
## `AntiAliasing` switches it and tells it of MSAA.
##
## Needs a RenderingDevice: with none (headless runs) the callback does nothing.

const SHADER_PATH: String = "res://src/rendering/sparkle_guard.glsl"
const SHARE_SHADER_PATH: String = "res://src/rendering/sparkle_guard_share.glsl"
const CONTEXT: StringName = &"sparkle_guard"
const SCRATCH_TEXTURE: StringName = &"scratch"
const WORKGROUP: int = 16
## A pixel this wide on the hull, m, starts to be guarded, and from the second width it is guarded fully: nearer, the hull's details are
## larger than a pixel and do not sparkle.
const GUARD_FROM_M: float = 0.03
const GUARD_FULL_M: float = 0.08

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _share_shader: RID
var _share_pipeline: RID
var _sampler: RID


func _init() -> void:
	access_resolved_color = true
	access_resolved_depth = true
	set_msaa(false)
	RenderingServer.call_on_render_thread(_init_render)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid: RID in [_pipeline, _shader, _share_pipeline, _share_shader, _sampler]:
			if rid.is_valid():
				_rd.free_rid(rid)


## Under MSAA the picture is put together from its samples only after the transparent things, so the guard has to wait for them.
func set_msaa(on: bool) -> void:
	effect_callback_type = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT if on \
			else CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT


func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if _rd == null or not _pipeline.is_valid() or not _share_pipeline.is_valid() or callback_type != effect_callback_type:
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	var scene_data: RenderSceneData = render_data.get_render_scene_data()
	if buffers == null or scene_data == null:
		return
	var size: Vector2i = buffers.get_internal_size()
	if size.x <= 0 or size.y <= 0:
		return
	var groups := Vector2i(ceili(float(size.x) / WORKGROUP), ceili(float(size.y) / WORKGROUP))
	var scratch: RID = _scratch(buffers, size)
	for view: int in buffers.get_view_count():
		var color: RID = buffers.get_color_layer(view)
		var guard_uniforms: Array[RDUniform] = [
			ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_UNIFORM_BUFFER, 0, [scene_data.get_uniform_buffer()]),
			ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_IMAGE, 1, [scratch]),
			ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 2, [_sampler, buffers.get_depth_layer(view)]),
			ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 3, [_sampler, color]),
		]
		_dispatch(_shader, _pipeline, guard_uniforms, groups, PackedFloat32Array([size.x, size.y, GUARD_FROM_M, GUARD_FULL_M]))
		var share_uniforms: Array[RDUniform] = [
			ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_IMAGE, 0, [color]),
			ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_sampler, scratch]),
		]
		_dispatch(_share_shader, _share_pipeline, share_uniforms, groups, PackedFloat32Array([size.x, size.y, 0.0, 0.0]))


func _dispatch(shader: RID, pipeline: RID, uniforms: Array[RDUniform], groups: Vector2i, params: PackedFloat32Array) -> void:
	var list: int = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, pipeline)
	_rd.compute_list_bind_uniform_set(list, UniformSetCacheRD.get_cache(shader, 0, uniforms), 0)
	_rd.compute_list_set_push_constant(list, params.to_byte_array(), params.size() * 4)
	_rd.compute_list_dispatch(list, groups.x, groups.y, 1)
	_rd.compute_list_end()


# The image what each pixel gives away is written to, made again when the frame size changes.
func _scratch(buffers: RenderSceneBuffersRD, size: Vector2i) -> RID:
	if buffers.has_texture(CONTEXT, SCRATCH_TEXTURE):
		var existing: RDTextureFormat = buffers.get_texture_format(CONTEXT, SCRATCH_TEXTURE)
		if Vector2i(existing.width, existing.height) != size:
			buffers.clear_context(CONTEXT)
	if not buffers.has_texture(CONTEXT, SCRATCH_TEXTURE):
		buffers.create_texture(CONTEXT, SCRATCH_TEXTURE, RenderingDevice.DATA_FORMAT_R16G16B16A16_SFLOAT,
				RenderingDevice.TEXTURE_USAGE_SAMPLING_BIT | RenderingDevice.TEXTURE_USAGE_STORAGE_BIT,
				RenderingDevice.TEXTURE_SAMPLES_1, size, 1, 1, true, false)
	return buffers.get_texture(CONTEXT, SCRATCH_TEXTURE)


func _init_render() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	_shader = RuntimeShader.compile(_rd, SHADER_PATH)
	_share_shader = RuntimeShader.compile(_rd, SHARE_SHADER_PATH)
	if not _shader.is_valid() or not _share_shader.is_valid():
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	_share_pipeline = _rd.compute_pipeline_create(_share_shader)
	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_sampler = _rd.sampler_create(sampler_state)
