class_name StateMark
extends Control
## The mark before an objective, in the debrief and the pause menu's panel: a check for done, a cross for failed, an empty ring for not finished, and a dash for
## not reached. Its shape says it without the color.

const STROKE_SHARE: float = 0.11  # of the mark's size
const SHAPES: Dictionary[StringName, Array] = {
	&"done": [Vector2(0.12, 0.54), Vector2(0.4, 0.82), Vector2(0.9, 0.2)],
	&"failed": [Vector2(0.18, 0.18), Vector2(0.82, 0.82), Vector2(0.5, 0.5), Vector2(0.82, 0.18), Vector2(0.18, 0.82)],
	&"hidden": [Vector2(0.18, 0.5), Vector2(0.82, 0.5)],
}

var state: StringName = &"active"
var color: Color = Color.WHITE


func _init(mark_state: StringName, mark_color: Color) -> void:
	state = mark_state
	color = mark_color
	mouse_filter = Control.MOUSE_FILTER_IGNORE


# As large as a line of text.
func _notification(what: int) -> void:
	if what == NOTIFICATION_THEME_CHANGED:
		var px: int = get_theme_font_size(&"font_size", &"Label")
		custom_minimum_size = Vector2(px, get_theme_font(&"font", &"Label").get_height(px))


func _draw() -> void:
	var side: float = minf(size.x, size.y)
	var from: Vector2 = (size - Vector2(side, side)) * 0.5
	var stroke: float = maxf(side * STROKE_SHARE, 2.0)
	if not SHAPES.has(state):
		draw_arc(from + Vector2(side, side) * 0.5, side * 0.34, 0.0, TAU, 40, color, stroke, true)
		return
	var line := PackedVector2Array()
	for point: Vector2 in SHAPES[state]:
		line.append(from + point * side)
	draw_polyline(line, color, stroke, true)
