class_name TapHold
extends RefCounted
## One button that taps on its release and holds for as long as it stays down. A press let go within `hold_s` is a tap; one that lasts
## longer holds from then until the button comes up, and never taps. Pure: `step` runs once a tick with the button's state.

# Slack for comparing accumulated tick times with the threshold (21 x 1/60 s must reach 0.35 s).
const _EPS: float = 1e-6

## The button came up again within the time of a tap. True for one tick.
var tapped: bool = false
## It has been down longer than a tap, and still is.
var held: bool = false

var _down: bool = false
var _armed: bool = false
var _down_s: float = 0.0


## One tick of `dt` s with the button `down` or not.
func step(down: bool, dt: float, hold_s: float) -> void:
	tapped = false
	if down and not _down:
		_armed = true
		_down_s = 0.0
	_down = down
	if not down:
		tapped = _armed and not held
		held = false
		_armed = false
	elif _armed:
		_down_s += dt
		held = _down_s >= hold_s - _EPS


## Drops the press in progress: neither its release nor its hold counts, and a button that is `down` now must come up first.
func drop(down: bool) -> void:
	tapped = false
	held = false
	_armed = false
	_down = down
