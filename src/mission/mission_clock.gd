class_name MissionClock
extends RefCounted
## A timed run a mission shows on the HUD (`m.clock_start`): the time since the start in sim seconds, and a mark for how it stands: the
## best while the time is within the first limit, good within the second, slow past it, and struck for good once something spoiled
## the run. Stopped, it holds its time and mark for `HOLD_S` and goes. Pure: it reads the mission's clock (`MissionWorld.time_s`).

const BEST: StringName = &"best"
const GOOD: StringName = &"good"
const SLOW: StringName = &"slow"
const STRUCK: StringName = &"struck"
const HOLD_S: float = 6.0

var best_s: float = 0.0
var good_s: float = 0.0
var struck: bool = false

var _world: MissionWorld
var _started_s: float = INF
var _stopped_s: float = INF


func _init(world: MissionWorld) -> void:
	_world = world


func start(p_best_s: float, p_good_s: float) -> void:
	best_s = p_best_s
	good_s = p_good_s
	struck = false
	_started_s = _world.time_s
	_stopped_s = INF


## Holds the time as it stands. Returns it.
func stop() -> float:
	if _started_s < INF and _stopped_s == INF:
		_stopped_s = _world.time_s
	return time_s()


## The run is spoiled, also while its time is held.
func strike() -> void:
	struck = true


## Takes it off the HUD at once.
func clear() -> void:
	_started_s = INF


func is_showing() -> bool:
	return _started_s < INF and _world.time_s < _stopped_s + HOLD_S


func time_s() -> float:
	return minf(_world.time_s, _stopped_s) - _started_s if _started_s < INF else 0.0


func mark() -> StringName:
	if struck:
		return STRUCK
	if time_s() <= best_s:
		return BEST
	return GOOD if time_s() <= good_s else SLOW


## `1:48.32`: minutes, seconds and hundredths, cut off and not rounded, so it never shows a time that has not passed yet.
func text() -> String:
	return in_minutes(time_s())


static func in_minutes(seconds: float) -> String:
	var hundredths: int = floori(seconds * 100.0 + 1e-4)
	@warning_ignore("integer_division")
	return "%d:%02d.%02d" % [hundredths / 6000, hundredths / 100 % 60, hundredths % 100]
