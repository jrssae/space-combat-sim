class_name BenchRecords
extends RefCounted
## What a bench run records besides the probe (`BenchRunner` holds one): the engine's own physics time a tick in the warm-up and
## the window, its worst tick each second, and with a window what the GPU drew each frame; and the report's sums of them.

## Ticks per block of a paired probe run.
const BLOCK_TICKS: int = 30

var _engine_worst := PackedFloat64Array()
var _warmup_engine := PackedFloat64Array()  # the engine's physics time of each warm-up tick after the load's, us
var _window_engine := PackedFloat64Array()  # and of each measured tick
var _render_frames: Array[PackedFloat64Array] = []  # with a window: what each frame drew (`render_phases`)


## Starts every series over for a new run.
func reset() -> void:
	_engine_worst = PackedFloat64Array()
	_warmup_engine = PackedFloat64Array()
	_window_engine = PackedFloat64Array()
	_render_frames.clear()


## The engine's physics time of this tick, into the warm-up's series or the window's.
func note_engine(in_warmup: bool) -> void:
	var engine_us: float = Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1e6
	(_warmup_engine if in_warmup else _window_engine).append(engine_us)


## The engine's physics time of this tick as a second's worst.
func note_worst() -> void:
	_engine_worst.append(Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1e6)


## One frame's row for `render_phases`.
func note_frame(row: PackedFloat64Array) -> void:
	_render_frames.append(row)


## What the GPU drew in each part of the run, the window from `window_s` (`render_phases`).
func render(window_s: float) -> Dictionary:
	return render_phases(_render_frames, window_s)


## The engine's own physics time a tick, us, in the warm-up (with arrivals, while the ships come in) and in the measured window:
## the same measure for a run that arrives and one that is placed.
func engine_ticks() -> Dictionary:
	return {"warmup_ticks": _warmup_engine.size(), "warmup_median_us": PerfStats.median(_warmup_engine),
			"warmup_p99_us": PerfStats.percentile(_warmup_engine, 0.99), "warmup_max_us": PerfStats.max_value(_warmup_engine),
			"window_ticks": _window_engine.size(), "window_median_us": PerfStats.median(_window_engine),
			"window_p99_us": PerfStats.percentile(_window_engine, 0.99)}


## What the GPU drew in each part of a run with a window (the fps test): `frames` holds one row a frame, (sim s, GPU ms, frame
## ms, draw calls, VRAM MB, points open). The parts: the first wave's points forming (flash and growth), the points open, the
## measured window from `window_s`. Empty without frames.
static func render_phases(frames: Array[PackedFloat64Array], window_s: float) -> Dictionary:
	if frames.is_empty():
		return {}
	var forming_s: float = VortexTiming.point_forming_s()
	var open_s: float = VortexTiming.for_point().close_from_s
	var bounds: Dictionary = {"forming": Vector2(0.0, forming_s), "open": Vector2(forming_s, open_s), "window": Vector2(window_s, INF)}
	var out: Dictionary = {}
	for part: String in bounds:
		var span: Vector2 = bounds[part]
		var gpu := PackedFloat64Array()
		var frame := PackedFloat64Array()
		var calls := PackedFloat64Array()
		var vram: float = 0.0
		var points: float = 0.0
		for row: PackedFloat64Array in frames:
			if row[0] < span.x or row[0] >= span.y:
				continue
			gpu.append(row[1])
			frame.append(row[2])
			calls.append(row[3])
			vram = maxf(vram, row[4])
			points = maxf(points, row[5])
		if gpu.is_empty():
			continue
		out[part] = {"frames": gpu.size(), "gpu_ms_median": PerfStats.median(gpu), "gpu_ms_p95": PerfStats.percentile(gpu, 0.95),
				"gpu_ms_max": PerfStats.max_value(gpu), "frame_ms_median": PerfStats.median(frame),
				"fps": 1000.0 / maxf(PerfStats.mean(frame), 1e-3), "draw_calls_median": PerfStats.median(calls),
				"draw_calls_max": PerfStats.max_value(calls), "vram_mb_max": vram, "points_open_max": int(points)}
	return out


## The mix for summary.json: the area as a plain list.
static func json_mix(m: Dictionary) -> Dictionary:
	var out: Dictionary = m.duplicate()
	if out.has("area_m"):
		var area: Vector3 = out["area_m"]
		out["area_m"] = [area.x, area.y, area.z]
	return out


## The engine's own worst tick of each second against the probe's, as a check that the probe's window misses nothing.
func engine_check(ticks: PackedInt64Array, tps: int) -> Dictionary:
	var probe_worst := PackedFloat64Array()
	for start: int in range(0, ticks.size() - tps + 1, tps):
		var worst: int = 0
		for i: int in range(start, start + tps):
			worst = maxi(worst, ticks[i])
		probe_worst.append(float(worst))
	return {"engine_worst_us": PerfStats.median(_engine_worst), "probe_worst_us": PerfStats.median(probe_worst),
			"seconds": _engine_worst.size()}


## Tick medians of the blocks with the stage timers on and off, and the paired difference (on minus off).
func probe_cost(ticks: PackedInt64Array) -> Dictionary:
	var on := PackedFloat64Array()
	var off := PackedFloat64Array()
	var blocks: int = ticks.size() / BLOCK_TICKS
	if blocks % 2 == 0:
		blocks -= 1  # end on an on block
	for b: int in blocks:
		var block := PackedFloat64Array()
		for i: int in range(b * BLOCK_TICKS, (b + 1) * BLOCK_TICKS):
			block.append(float(ticks[i]))
		(on if b % 2 == 0 else off).append(PerfStats.median(block))
	var all := PackedFloat64Array()
	for us: int in ticks:
		all.append(float(us))
	return {"on_blocks": on.size(), "off_blocks": off.size(), "paired_us": PerfStats.paired_difference(on, off),
			"on_median_us": PerfStats.median(on), "off_median_us": PerfStats.median(off), "tick_median_us": PerfStats.median(all)}
