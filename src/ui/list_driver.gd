class_name ListDriver
extends RefCounted
## Turns a menu's stick, arrow keys, mouse and wheel into row and group steps for a list (architecture §18.19), pure. A lean up
## or down steps one row at once and repeats while held; a lean left or right steps one group the same way. The mouse's travel
## steps a row every `MOUSE_ROW_PX` pixels and each wheel notch a row. A lean held over from before the list opened (the stick
## that pointed at the entry that opened it) counts only once it has been let go.

## How far the stick must lean (0..1, after the deadzone) to step.
const LEAN: float = 0.5
## A held lean steps again after this, then every `REPEAT_S`, seconds.
const FIRST_REPEAT_S: float = 0.4
const REPEAT_S: float = 0.08
## Mouse travel that steps one row, pixels at the window's size.
const MOUSE_ROW_PX: float = 40.0

# Per axis (0 rows, 1 groups): the direction held (-1, 0, 1) and how long until it steps again.
var _held: Array[int] = [0, 0]
var _wait_s: Array[float] = [0.0, 0.0]
var _need_neutral: bool = false
var _mouse_px: float = 0.0


## The list opens (or is shown again): a lean already held waits until it is let go, and the mouse starts from rest.
func begin() -> void:
	_need_neutral = true
	_held = [0, 0]
	_wait_s = [0.0, 0.0]
	_mouse_px = 0.0


## This tick's steps: x groups (+1 next), y rows (+1 down). `stick` is x right, y up, 0..1 (the stick or the arrow keys); `mouse_px`
## the mouse's travel (y down); `wheel` its notches (+ toward the user, down).
func steps(stick: Vector2, mouse_px: Vector2, wheel: int, dt: float) -> Vector2i:
	var vertical: bool = absf(stick.y) >= absf(stick.x)
	var row_dir: int = (-1 if stick.y > 0.0 else 1) if vertical and absf(stick.y) >= LEAN else 0
	var group_dir: int = (1 if stick.x > 0.0 else -1) if not vertical and absf(stick.x) >= LEAN else 0
	if _need_neutral:
		if row_dir != 0 or group_dir != 0:
			row_dir = 0
			group_dir = 0
		else:
			_need_neutral = false
	var out := Vector2i(_repeat(1, group_dir, dt), _repeat(0, row_dir, dt))
	_mouse_px += mouse_px.y
	var rows: int = int(_mouse_px / MOUSE_ROW_PX)
	_mouse_px -= float(rows) * MOUSE_ROW_PX
	out.y += rows + wheel
	return out


# One axis: a step when the lean starts, then one per repeat while it is held.
func _repeat(axis: int, dir: int, dt: float) -> int:
	if dir == 0:
		_held[axis] = 0
		return 0
	if dir != _held[axis]:
		_held[axis] = dir
		_wait_s[axis] = FIRST_REPEAT_S
		return dir
	_wait_s[axis] -= dt
	if _wait_s[axis] > 0.0:
		return 0
	_wait_s[axis] += REPEAT_S
	return dir
