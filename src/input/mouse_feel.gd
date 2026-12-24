class_name MouseFeel
extends RefCounted
## What the one mouse sensitivity means for the ship and for the free look, pure: 1 is the default feel and twice the
## sensitivity needs half the hand movement for the same turn. The free look follows the same number, times a share of its own
## (`mouse_look_ratio`, 1 unless an older settings file had tuned the two apart).

## Degrees the free look turns per pixel of mouse travel at a sensitivity of 1.
const LOOK_DEG_PER_PX: float = 0.12
## The two settings the sensitivity replaced, with the range each allowed: the mouse speed (pixels per second) that commanded the
## full turn rate, and the free look's degrees per pixel.
const OLD_FULL_RATE: StringName = &"mouse_full_rate_px_s"
const OLD_LOOK_GAIN: StringName = &"mouse_look_deg_per_px"
const OLD_FULL_RATE_RANGE: Vector2 = Vector2(100.0, 10000.0)
const OLD_LOOK_GAIN_RANGE: Vector2 = Vector2(0.01, 1.0)


## The mouse speed, pixels per second, that commands the full turn rate.
static func full_rate_px_s(sensitivity: float) -> float:
	return InputAdapter.MOUSE_FULL_RATE_PX_S / sensitivity


## Degrees the free look turns per pixel of mouse travel.
static func look_deg_per_px(sensitivity: float, look_ratio: float) -> float:
	return LOOK_DEG_PER_PX * sensitivity * look_ratio


## The sensitivity and the free look's share that feel as the two old settings did. One that is missing (null), not a number or
## out of its old range counts as its old default, as it did when the file was written.
static func from_old_settings(full_rate: Variant, look_gain: Variant) -> Dictionary[StringName, float]:
	var rate: float = _old_value(full_rate, OLD_FULL_RATE_RANGE, InputAdapter.MOUSE_FULL_RATE_PX_S)
	var gain: float = _old_value(look_gain, OLD_LOOK_GAIN_RANGE, LOOK_DEG_PER_PX)
	var sensitivity: float = InputAdapter.MOUSE_FULL_RATE_PX_S / rate
	return {&"mouse_sensitivity": sensitivity, &"mouse_look_ratio": gain / LOOK_DEG_PER_PX / sensitivity}


static func _old_value(value: Variant, allowed: Vector2, fallback: float) -> float:
	if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
		return fallback
	var number: float = float(value)
	return number if number >= allowed.x and number <= allowed.y else fallback
