class_name MenuRepeat
extends RefCounted
## Auto-repeat for held menu directions (M10-T98): the press moves once (the caller lets that event through), then after
## `INITIAL_DELAY` the held direction repeats every `INTERVAL`, faster after `FAST_AFTER` seconds. Pure logic: the caller
## feeds `press` / `release` from input events and `advance` with the frame delta, so it works while the game is paused.
## Several held directions: the newest wins, and a press cancels its opposite (a stick snapped across).

const UP: StringName = &"ui_up"
const DOWN: StringName = &"ui_down"
const LEFT: StringName = &"ui_left"
const RIGHT: StringName = &"ui_right"
const OPPOSITE: Dictionary = {UP: DOWN, DOWN: UP, LEFT: RIGHT, RIGHT: LEFT}

const INITIAL_DELAY: float = 0.35
const INTERVAL: float = 0.1
const FAST_INTERVAL: float = 0.05
const FAST_AFTER: float = 1.5
## A long frame never sends more than this many steps at once.
const MAX_STEPS_PER_ADVANCE: int = 3

var _held: Array[StringName] = []  # oldest first
var _held_for: float = 0.0
var _next_in: float = INITIAL_DELAY


## A direction went down. True when it is new (its first move happens now); false for a key's OS echo or a stick that is
## still past the deadzone, which the caller must not move on again.
func press(direction: StringName) -> bool:
	if _held.has(direction):
		return false
	_held.erase(OPPOSITE.get(direction, &""))
	_held.append(direction)
	_restart()
	return true


func release(direction: StringName) -> void:
	if not _held.has(direction):
		return
	var was_active: bool = direction == active()
	_held.erase(direction)
	if was_active:
		_restart()  # the one still held, if any, starts its own delay


## Drops everything (the menu hid, the pad went away).
func clear() -> void:
	_held.clear()
	_restart()


## The direction that repeats, or &"" when none is held.
func active() -> StringName:
	return _held.back() if not _held.is_empty() else &""


## Time passes; returns how many repeat moves of `active()` are due.
func advance(delta: float) -> int:
	if _held.is_empty():
		return 0
	_held_for += delta
	_next_in -= delta
	var steps: int = 0
	while _next_in <= 0.0 and steps < MAX_STEPS_PER_ADVANCE:
		steps += 1
		_next_in += FAST_INTERVAL if _held_for >= FAST_AFTER else INTERVAL
	_next_in = maxf(_next_in, 0.0)
	return steps


func _restart() -> void:
	_held_for = 0.0
	_next_in = INITIAL_DELAY
