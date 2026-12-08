class_name AdaptiveScale
extends RefCounted
## The 3D view's render scale that keeps frames inside the display's frame time (M9-T23, Q11): it drops when frames keep
## missing and rises again with headroom, between `MIN_SCALE` and the ceiling the player's upscaler allows. Pure: fed frame times
## (wall clock, ms) and the GPU's time when the driver reports one, it says when the scale changed; `Upscaler` applies it.
##
## The scale only changes the GPU's work, so the GPU's own time judges it where the driver reports one (Vulkan, D3D12): a
## vsync-held wall clock jitters a few ms either side of the interval with no frame lost (Wayland), and a CPU-bound frame is not
## helped by fewer pixels. Where it reports none (Metal) the frame time judges. With vsync holding frames there is no headroom to
## see, so after a quiet spell it probes one step up; a probe that misses steps back and waits twice as long before the next
## (per step, up to `PROBE_MAX_FRAMES`), so a scene at the edge never pumps. A frame fast enough for the next step up lets it
## rise without a probe.

## The lowest scale, a share of the window's height (Q11).
const MIN_SCALE: float = 0.5
## The scales it moves between, about 10 % fewer lines a step: each change rebuilds the render buffers, so the steps are few.
const STEPS: Array[float] = [1.0, 0.9, 0.8, 0.72, 0.65, 0.58, 0.5]
## The slowest display rate it aims for, Hz: above 60 Hz sharpness wins over frames.
const MIN_TARGET_HZ: float = 60.0
## A frame over the target by more than this missed it (timer jitter around the display's interval).
const MISS_FACTOR: float = 1.1
## The GPU's time over the target times this missed it: it carries no display jitter to allow for.
const GPU_MISS_FACTOR: float = 1.0
## Frames ignored after a start or a stall (a load, the warm-up, a window drag): they say nothing about the scene.
const SETTLE_FRAMES: int = 30
## A frame this long is a stall, not the scene's cost.
const STALL_MS: float = 250.0
## Frames not judged after a change: the buffers are rebuilt and the next frame still carries the old size's cost.
const CHANGE_SETTLE_FRAMES: int = 4
## Misses within the last `WINDOW` frames that drop the scale: one spike or two never do.
const WINDOW: int = 20
const DROP_MISSES: int = 3
## A drop aims for frames this share of the target, so the step it lands on has room for the scene to grow.
const DROP_AIM: float = 0.85
## A frame with headroom would take at most this share of the target at the next step up.
const HEADROOM: float = 0.8
## Frames in a row with headroom before it rises without a probe.
const RISE_FRAMES: int = 60
## Frames without a miss before it probes one step up, then the longest wait after failed probes.
const PROBE_FRAMES: int = 180
const PROBE_MAX_FRAMES: int = 1920
## A drop this soon after a probe means the probe failed.
const PROBE_WATCH_FRAMES: int = 60

## Off: the scale stays at the ceiling, the frames are still counted.
var enabled: bool = true
var target_ms: float = 1000.0 / MIN_TARGET_HZ
## The scale now.
var scale: float = 1.0
## Frames judged since the start (stalls and settling frames left out), those inside the target, and the scale changes.
var frames: int = 0
var inside: int = 0
var changes: int = 0
## True once the driver has reported a GPU time: from then on that time judges the scale.
var gpu_timed: bool = false

var _levels: Array[float] = [1.0]
var _level: int = 0
var _settle: int = SETTLE_FRAMES
var _change_settle: int = 0
var _recent: Array[float] = []
var _clean: int = 0
var _headroom_run: int = 0
var _probe_wait: Dictionary = {}  # level index -> frames to wait before probing it
var _since_probe: int = -1


## The target frame time for a display at `refresh_hz` (0 or less: unknown) and an fps cap (0: none), ms.
static func target_ms_for(refresh_hz: float, max_fps: int = 0) -> float:
	var hz: float = refresh_hz if refresh_hz > 0.0 else MIN_TARGET_HZ
	hz = minf(hz, MIN_TARGET_HZ)
	if max_fps > 0:
		hz = minf(hz, float(max_fps))
	return 1000.0 / hz


