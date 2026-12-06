class_name RenderStatus
extends Node
## What the renderer did last frame, for the console and the measuring scripts (architecture §7.4, §6.4; M4-T31 replaced the old
## renderer's status node with this one).
##
## Main (M1-T15) adds one RenderStatus outside `World`. Console: provider `render`: `renderer` (`forward_plus`, or `headless` when
## there is no display: import, CI, GUT), `fps`, `frame_ms`, `draw_calls`, `triangles`, `vram_mb` (the game's own), `vram_used_gb`,
## `vram_total_gb` and `vram_pct` (the whole card, from the driver; -1 when it gives none: M8-T20), `driver` (`vulkan` or `d3d12`,
## M9-T08), `far_dots` (ships drawn as
## dots, M4-T11), `gpu`, `gpu_ms`, `display` and `window` (M4-T41); `render_scale`, `adaptive`, `adaptive_signal`, `target_ms`,
## `inside_pct` and `scale_changes` (adaptive resolution, M9-T23).

const RENDERER_HEADLESS: StringName = &"headless"
## The card's memory is sampled this far apart at most, about twice a second (D86): a file read is not per-frame work.
const VRAM_INTERVAL_MS: int = 500

## Where the driver's card files live; the tests point it at a fake tree.
var drm_root: String = VramReading.DRM_ROOT
## Times the driver's files were read (tests).
var vram_reads: int = 0

var _vram: VramReading = null
var _vram_at_ms: int = 0


## The rendering method drawing the game, or `headless` when nothing is drawn.
static func renderer() -> StringName:
	if DisplayServer.get_name() == "headless":
		return RENDERER_HEADLESS
	return StringName(RenderingServer.get_current_rendering_method())


## The graphics driver under the rendering method (`vulkan`, `d3d12`), or `headless` when nothing is drawn (M9-T08).
static func driver() -> StringName:
	if DisplayServer.get_name() == "headless":
		return RENDERER_HEADLESS
	return StringName(RenderingServer.get_current_rendering_driver_name())


## The driver project.godot asks for on this OS, or "" when the game configures none.
static func configured_driver() -> String:
	var key: String = RenderDriverReport.setting_key(OS.get_name())
	if key.is_empty():
		return ""
	return String(ProjectSettings.get_setting(key, RenderDriverReport.DEFAULT_DRIVER))


## The display server drawing the window (`wayland`, `x11`, or `headless`): measured runs must say which (M4-T41).
static func display_server() -> StringName:
	return StringName(DisplayServer.get_name())


## The window's size in pixels; zero when headless.
static func window_size() -> Vector2i:
	if DisplayServer.get_name() == "headless":
		return Vector2i.ZERO
	return DisplayServer.window_get_size()


