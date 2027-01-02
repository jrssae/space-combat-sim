extends Node
## One run of the speed comparison (scripts/fight_speed.sh): the bench's seeded battle in a real window, every frame and every tick
## of its measured part written out as JSON for scripts/fight_speed.py. The part is counted in ticks, not in seconds, so a slow
## version and a fast one are measured over the same stretch of the same fight.
##
## Arguments after `--`: bench="<the bench command>" out=<json path> shot=<png path> exec="<console statements before the bench>"

## The frame's columns, ms but for the last five; `station_fire_left`: the steps left of making Babylon 5's end ready behind the fight.
const FRAME_COLUMNS: Array[String] = ["frame", "gpu", "scripts", "draw_cpu", "draw_calls", "triangles", "memory_mb", "video_mb",
		"station_fire_left"]
## The tick's columns, us: what the calls into the native core took on the main thread, and the brains' job on its own thread.
const TICK_COLUMNS: Array[String] = ["sync", "brains", "scan", "cannons", "bolts", "turrets", "brain_job"]
const FIRST_FRAMES: int = 30
## The main thread's processor time is read this many ticks before the measured part, as reading it takes a moment.
const CPU_LEAD_TICKS: int = 30

var main: Main = null
var options: Dictionary[String, String] = {"bench": "", "out": "", "shot": "", "exec": ""}
var _frames: Array[PackedFloat64Array] = []
var _ticks: Array[PackedFloat64Array] = []
var _seen: int = 0
var _build_us: int = 0
var _build_ms: float = 0.0
var _last_us: int = 0
var _process_us: int = 0
var _draw_us: int = 0
var _drawn_us: int = 0
var _cpu_before: String = ""
var _main_before: String = ""
var _maker: StationDeathDirector = null


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	main.set(&"behind_screen", true)  # loaded as a player's flight is; a version without it takes no notice
	_build_us = Time.get_ticks_usec()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	get_tree().process_frame.connect(_on_frame)
	get_tree().physics_frame.connect(_on_tick)
	RenderingServer.frame_pre_draw.connect(func() -> void: _draw_us = Time.get_ticks_usec())
	RenderingServer.frame_post_draw.connect(func() -> void: _drawn_us = Time.get_ticks_usec())


func _run(line: String) -> void:
	for result: ConsoleResult in DebugConsole.registry.execute_all(line):
		print("[speed] %s: %s" % ["ok" if result.ok else "ERROR", "; ".join(result.lines)])
		if not result.ok:
			get_tree().quit(1)


# The fight starts once the main scene has drawn a while.
func _start() -> void:
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	main.bench.finished.connect(_finish)
	_run("god on; wave stop; camera chase")
	if not options["exec"].is_empty():
		_run(options["exec"])
	_cpu_before = _cpu_times()
	_run(options["bench"])


func _on_frame() -> void:
	var now: int = Time.get_ticks_usec()
	if main.is_node_ready():
		_seen += 1
		if _seen == 1:
			_build_ms = float(now - _build_us) * 1e-3
		if _seen == FIRST_FRAMES:
			_start()
		elif _main_before.is_empty() and main.bench.running and main.bench._tick >= main.bench._warmup_ticks - CPU_LEAD_TICKS:
			_main_before = "%d %s" % [main.bench._tick, _main_thread_times()]
	if main.is_node_ready() and main.bench.probe.recording:
		var viewport: RID = get_viewport().get_viewport_rid()
		_frames.append(PackedFloat64Array([float(now - _last_us) * 1e-3, RenderingServer.viewport_get_measured_render_time_gpu(viewport),
				float(_draw_us - _process_us) * 1e-3, float(_drawn_us - _draw_us) * 1e-3,
				Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
				Performance.get_monitor(Performance.MEMORY_STATIC) / 1048576.0,
				Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0, float(_station_fire_left())]))
	_last_us = now
	_process_us = now


func _station_fire_left() -> int:
	if _maker == null:
		for node: Node in get_tree().root.find_children("*", "StationDeathDirector", true, false):
			_maker = node as StationDeathDirector
	if _maker == null or _maker.breakup == null or _maker.fx == null:
		return 0
	return _maker.breakup.left() + _maker.fx.left()


# The machine's processor times and this process's own, so the report can tell how much everything else was running.
func _cpu_times() -> String:
	var output: Array = []
	OS.execute("sh", ["-c", "head -1 /proc/stat; cat /proc/%d/stat" % OS.get_process_id()], output)
	return String(output[0]) if not output.is_empty() else ""


# The main thread's time on a processor and waiting for one, ns: what it costs whatever else the machine is doing.
func _main_thread_times() -> String:
	var output: Array = []
	OS.execute("sh", ["-c", "cat /proc/%d/task/%d/schedstat" % [OS.get_process_id(), OS.get_process_id()]], output)
	return String(output[0]).strip_edges() if not output.is_empty() else ""


# The core's own clocks of the tick before this one.
func _on_tick() -> void:
	var core: SimCore = SimCore.current()
	if core == null or not main.is_node_ready() or not main.bench.probe.recording:
		return
	var batch: BrainBatch = core.brain_batch()
	_ticks.append(PackedFloat64Array([core.core_sync_us, batch.call_us + batch.join_us if batch != null else 0,
			core.snapshot_us + core.select_us, core.cannon_us, core.bolt_step_us, core.turrets.step_us if core.turrets != null else 0,
			int(core.brain_host().step_us()) if core.brain_host() != null else 0]))


func _finish(summary: Dictionary) -> void:
	var main_after: String = "%d %s" % [main.bench._tick, _main_thread_times()]
	var settings: Dictionary = {}
	for key: StringName in Settings.schema.keys():
		settings[String(key)] = str(Settings.get_value(key))
	var size: Vector2i = get_window().size
	var file := FileAccess.open(options["out"], FileAccess.WRITE)
	file.store_string(JSON.stringify({"frame_columns": FRAME_COLUMNS, "frames": _plain(_frames), "tick_columns": TICK_COLUMNS,
			"ticks": _plain(_ticks), "build_ms": _build_ms, "bench": summary, "size": [size.x, size.y], "gpu": RenderingServer.get_video_adapter_name(),
			"settings": settings, "cpu_before": _cpu_before, "cpu_after": _cpu_times(),
			"main_before": _main_before, "main_after": main_after, "peak_memory_mb": Performance.get_monitor(Performance.MEMORY_STATIC_MAX) / 1048576.0}))
	file.close()
	if not options["shot"].is_empty():
		get_viewport().get_texture().get_image().save_png(options["shot"])
	get_tree().quit()


static func _plain(rows: Array[PackedFloat64Array]) -> Array[Array]:
	var out: Array[Array] = []
	for row: PackedFloat64Array in rows:
		out.append(Array(row))
	return out