## Sets the target and the top scale (the player's upscaler preset, 1 for native); the scale goes back to the top.
func configure(p_target_ms: float, ceiling: float) -> void:
	target_ms = p_target_ms
	var top: float = clampf(ceiling, 0.0, 1.0)
	_levels = [top]
	for step: float in STEPS:
		if step < top - 0.001 and step >= MIN_SCALE - 0.001:
			_levels.append(step)
	_probe_wait.clear()
	_since_probe = -1
	var kept: int = changes  # a new ceiling is the player's change, not this one's
	_set_level(0)
	changes = kept


## The share of the frames judged that were inside the target, %; 100 before any.
func inside_pct() -> float:
	return 100.0 * float(inside) / float(frames) if frames > 0 else 100.0


## Takes one frame's wall-clock time and the GPU's time for it (0: not reported). Returns true when the scale changed.
func sample(frame_ms: float, gpu_ms: float = 0.0) -> bool:
	if gpu_ms > 0.0:
		gpu_timed = true
	if frame_ms >= STALL_MS:
		_settle = SETTLE_FRAMES
		_recent.clear()
		return false
	if _settle > 0:
		_settle -= 1
		return false
	frames += 1
	if frame_ms <= target_ms * MISS_FACTOR:
		inside += 1
	var cost: float = gpu_ms if gpu_timed else frame_ms
	var missed: bool = cost > _miss_ms()
	if not enabled:
		return false
	if _change_settle > 0:
		_change_settle -= 1
		return false
	if _since_probe >= 0:
		_since_probe += 1
		if _since_probe > PROBE_WATCH_FRAMES:
			_probe_wait.erase(_level)
			_since_probe = -1
	_recent.append(cost)
	if _recent.size() > WINDOW:
		_recent.pop_front()
	if missed:
		_clean = 0
		_headroom_run = 0
		if _misses() >= DROP_MISSES:
			return _drop()
		return false
	_clean += 1
	if _level == 0:
		return false
	var next: float = _levels[_level - 1]
	var predicted: float = cost * (next / scale) * (next / scale)
	_headroom_run = _headroom_run + 1 if predicted <= target_ms * HEADROOM else 0
	if _headroom_run >= RISE_FRAMES:
		return _rise(false)
	if _clean >= int(_probe_wait.get(_level - 1, PROBE_FRAMES)):
		return _rise(true)
	return false


# The cost over which a frame missed the target.
func _miss_ms() -> float:
	return target_ms * (GPU_MISS_FACTOR if gpu_timed else MISS_FACTOR)


func _misses() -> int:
	var count: int = 0
	for ms: float in _recent:
		if ms > _miss_ms():
			count += 1
	return count


# Down to the step the window's mean cost says fits (pixels go with the square of the scale), at least one step.
func _drop() -> bool:
	if _level >= _levels.size() - 1:
		return false
	if _since_probe >= 0:
		# A failed probe goes back to the step it came from, known to hold.
		_probe_wait[_level] = mini(int(_probe_wait.get(_level, PROBE_FRAMES)) * 2, PROBE_MAX_FRAMES)
		_since_probe = -1
		_set_level(_level + 1)
		return true
	var mean: float = 0.0
	for ms: float in _recent:
		mean += ms
	mean /= float(_recent.size())
	var fits: float = scale * sqrt(target_ms * DROP_AIM / mean)
	var to: int = _level + 1
	while to < _levels.size() - 1 and _levels[to] > fits:
		to += 1
	_set_level(to)
	return true


func _rise(probe: bool) -> bool:
	_set_level(_level - 1)
	_since_probe = 0 if probe else -1
	return true


func _set_level(level: int) -> void:
	var changed: bool = level != _level or not is_equal_approx(scale, _levels[level])
	_level = level
	scale = _levels[level]
	_recent.clear()
	_clean = 0
	_headroom_run = 0
	_change_settle = CHANGE_SETTLE_FRAMES
	if changed:
		changes += 1
