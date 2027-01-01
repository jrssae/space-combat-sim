class_name PadDiagram
extends Control
## A generic XInput controller drawn in code with a legend of what each button does (architecture §18, D57, Q15). The outline,
## sticks, D-pad, face buttons, bumpers, triggers, Back and Start are original line art, no image. The legend is a
## `PadLegend`, so a rebind redraws it; a mapping page can light the buttons of the action in focus.

const PAD: Vector2 = Vector2(420.0, 246.0)  # the drawn controller, in units of its own
const PAD_TOP: float = 8.0  # where it starts above its outline
const LEGEND_GAP: float = 16.0  # between the controller and the legend on either side
## How small and how large the controller is drawn, over its own units. The legend never shrinks: it is the menus' `Small` text.
const MIN_FIT: float = 0.7
const MAX_FIT: float = 1.75
## A legend row's height over its font's, and a face button's letter over its circle at most.
const ROW_SHARE: float = 1.15
const LETTER_SHARE: float = 1.5
const SYMBOL_GAP: float = 6.0  # between a legend line's symbol and its words
const LINE: Color = Color(0.55, 1.0, 0.6)
const LIT: Color = Color(1.0, 0.85, 0.3)
## A part held or moved on the real pad right now (M8-T22): brighter than `LIT`, so it reads over an action in focus.
const PRESSED: Color = Color(1.0, 1.0, 1.0)
## The radial menus (target menu, comms menu) are pointed with the left stick (M7-T37), whatever the profile binds to it.
const MENU_POINTER_WIDGET: StringName = &"ls"
const MENU_POINTER_LABEL: String = "Menu pointer"

# The left half of the outline, top centre round to bottom centre (pad units); the right half mirrors it.
const _BODY_LEFT: PackedVector2Array = [
	Vector2(210, 56), Vector2(160, 52), Vector2(118, 50), Vector2(86, 56), Vector2(62, 74), Vector2(44, 110),
	Vector2(30, 160), Vector2(24, 206), Vector2(30, 234), Vector2(48, 246), Vector2(68, 240), Vector2(86, 222),
	Vector2(108, 194), Vector2(132, 180), Vector2(170, 176), Vector2(210, 176),
]
const _PAD_WIDTH: float = 420.0
const _CIRCLES: Dictionary = {
	&"a": [Vector2(318, 120), 10.0], &"b": [Vector2(338, 100), 10.0], &"x": [Vector2(298, 100), 10.0],
	&"y": [Vector2(318, 80), 10.0], &"back": [Vector2(186, 98), 6.0], &"start": [Vector2(234, 98), 6.0],
	&"l3": [Vector2(100, 100), 14.0], &"r3": [Vector2(270, 148), 14.0],
}
const _STICK_RINGS: Array[Array] = [[Vector2(100, 100), 26.0], [Vector2(270, 148), 26.0]]
const _RECTS: Dictionary = {
	&"lt": Rect2(96, 16, 44, 22), &"rt": Rect2(280, 16, 44, 22), &"lb": Rect2(84, 42, 68, 14), &"rb": Rect2(268, 42, 68, 14),
	&"dpad_up": Rect2(142, 128, 16, 20), &"dpad_down": Rect2(142, 148, 16, 20),
	&"dpad_left": Rect2(130, 140, 20, 16), &"dpad_right": Rect2(150, 140, 20, 16),
}
# Where a legend line's leader meets the pad. The face buttons carry their letter, so they need none.
const _ANCHORS: Dictionary = {
	&"lt": Vector2(96, 27), &"lb": Vector2(84, 49), &"ls": Vector2(76, 100), &"l3": Vector2(90, 112),
	&"dpad_up": Vector2(142, 138), &"dpad_down": Vector2(142, 158), &"dpad_left": Vector2(130, 148), &"dpad_right": Vector2(150, 148),
	&"back": Vector2(180, 98), &"rt": Vector2(324, 27), &"rb": Vector2(336, 49), &"rs": Vector2(296, 148), &"r3": Vector2(282, 160),
	&"start": Vector2(240, 98), &"a": Vector2(328, 124), &"b": Vector2(348, 100), &"x": Vector2(288, 100), &"y": Vector2(318, 70),
}
const _LEFT_SIDE: Array[StringName] = [&"lt", &"lb", &"ls", &"l3", &"dpad_up", &"dpad_down", &"dpad_left", &"dpad_right", &"back"]
const _LETTERED: Array[StringName] = [&"a", &"b", &"x", &"y"]

