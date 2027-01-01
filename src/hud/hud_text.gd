class_name HudText
extends RefCounted
## How large the text in flight is: the `menu_text_size` setting, which sizes the menus too, against its default. At the default every
## text and everything that moves with it is as its own file says; larger text takes more room as far as its place has it, and where it has
## none it is drawn smaller, never under its default size. What is no text (reticles, boxes, the radar) keeps its size.

## Small text stops shrinking here, px at 1080p; what is smaller at the default size stays as it is.
const LEAST: float = 13.0
## The lines at the top of the window are stacked from here, px at 1080p.
const STACK_FROM: float = 16.0
const _WRAPS_KEPT: int = 64

## The text's size against the default. Set by the setting alone.
static var scale: float = 1.0

static var _wraps: Dictionary[String, PackedStringArray] = {}


## Follows the setting from now on.
static func follow() -> void:
	if not Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.connect(_on_setting_changed)
	_apply()


static func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == MenuText.SETTING:
		_apply()


static func _apply() -> void:
	scale = MenuText.scaled(1.0)


## The scale where text only gets larger: what a place that stays as it is for small text grows by.
static func larger() -> float:
	return maxf(scale, 1.0)


## The size of a text that is `size` px at 1080p by default; `most` is the largest scale its place has room for.
static func of(size: float, most: float = INF) -> float:
	if scale == 1.0:
		return size
	var by: float = minf(scale, most)
	return size * by if by >= 1.0 else maxf(size * by, minf(size, LEAST))


## How much larger a text of `size` is really drawn in a window of scale `s`, where no text gets smaller than a few pixels: what its row and
## its gaps grow by. 1 at the default.
static func grown(size: float, s: float, most: float = INF) -> float:
	if scale == 1.0:
		return 1.0
	return maxf(of(size, most) * s, HudBrush.LEAST_PX) / maxf(size * s, HudBrush.LEAST_PX)


## Where a line at the top of the window goes that stands `y` px down by default, px at 1080p: the lines keep their order and their gaps.
static func stacked(y: float, s: float) -> float:
	if scale == 1.0:
		return y
	return STACK_FROM + (y - STACK_FROM) * (scale if scale >= 1.0 else grown(HudPainter.ANGLES_SIZE, s))


## `GameFonts.fit` for the HUD: larger text goes on shrinking while it would be cut and `least` allows it.
static func fit(font: Font, text: String, px: int, room: float, least: int) -> Array:
	var fitted: Array = GameFonts.fit(font, text, px, room, least)
	while scale > 1.0 and fitted[0] != text and int(fitted[1]) > least:
		fitted = GameFonts.fit(font, text, int(fitted[1]) - 1, room, least)
	return fitted


## `text` broken at its words to lines of at most `room` px at `px`, kept while it is in use.
static func wrapped(text: String, px: int, room: float) -> PackedStringArray:
	var key: String = "%d %d %s" % [px, int(room), text]
	if not _wraps.has(key):
		if _wraps.size() >= _WRAPS_KEPT:
			_wraps.clear()
		_wraps[key] = HudReadouts.wrap_words(text, GameFonts.body(), px, room)
	return _wraps[key]
