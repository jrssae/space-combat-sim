class_name PixelWatchEffect
extends CompositorEffect
## Looks through the picture at one place in the frame for pixels that are no number, infinite or brighter than a limit
## (`pixel_watch.glsl`), which the glow turns into a white ball with a black middle. A diagnostic: `PixelWatch` puts one after each
## pass while it runs; it is never in the shipped scene.
##
## Needs a RenderingDevice: with none (headless runs) it finds nothing.

const SHADER_PATH: String = "res://src/rendering/pixel_watch.glsl"
const WORKGROUP: int = 16
## How many pixels a frame are noted with their place.
const ROOM: int = 16
const HEAD_BYTES: int = 16
const NOTE_BYTES: int = 32
const KINDS: Array[String] = ["", "nan", "inf", "bright"]

## Which pass this one looks at the result of.
var stage: StringName = &""
## Called on the main thread with each frame's finding: `stage`, `frame`, `broken`, `bright`, `brightest`, `size` and `pixels`
## (`at`, `depth`, `kind`, `color`).
var on_found: Callable = Callable()
## A pixel brighter than this is noted too.
var limit: float = 1000.0

var _rd: RenderingDevice
var _shader: RID
var _pipeline: RID
var _sampler: RID


func _init(p_stage: StringName = &"", callback_type: int = CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT) -> void:
	stage = p_stage
	effect_callback_type = callback_type
	access_resolved_color = true
	access_resolved_depth = true
	RenderingServer.call_on_render_thread(_init_render)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE and _rd != null:
		for rid: RID in [_pipeline, _shader, _sampler]:
			if rid.is_valid():
				_rd.free_rid(rid)


func _render_callback(callback_type: int, render_data: RenderData) -> void:
	if _rd == null or not _pipeline.is_valid() or callback_type != effect_callback_type or not on_found.is_valid():
		return
	var buffers := render_data.get_render_scene_buffers() as RenderSceneBuffersRD
	if buffers == null:
		return
	var size: Vector2i = buffers.get_internal_size()
	var empty := PackedByteArray()
	empty.resize(HEAD_BYTES + ROOM * NOTE_BYTES)
	var found: RID = _rd.storage_buffer_create(empty.size(), empty)
	var uniform_set: RID = _rd.uniform_set_create([
		ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 0, [_sampler, buffers.get_color_layer(0)]),
		ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_SAMPLER_WITH_TEXTURE, 1, [_sampler, buffers.get_depth_layer(0)]),
		ComputeUniform.make(RenderingDevice.UNIFORM_TYPE_STORAGE_BUFFER, 2, [found]),
	], _shader, 0)
	var params := PackedByteArray()
	params.resize(16)
	params.encode_s32(0, size.x)
	params.encode_s32(4, size.y)
	params.encode_float(8, limit)
	params.encode_u32(12, ROOM)
	var list: int = _rd.compute_list_begin()
	_rd.compute_list_bind_compute_pipeline(list, _pipeline)
	_rd.compute_list_bind_uniform_set(list, uniform_set, 0)
	_rd.compute_list_set_push_constant(list, params, params.size())
	_rd.compute_list_dispatch(list, ceili(float(size.x) / WORKGROUP), ceili(float(size.y) / WORKGROUP), 1)
	_rd.compute_list_end()
	var frame: int = Engine.get_frames_drawn()
	# Read a few frames later, so the watch does not hold the frame up.
	_rd.buffer_get_data_async(found, func(data: PackedByteArray) -> void: _read.call_deferred(data, frame, size))
	_rd.free_rid(uniform_set)
	_rd.free_rid(found)


func _read(data: PackedByteArray, frame: int, size: Vector2i) -> void:
	if on_found.is_valid():
		on_found.call(finding(stage, frame, size, data))


## What the shader's buffer says.
static func finding(p_stage: StringName, frame: int, size: Vector2i, data: PackedByteArray) -> Dictionary:
	var pixels: Array[Dictionary] = []
	for i: int in mini(data.decode_u32(12), ROOM):
		var at: int = HEAD_BYTES + i * NOTE_BYTES
		pixels.append({"at": Vector2i(int(data.decode_float(at)), int(data.decode_float(at + 4))), "depth": data.decode_float(at + 8),
				"kind": KINDS[clampi(int(data.decode_float(at + 12)), 0, KINDS.size() - 1)],
				"color": Vector3(data.decode_float(at + 16), data.decode_float(at + 20), data.decode_float(at + 24))})
	return {"stage": p_stage, "frame": frame, "size": size, "broken": data.decode_u32(0), "bright": data.decode_u32(4),
			"brightest": data.decode_float(8), "pixels": pixels}


func _init_render() -> void:
	_rd = RenderingServer.get_rendering_device()
	if _rd == null:
		return
	_shader = RuntimeShader.compile(_rd, SHADER_PATH)
	if not _shader.is_valid():
		return
	_pipeline = _rd.compute_pipeline_create(_shader)
	var sampler_state := RDSamplerState.new()
	sampler_state.min_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	sampler_state.mag_filter = RenderingDevice.SAMPLER_FILTER_NEAREST
	_sampler = _rd.sampler_create(sampler_state)