var legend: PadLegend = PadLegend.new()
var _lit: Array[StringName] = []
var _pressed: Array[StringName] = []


func _ready() -> void:
	custom_minimum_size = Vector2(240.0, 100.0)
	mouse_filter = Control.MOUSE_FILTER_IGNORE


## The legend's text size: the menus' caption, whatever the diagram's own size.
static func legend_px() -> int:
	return MenuText.body_px() + MenuText.STEPS[&"Small"]


## The least room in which the whole legend stands beside a controller that can still be made out.
func least_size() -> Vector2:
	return Vector2(_legend_width() + PAD.x * MIN_FIT, maxf(PAD.y * MIN_FIT, _rows_height()))


## The size to draw it at in `room`, the controller at its own units at most, or zero where `room` is less than the least.
func fitted(room: Vector2) -> Vector2:
	var least: Vector2 = least_size()
	if room.x < least.x or room.y < least.y:
		return Vector2.ZERO
	var fit: float = minf(minf((room.x - _legend_width()) / PAD.x, room.y / PAD.y), 1.0)
	return Vector2(_legend_width() + PAD.x * fit, maxf(PAD.y * fit, _rows_height()))


func set_legend(new_legend: PadLegend) -> void:
	legend = new_legend
	queue_redraw()


## Lights these pad parts (a mapping page: the action in focus). An empty list lights nothing.
func set_highlight(widgets: Array[StringName]) -> void:
	_lit = widgets.duplicate()
	queue_redraw()


func highlighted() -> Array[StringName]:
	return _lit.duplicate()


## Lights the pad parts the player is holding or moving, so they see which button is which (M8-T22).
func set_pressed(widgets: Array[StringName]) -> void:
	if widgets == _pressed:
		return
	_pressed = widgets.duplicate()
	queue_redraw()


func pressed() -> Array[StringName]:
	return _pressed.duplicate()


## The legend as it is listed beside the pad, in words: "TAG  what it does", left side then right, top to bottom.
func rows_text() -> PackedStringArray:
	var out := PackedStringArray()
	for side_left: bool in [true, false]:
		for widget: StringName in _sorted_side(side_left):
			out.append(_row_text(widget))
	return out


## Tops for rows of height `row_h` that would sit on `centers` (ascending), pushed apart so none overlap and kept inside
## `top`..`bottom`. The legend lists several buttons that are close together on the pad.
static func stack_rows(centers: PackedFloat32Array, row_h: float, top: float, bottom: float) -> PackedFloat32Array:
	var tops := PackedFloat32Array()
	tops.resize(centers.size())
	var next: float = top
	for i: int in centers.size():
		tops[i] = maxf(centers[i] - row_h * 0.5, next)
		next = tops[i] + row_h
	var limit: float = bottom
	for i: int in range(centers.size() - 1, -1, -1):
		tops[i] = minf(tops[i], limit - row_h)
		limit = tops[i]
	return tops


