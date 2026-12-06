class_name LoadTimeline
extends RefCounted
## How long the player waits through a load and the longest the main thread went without a frame meanwhile (M9-T31, AC24):
## macOS shows its spinning beach ball once an app leaves the window server unanswered for about 2 s, and a frame is when the
## main loop answers it. Pure: `LoadWatch` feeds it the clock.

## A gap between frames this long makes macOS show the beach ball.
const BEACH_BALL_MS: float = 2000.0

## Finished waits by name: {"ms": how long it took, "stall_ms": the longest gap between frames in it}.
var results: Dictionary = {}
## Gaps between frames of `BEACH_BALL_MS` or more since the start.
var beach_balls: int = 0

var _open: Dictionary = {}  # name -> {"from": ms, "stall_ms": ms}
var _last_frame_ms: float = 0.0


## A wait begins at `now_ms`; beginning one already open starts it again.
func begin(wait: StringName, now_ms: float) -> void:
	_open[wait] = {"from": now_ms, "stall_ms": 0.0}


func is_open(wait: StringName) -> bool:
	return _open.has(wait)


## A frame came round at `now_ms`. The first gap is counted from 0, the process's start.
func frame(now_ms: float) -> void:
	var gap: float = now_ms - _last_frame_ms
	_last_frame_ms = now_ms
	if gap >= BEACH_BALL_MS:
		beach_balls += 1
	for open: Dictionary in _open.values():
		# Only the part of the gap after the wait began is its own.
		open["stall_ms"] = maxf(float(open["stall_ms"]), minf(gap, now_ms - float(open["from"])))


## Ends a wait at `now_ms` and keeps its result; returns it, or {} when it was not open.
func finish(wait: StringName, now_ms: float) -> Dictionary:
	if not _open.has(wait):
		return {}
	var open: Dictionary = _open[wait]
	_open.erase(wait)
	var result: Dictionary = {"ms": now_ms - float(open["from"]), "stall_ms": float(open["stall_ms"])}
	results[wait] = result
	return result


## The last finished wait's time, or its longest stall, ms; -1 before one finished.
func ms(wait: StringName) -> float:
	return float((results.get(wait, {}) as Dictionary).get("ms", -1.0))


func stall_ms(wait: StringName) -> float:
	return float((results.get(wait, {}) as Dictionary).get("stall_ms", -1.0))


## One line for the log: "menu 3.21 s, longest stall 0.40 s".
static func describe(wait: StringName, result: Dictionary) -> String:
	var stall: float = float(result.get("stall_ms", 0.0))
	return "%s %.2f s, longest stall %.2f s%s" % [wait, float(result.get("ms", 0.0)) / 1000.0, stall / 1000.0,
			" (a beach ball on macOS)" if stall >= BEACH_BALL_MS else ""]