func _ready() -> void:
	print(RenderDriverReport.line(String(renderer()), String(driver())))
	var problem: String = RenderDriverReport.warning(configured_driver(), String(driver()))
	if not problem.is_empty():
		push_warning(problem)
	DebugConsole.registry.register_provider(&"render", ConsoleVars.new({
		&"renderer": {"get": renderer, "doc": "The rendering method: forward_plus, or headless when nothing is drawn"},
		&"driver": {"get": driver, "doc": "The graphics driver: vulkan or d3d12, or headless when nothing is drawn (M9-T08)"},
		&"fps": {"get": func() -> float: return Engine.get_frames_per_second(), "doc": "Frames per second"},
		&"frame_ms": {"get": _frame_ms, "unit": "ms", "doc": "Mean frame time over the last second"},
		&"draw_calls": {"get": func() -> int: return int(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)),
				"doc": "Draw calls in the last frame"},
		&"triangles": {"get": func() -> int: return int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)),
				"doc": "Triangles drawn in the last frame"},
		&"vram_mb": {"get": func() -> float: return Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1e6,
				"unit": "MB", "doc": "Video memory the renderer holds, MB"},
		&"vram_used_gb": {"get": func() -> float: return vram().used_gb(), "unit": "GB",
				"doc": "Video memory in use on the whole card, GB, from the driver; -1 when it reports none (M8-T20)"},
		&"vram_total_gb": {"get": func() -> float: return vram().total_gb(), "unit": "GB",
				"doc": "The card's video memory, GB, from the driver; -1 when it reports none (M8-T20)"},
		&"vram_pct": {"get": func() -> float: return vram().pct(), "unit": "%",
				"doc": "Video memory in use as a percentage of the card; -1 when the driver reports no total (M8-T20)"},
		&"far_dots": {"get": LodSwitcher.far_dot_count, "doc": "Ships in play drawn as far dots, under settings.far_ship_dot_px on screen (M4-T11, M7-T26)"},
		&"gpu": {"get": _gpu_name, "doc": "Video adapter name"},
		&"gpu_ms": {"get": _gpu_ms, "doc": "Last frame's GPU time, ms (0 on the first read: measuring starts then)"},
		&"display": {"get": display_server, "doc": "Display server: wayland, x11 or headless (M4-T41)"},
		&"window": {"get": func() -> String: return "%dx%d" % [window_size().x, window_size().y],
				"doc": "Window size in pixels, 0x0 when headless (M4-T41)"},
		&"render_scale": {"get": func() -> float: return snappedf(get_viewport().scaling_3d_scale, 0.001),
				"doc": "The 3D view's render scale, a share of the window's height (M4-T40, M9-T23)"},
		&"adaptive": {"get": func() -> String: return _upscaler().adaptive_state() if _upscaler() != null else "none",
				"doc": "Adaptive resolution (M9-T23): on, off, or why it is held (fsr2, preset, headless)"},
		&"adaptive_signal": {"get": _adaptive_signal,
				"doc": "What judges adaptive resolution: the GPU's time where the driver reports it, else the frame time (M9-T23)"},
		&"target_ms": {"get": func() -> float: return snappedf(_upscaler().adaptive.target_ms, 0.01) if _upscaler() != null else 0.0,
				"unit": "ms", "doc": "The frame time adaptive resolution holds: the display's, at most 60 Hz's (M9-T23)"},
		&"inside_pct": {"get": func() -> float: return snappedf(_upscaler().adaptive.inside_pct(), 0.1) if _upscaler() != null else 0.0,
				"unit": "%", "doc": "Frames inside target_ms since the scene started, the first frames and stalls left out, on or off (M9-T23)"},
		&"scale_changes": {"get": func() -> int: return _upscaler().adaptive.changes if _upscaler() != null else 0,
				"doc": "Times adaptive resolution changed the scale since the scene started (M9-T23)"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## The card's memory and the game's share, at most `VRAM_INTERVAL_MS` old: the overlay asks ten times a second, the files are
## read twice. Nothing is read while nobody asks.
func vram(now_ms: int = Time.get_ticks_msec()) -> VramReading:
	if _vram == null or now_ms - _vram_at_ms >= VRAM_INTERVAL_MS:
		_vram = VramReading.read(int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)),
				RenderingServer.get_video_adapter_name(), drm_root)
		_vram_at_ms = now_ms
		vram_reads += 1
	return _vram


func _upscaler() -> Upscaler:
	return get_tree().get_first_node_in_group(Upscaler.GROUP) as Upscaler if is_inside_tree() else null


func _adaptive_signal() -> String:
	var upscaler: Upscaler = _upscaler()
	if upscaler == null:
		return "none"
	return "gpu" if upscaler.adaptive.gpu_timed else "frame"


static func _frame_ms() -> float:
	var fps: float = Engine.get_frames_per_second()
	return 1000.0 / fps if fps > 0.0 else 0.0


func _gpu_ms() -> float:
	var viewport: RID = get_viewport().get_viewport_rid()
	RenderingServer.viewport_set_measure_render_time(viewport, true)
	return RenderingServer.viewport_get_measured_render_time_gpu(viewport)


static func _gpu_name() -> String:
	var adapter: String = RenderingServer.get_video_adapter_name()
	return adapter if not adapter.is_empty() else "none"