func _draw() -> void:
	var sides: Vector2 = _side_widths()
	var fit: float = minf(minf((size.x - _legend_width()) / PAD.x, size.y / PAD.y), MAX_FIT)
	if fit <= 0.0:
		return
	var from := Vector2((size.x - _legend_width() - PAD.x * fit) * 0.5 + sides.x + LEGEND_GAP, (size.y - PAD.y * fit) * 0.5)
	var font: Font = get_theme_default_font()
	var font_size: int = legend_px()
	var edges := Vector2(from.x - LEGEND_GAP, from.x + PAD.x * fit + LEGEND_GAP)
	var rows: Array[Dictionary] = _layout_rows(fit, from, font, font_size)
	for row: Dictionary in rows:  # leaders first, so the parts of the pad cover them
		if not _LETTERED.has(row["widget"]):
			var to := Vector2(edges.x + 4.0 if row["left"] else edges.y - 4.0, row["y"])
			draw_line(_map(_ANCHORS[row["widget"]], fit, from), to, Color(LINE.r, LINE.g, LINE.b, 0.35), maxf(1.0, fit))
	_draw_body(fit, from)
	_draw_parts(fit, from, font, font_size)
	for row: Dictionary in rows:
		var color: Color = Color(LINE.r, LINE.g, LINE.b, 0.95)
		if _pressed.has(row["widget"]):
			color = PRESSED
		elif _lit.has(row["widget"]):
			color = LIT
		var baseline: float = row["y"] + font.get_ascent(font_size) * 0.5 - font.get_descent(font_size) * 0.5
		var symbol: String = ControlSymbols.of_widget(row["widget"])
		var x: float = edges.x - _row_width(row["widget"]) if row["left"] else edges.y
		ControlGlyph.draw(self, font, symbol, Vector2(x, row["y"] + ControlGlyph.CAP_HEIGHT * 0.5 * _symbol_px()), _symbol_px())
		x += ControlGlyph.width(font, symbol, _symbol_px()) + SYMBOL_GAP
		draw_string(font, Vector2(x, baseline), _label_of(row["widget"]), HORIZONTAL_ALIGNMENT_LEFT, -1.0, font_size, color)


## Whether every legend line fits beside the pad at the size the diagram has.
func legend_fits() -> bool:
	var least: Vector2 = least_size()
	return size.x >= least.x - 0.5 and size.y >= least.y - 0.5


# The widest legend line on the left (x) and on the right (y).
func _side_widths() -> Vector2:
	var out := Vector2.ZERO
	for widget: StringName in legend.widgets():
		var wide: float = _row_width(widget)
		if _LEFT_SIDE.has(widget):
			out.x = maxf(out.x, wide)
		else:
			out.y = maxf(out.y, wide)
	return out


# A legend line's width: the control's symbol, then what it does.
func _row_width(widget: StringName) -> float:
	var font: Font = get_theme_default_font()
	return ControlGlyph.width(font, ControlSymbols.of_widget(widget), _symbol_px()) + SYMBOL_GAP \
			+ font.get_string_size(_label_of(widget), HORIZONTAL_ALIGNMENT_LEFT, -1.0, legend_px()).x


# As large as a legend line has room for, at most the legend's own size.
func _symbol_px() -> int:
	var row_h: float = get_theme_default_font().get_height(legend_px()) * ROW_SHARE
	return mini(legend_px(), floori(row_h / ControlGlyph.HEIGHT))


func _legend_width() -> float:
	var sides: Vector2 = _side_widths()
	return ceilf(sides.x) + ceilf(sides.y) + 2.0 * LEGEND_GAP


func _rows_height() -> float:
	var most: int = maxi(_sorted_side(true).size(), _sorted_side(false).size())
	return ceilf(most * get_theme_default_font().get_height(legend_px()) * ROW_SHARE)


func _draw_body(fit: float, from: Vector2) -> void:
	var outline := PackedVector2Array()
	for point: Vector2 in _body_points():
		outline.append(_map(point, fit, from))
	draw_colored_polygon(outline, Color(0.02, 0.06, 0.05, 0.9))
	outline.append(outline[0])
	draw_polyline(outline, Color(LINE.r, LINE.g, LINE.b, 0.8), maxf(1.5, 2.0 * fit), true)


