extends Node
## T22 copy of T19's probe, frame times from the wall clock (Godot clamps `delta` at the catch-up cap, so a saturated
## battle read 50.00 ms every frame). T19 scratch-only probe (never committed): load time, frame times, hitches and memory of one run, written as JSON.
## Env: T19_OUT (json path; probe idle without it), T19_SETTLE (s after the flight starts), T19_WINDOW (s measured).

var _out: String = OS.get_environment("T19_OUT")
var _settle_s: float = float(OS.get_environment("T19_SETTLE")) if OS.has_environment("T19_SETTLE") else 20.0
var _window_s: float = float(OS.get_environment("T19_WINDOW")) if OS.has_environment("T19_WINDOW") else 12.0
var _t_loading_ms: int = -1
var _t_flight_ms: int = -1
var _t_first_frame_ms: int = -1
var _flight_frames: int = 0
var _hitches_settle: int = 0
var _worst_settle_ms: float = 0.0
var _deltas: PackedFloat64Array = []
var _gpu: PackedFloat64Array = []
var _cpu: PackedFloat64Array = []
var _window_start_ms: int = -1
var _done: bool = false
var _last_us: int = 0
var _physics0: int = 0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if _out.is_empty():
		set_process(false)
		return
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)


func _process(delta: float) -> void:
	var now: int = Time.get_ticks_msec()
	var game: Node = get_node_or_null(^"/root/Game")
	var state: int = int(game.flow.state) if game != null else -1
	if _t_loading_ms < 0 and state == 1:
		_t_loading_ms = now
	if _t_flight_ms < 0:
		if state != 2:
			return
		_t_flight_ms = now
		return
	if _t_first_frame_ms < 0:
		_t_first_frame_ms = now
	_flight_frames += 1
	var now_us: int = Time.get_ticks_usec()
	var ms: float = (now_us - _last_us) / 1000.0 if _last_us > 0 else delta * 1000.0
	_last_us = now_us
	var since: float = (now - _t_flight_ms) / 1000.0
	if since < _settle_s:
		if _flight_frames > 2:
			if ms > 33.4:
				_hitches_settle += 1
			_worst_settle_ms = maxf(_worst_settle_ms, ms)
		return
	if _window_start_ms < 0:
		_window_start_ms = now
		_physics0 = Engine.get_physics_frames()
		return
	_deltas.append(ms)
	var vp: RID = get_viewport().get_viewport_rid()
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp))
	if (now - _window_start_ms) / 1000.0 >= _window_s and not _done:
		_done = true
		_write()
		get_tree().quit(0)


## A run the bench ends (it quits on its own) still writes what the window saw.
func _exit_tree() -> void:
	if not _done and not _deltas.is_empty():
		_done = true
		_write()


func _write() -> void:
	var sorted: PackedFloat64Array = _deltas.duplicate()
	sorted.sort()
	var total_ms: float = 0.0
	var hitches: int = 0
	for d in _deltas:
		total_ms += d
		if d > 33.4:
			hitches += 1
	var gsorted: PackedFloat64Array = _gpu.duplicate()
	gsorted.sort()
	var streamed_mb: float = -1.0
	if Engine.get_version_info().minor >= 8:
		streamed_mb = Performance.get_monitor(59) / 1048576.0  # RENDER_STREAMING_TEXTURE_MEM_USED, 4.8 only
	var result: Dictionary = {
		"version": Engine.get_version_info().string,
		"streaming": bool(ProjectSettings.get_setting("rendering/textures/streaming/enabled", false)),
		"load_ms": _t_flight_ms - _t_loading_ms if _t_loading_ms >= 0 else -1,
		"start_to_flight_ms": _t_first_frame_ms,
		"hitches_settle": _hitches_settle,
		"worst_settle_ms": _worst_settle_ms,
		"frames": _deltas.size(),
		"fps": _deltas.size() / (total_ms / 1000.0),
		"tps": (Engine.get_physics_frames() - _physics0) / (total_ms / 1000.0),
		"ms_med": _pct(sorted, 0.5), "ms_p95": _pct(sorted, 0.95), "ms_p99": _pct(sorted, 0.99), "ms_max": sorted[-1],
		"hitches": hitches,
		"gpu_ms_med": _pct(gsorted, 0.5),
		"draw_calls": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		"vram_mb": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0,
		"tex_mb": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0,
		"buf_mb": RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0,
		"streamed_mb": streamed_mb,
		"static_mb": OS.get_static_memory_usage() / 1048576.0,
	}
	var f := FileAccess.open(_out, FileAccess.WRITE)
	f.store_string(JSON.stringify(result, "  "))
	f.close()
	print("T19PROBE ", JSON.stringify(result))


func _pct(sorted: PackedFloat64Array, p: float) -> float:
	if sorted.is_empty():
		return -1.0
	return sorted[mini(int(p * sorted.size()), sorted.size() - 1)]
