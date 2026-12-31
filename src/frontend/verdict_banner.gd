class_name VerdictBanner
extends Control
## The debrief's heading: how the mission ended, in large letters on a band over the page's whole width, green for a win and red for a
## loss. In a narrow window the letters shrink until the words fit on their one line.

const VARIATION: StringName = &"Verdict"  # the theme's font and size
const EDGE: float = 2.0
const PAD := Vector2(16.0, 12.0)  # around the letters, px
const LOST_BAND := Color(0.75, 0.16, 0.12, 0.42)
const BAND_ALPHA: float = 0.42

var text: String = ""
var color: Color = Color.WHITE
var band: Color = Color.BLACK


func _init(verdict: String, won: bool) -> void:
	text = verdict
	color = DebriefPage.WON_COLOR if won else DebriefPage.LOST_COLOR
	band = Color(color.darkened(0.45), BAND_ALPHA) if won else LOST_BAND
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The letters' size now, px.
func text_px() -> int:
	var px: int = get_theme_font_size(&"font_size", VARIATION)
	var wide: float = _width(px)
	var room: float = size.x - 2.0 * PAD.x
	if room <= 0.0 or wide <= room:
		return px
	px = floori(px * room / wide)
	while px > 1 and _width(px) > room:  # the letters' widths are whole pixels
		px -= 1
	return px


## The room the words take now, inside the band.
func text_rect() -> Rect2:
	var px: int = text_px()
	var wanted := Vector2(_width(px), _font().get_height(px))
	return Rect2((size - wanted) * 0.5, wanted)


func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED or what == NOTIFICATION_RESIZED:
		custom_minimum_size.y = _font().get_height(text_px()) + 2.0 * PAD.y
		queue_redraw()


func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), band)
	for y: float in [0.0, size.y - EDGE]:
		draw_rect(Rect2(0.0, y, size.x, EDGE), color)
	var px: int = text_px()
	draw_string(_font(), text_rect().position + Vector2(0.0, _font().get_ascent(px)), text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px, color.lightened(0.35))


func _font() -> Font:
	return get_theme_font(&"font", VARIATION)


func _width(px: int) -> float:
	return _font().get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
