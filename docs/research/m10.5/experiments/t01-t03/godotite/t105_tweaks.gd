extends Node
## Scratch-only experiment hooks for M10.5-T01..T03 (never committed): render tweaks and a frame-time sampler.

var _samples: PackedFloat32Array = PackedFloat32Array()
var _cpu: PackedFloat32Array = PackedFloat32Array()
var _gpu: PackedFloat32Array = PackedFloat32Array()
var _proc: PackedFloat32Array = PackedFloat32Array()
var _phys: PackedFloat32Array = PackedFloat32Array()
var _measuring_s: float = 0.0
var _quit_after: bool = false
var _tag: String = ""
var _watch_s: float = 0.0
var _w_left: float = 0.0
var _w: Dictionary = {}


func _ready() -> void:
	var reg: ConsoleRegistry = DebugConsole.registry
	reg.register_command(ConsoleCommand.new(&"t105", "scratch experiment hooks: measure <s> [tag] [quit] | shadow <px|0> | splits <n> | lod <px> | info",
			[ConsoleArg.string_required(&"what"), ConsoleArg.string_optional(&"a", ""), ConsoleArg.string_optional(&"b", ""), ConsoleArg.string_optional(&"c", "")]),
			_cmd, self)


func _cmd(args: Dictionary) -> ConsoleResult:
	var what: String = args["what"]
	var a: String = args["a"]
	match what:
		"measure":
			_measuring_s = float(a)
			_tag = args["b"]
			_quit_after = args["c"] == "quit" or args["b"] == "quit"
			_samples.clear(); _cpu.clear(); _gpu.clear(); _proc.clear(); _phys.clear()
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
			return ConsoleResult.line("measuring %s s" % a)
		"shadow":
			var rig := get_tree().get_first_node_in_group(&"light_rig")
			var px := int(a)
			for n in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
				if n.name.to_lower().contains("star") or n.shadow_enabled:
					(n as DirectionalLight3D).shadow_enabled = px > 0
			if px > 0:
				RenderingServer.directional_shadow_atlas_set_size(px, true)
			return ConsoleResult.line("shadow %d (rig %s)" % [px, rig])
		"splits":
			for n in get_tree().root.find_children("*", "DirectionalLight3D", true, false):
				var l := n as DirectionalLight3D
				l.directional_shadow_mode = [0, DirectionalLight3D.SHADOW_ORTHOGONAL, DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS, 0, DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS][int(a)]
			return ConsoleResult.line("splits %s" % a)
		"lod":
			get_viewport().mesh_lod_threshold = float(a)
			return ConsoleResult.line("mesh_lod_threshold %s" % get_viewport().mesh_lod_threshold)
		"watch":
			_watch_s = float(a)
			_w_left = _watch_s
			_w = {}
			RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
			return ConsoleResult.line("watching every %s s" % a)
		"info":
			return ConsoleResult.line(_info())
	return ConsoleResult.failure("unknown")


func _info() -> String:
	var lights := get_tree().root.find_children("*", "DirectionalLight3D", true, false)
	var sh := ""
	for n in lights:
		sh += "%s:%s/%d " % [n.name, n.shadow_enabled, n.directional_shadow_mode]
	return "lod=%.2f threads=%s dirlights=%s vp=%s scale=%.2f msaa=%d" % [get_viewport().mesh_lod_threshold,
		ProjectSettings.get_setting("rendering/driver/threads/thread_model"), sh, get_viewport().size,
		get_viewport().scaling_3d_scale, get_viewport().msaa_3d]


func _watch(delta: float) -> void:
	var vp := get_viewport().get_viewport_rid()
	var row := {"ft": delta * 1000.0, "gpu": RenderingServer.viewport_get_measured_render_time_gpu(vp),
		"phys": Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0}
	var fp: Object = FramePasses._instance
	if fp != null and is_instance_valid(fp):
		var cost: Dictionary = fp.get("_cost_us")
		for k in cost:
			row[String(k)] = cost[k] / 1000.0
	for k in row:
		var arr: PackedFloat32Array = _w.get(k, PackedFloat32Array())
		arr.append(row[k])
		_w[k] = arr
	_w_left -= delta
	if _w_left > 0.0:
		return
	_w_left = _watch_s
	var n: int = (_w["ft"] as PackedFloat32Array).size()
	var parts := PackedStringArray(["T105WIN t=%.0f frames=%d fps=%.1f" % [Time.get_ticks_msec() / 1000.0, n, n / _watch_s]])
	for k in _w:
		parts.append("%s=%.2f" % [k, _pct(_w[k], 0.5)])
	parts.append("draws=%d" % RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME))
	print(" ".join(parts))
	_w = {}


func _process(delta: float) -> void:
	if _watch_s > 0.0:
		_watch(delta)
	if _measuring_s <= 0.0:
		return
	_samples.append(delta * 1000.0)
	var vp := get_viewport().get_viewport_rid()
	_cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
	_gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
	_proc.append(Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0)
	_phys.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	_measuring_s -= delta
	if _measuring_s <= 0.0:
		_report()


func _pct(arr: PackedFloat32Array, p: float) -> float:
	var s := arr.duplicate()
	s.sort()
	return s[clampi(int(p * (s.size() - 1)), 0, s.size() - 1)]


func _report() -> void:
	var total := 0.0
	for v in _samples:
		total += v
	var fps := _samples.size() / (total / 1000.0)
	var line := "T105RESULT tag=%s frames=%d fps=%.1f ft_med=%.2f ft_p95=%.2f ft_p99=%.2f rcpu_med=%.2f gpu_med=%.2f gpu_p95=%.2f draws=%d prims=%d objs=%d vmem_mb=%.0f tex_mb=%.0f buf_mb=%.0f phys_ms=%.2f proc_ms=%.2f %s" % [
		_tag, _samples.size(), fps, _pct(_samples, 0.5), _pct(_samples, 0.95), _pct(_samples, 0.99), _pct(_cpu, 0.5), _pct(_gpu, 0.5), _pct(_gpu, 0.95),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_VIDEO_MEM_USED) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TEXTURE_MEM_USED) / 1048576.0,
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_BUFFER_MEM_USED) / 1048576.0,
		_pct(_phys, 0.5), _pct(_proc, 0.5),
		_info()]
	print(line)
	if _quit_after:
		get_tree().quit(0)
