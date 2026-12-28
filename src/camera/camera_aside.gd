class_name CameraAside
extends RefCounted
## The chase view's swing to the ship's side and back, pure: angles added to where the pilot looks. It starts and ends at rest, and goes
## back faster when the pilot takes the view.

## Where it goes: round to the ship's port side, and a little up.
const YAW_DEG: float = 90.0
const PITCH_DEG: float = -8.0
const OUT_S: float = 3.0
const BACK_S: float = 3.0
const HURRIED_S: float = 1.0

var _on: bool = false
var _back_s: float = BACK_S
var _way: float = 0.0  # 0 behind the ship, 1 at its side; eased for the picture


## To the side, or back; `hurried` because the pilot wants the view.
func turn(on: bool, hurried: bool = false) -> void:
	_on = on
	if on:
		_back_s = BACK_S
	elif hurried:
		_back_s = HURRIED_S


func step(delta: float) -> void:
	_way = move_toward(_way, 1.0 if _on else 0.0, maxf(delta, 0.0) / (OUT_S if _on else _back_s))


func reset() -> void:
	_on = false
	_way = 0.0


## 0 behind the ship to 1 at its side.
func share() -> float:
	return smoothstep(0.0, 1.0, _way)


## Yaw and pitch to add, degrees.
func angles() -> Vector2:
	return Vector2(YAW_DEG, PITCH_DEG) * share()
