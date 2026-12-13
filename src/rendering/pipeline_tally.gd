class_name PipelineTally
extends RefCounted
## Counts the shader pipelines the renderer compiled and the frame times since play began (M9-T22, AC18): a pipeline compiled
## in play is a hitch the warm-up missed. Pure: `PipelineWatch` feeds it Godot's `PIPELINE_COMPILATIONS_*` monitors each frame.
##
## The first frame after `start` is reported apart (`first_ms`): it carries the scene's own start-up, so the worst frame is
## taken from the frames after it.

## Godot's compile sources, in `Performance.PIPELINE_COMPILATIONS_*` order: canvas, mesh, surface, draw, specialization.
const SOURCES: Array[StringName] = [&"canvas", &"mesh", &"surface", &"draw", &"specialization"]
## A frame over this is a hitch (AC18).
const HITCH_MS: float = 50.0
## Hitches kept for the readout, the longest first.
const HITCHES_KEPT: int = 5

## Frames sampled since `start`.
var frames: int = 0
## The first frame's time, ms; 0 before it.
var first_ms: float = 0.0
## The longest frame after the first, ms, and its number (1 is the frame after the first).
var worst_ms: float = 0.0
var worst_frame: int = -1
## Frames after the first over `HITCH_MS`.
var hitch_count: int = 0

var _base: Dictionary = {}
var _last: Dictionary = {}
var _hitches: Array[Dictionary] = []  # {frame, ms, pipelines}, longest first


## Begins counting from `counts` (source -> Godot's running total), forgetting everything before.
func start(counts: Dictionary) -> void:
	_base = _complete(counts)
	_last = _base.duplicate()
	frames = 0
	first_ms = 0.0
	worst_ms = 0.0
	worst_frame = -1
	hitch_count = 0
	_hitches.clear()


## One frame: the running totals after it and how long it took.
func sample(counts: Dictionary, frame_ms: float) -> void:
	var now: Dictionary = _complete(counts)
	var compiled: int = 0
	for source: StringName in SOURCES:
		compiled += int(now[source]) - int(_last.get(source, now[source]))
	_last = now
	if frames == 0:
		first_ms = frame_ms
		frames = 1
		return
	if frame_ms > worst_ms:
		worst_ms = frame_ms
		worst_frame = frames
	if frame_ms > HITCH_MS:
		hitch_count += 1
		_keep_hitch({"frame": frames, "ms": frame_ms, "pipelines": compiled})
	frames += 1


## Pipelines compiled since `start` from one source.
func compiled(source: StringName) -> int:
	return int(_last.get(source, 0)) - int(_base.get(source, 0))


## Pipelines compiled since `start`, every source.
func total() -> int:
	var sum: int = 0
	for source: StringName in SOURCES:
		sum += compiled(source)
	return sum


## The longest hitches, `frame:ms:+pipelines` each, longest first; "none" without one.
func hitches_text() -> String:
	if _hitches.is_empty():
		return "none"
	var parts := PackedStringArray()
	for hitch: Dictionary in _hitches:
		parts.append("%d:%.0fms:+%d" % [hitch["frame"], hitch["ms"], hitch["pipelines"]])
	return " ".join(parts)


## The running totals as Godot's monitors give them now.
static func read_monitors() -> Dictionary:
	return {
		&"canvas": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_CANVAS)),
		&"mesh": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_MESH)),
		&"surface": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE)),
		&"draw": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW)),
		&"specialization": int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SPECIALIZATION)),
	}


func _keep_hitch(hitch: Dictionary) -> void:
	var at: int = 0
	while at < _hitches.size() and float(_hitches[at]["ms"]) >= float(hitch["ms"]):
		at += 1
	_hitches.insert(at, hitch)
	if _hitches.size() > HITCHES_KEPT:
		_hitches.resize(HITCHES_KEPT)


static func _complete(counts: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for source: StringName in SOURCES:
		out[source] = int(counts.get(source, 0))
	return out