func _draw_parts(fit: float, from: Vector2, font: Font, font_size: int) -> void:
	var bound: Array[StringName] = legend.widgets()
	for ring: Array in _STICK_RINGS:
		draw_arc(_map(ring[0], fit, from), (ring[1] as float) * fit, 0.0, TAU, 32,
				Color(LINE.r, LINE.g, LINE.b, 0.6), maxf(1.0, 1.5 * fit), true)
	var stick_fill: Dictionary = {&"ls": Vector2(100, 100), &"rs": Vector2(270, 148)}
	for widget: StringName in stick_fill:
		if bound.has(widget) or _lit.has(widget) or _pressed.has(widget):
			draw_circle(_map(stick_fill[widget], fit, from), 22.0 * fit, _fill_of(widget, bound))
	for widget: StringName in _RECTS:
		var rect: Rect2 = _RECTS[widget]
		var mapped := Rect2(_map(rect.position, fit, from), rect.size * fit)
		draw_rect(mapped, Color(0.02, 0.06, 0.05, 1.0), true)
		draw_rect(mapped, _fill_of(widget, bound), true)
		draw_rect(mapped, _edge_of(widget, bound), false, maxf(1.0, 1.5 * fit))
	for widget: StringName in _CIRCLES:
		var spec: Array = _CIRCLES[widget]
		var center: Vector2 = _map(spec[0], fit, from)
		var radius: float = (spec[1] as float) * fit
		draw_circle(center, radius, Color(0.02, 0.06, 0.05, 1.0))
		draw_circle(center, radius, _fill_of(widget, bound))
		draw_arc(center, radius, 0.0, TAU, 24, _edge_of(widget, bound), maxf(1.0, 1.5 * fit), true)
		if _LETTERED.has(widget):
			var px: int = mini(font_size, roundi(radius * LETTER_SHARE))  # it stands in its circle
			var ink: Color = Color(0.02, 0.06, 0.05) if _pressed.has(widget) else _edge_of(widget, bound)  # dark on the bright fill
			if ControlGlyph.has_sign(widget):
				ControlGlyph.draw_sign(self, widget, center, float(px), ink)
				continue
			var letter: String = PadLegend.tag_of(widget)
			var width: float = font.get_string_size(letter, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px).x
			draw_string(font, center + Vector2(-width * 0.5, (font.get_ascent(px) - font.get_descent(px)) * 0.5),
					letter, HORIZONTAL_ALIGNMENT_LEFT, -1.0, px, ink)


func _fill_of(widget: StringName, bound: Array[StringName]) -> Color:
	if _pressed.has(widget):
		return Color(PRESSED.r, PRESSED.g, PRESSED.b, 0.85)
	if _lit.has(widget):
		return Color(LIT.r, LIT.g, LIT.b, 0.65)
	return Color(LINE.r, LINE.g, LINE.b, 0.28) if bound.has(widget) else Color(0, 0, 0, 0)


func _edge_of(widget: StringName, bound: Array[StringName]) -> Color:
	if _pressed.has(widget):
		return PRESSED
	if _lit.has(widget):
		return LIT
	return Color(LINE.r, LINE.g, LINE.b, 0.95 if bound.has(widget) else 0.4)


# One entry per legend line: {widget, left, y} with y in pixels, the rows of each side kept apart.
func _layout_rows(fit: float, from: Vector2, font: Font, font_size: int) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	var row_h: float = font.get_height(font_size) * ROW_SHARE
	for side_left: bool in [true, false]:
		var widgets: Array[StringName] = _sorted_side(side_left)
		var centers := PackedFloat32Array()
		for widget: StringName in widgets:
			centers.append(_map(_ANCHORS[widget], fit, from).y)
		var tops: PackedFloat32Array = stack_rows(centers, row_h, 0.0, size.y)
		for i: int in widgets.size():
			rows.append({"widget": widgets[i], "left": side_left, "y": tops[i] + row_h * 0.5})
	return rows


# The legend's widgets on one side of the pad, top to bottom by where they sit.
func _sorted_side(left: bool) -> Array[StringName]:
	var out: Array[StringName] = []
	for widget: StringName in legend.widgets():
		if _LEFT_SIDE.has(widget) == left:
			out.append(widget)
	out.sort_custom(func(a: StringName, b: StringName) -> bool: return (_ANCHORS[a] as Vector2).y < (_ANCHORS[b] as Vector2).y)
	return out


func _label_of(widget: StringName) -> String:
	return legend.label_for(widget) + (" / " + MENU_POINTER_LABEL if widget == MENU_POINTER_WIDGET else "")


func _row_text(widget: StringName) -> String:
	return "%s  %s" % [PadLegend.tag_of(widget), _label_of(widget)]


static func _body_points() -> PackedVector2Array:
	var points := PackedVector2Array(_BODY_LEFT)
	for i: int in range(_BODY_LEFT.size() - 2, 0, -1):
		points.append(Vector2(_PAD_WIDTH - _BODY_LEFT[i].x, _BODY_LEFT[i].y))
	return points


static func _map(design: Vector2, fit: float, from: Vector2) -> Vector2:
	return from + (design - Vector2(0.0, PAD_TOP)) * fit
