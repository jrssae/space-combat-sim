class_name TargetListView
extends CanvasLayer
## Draws the target menu's "more" list (`TargetList`, architecture §18.19, Q176) in the ring's place: a panel the ring's height
## and a little wider, the page's heading over it and the hint under it. Each group opens with its name and count in its
## colour; each entry gives its name, class and range in its group's colour; the highlight is a band in that colour; a small
## triangle marks the ship's current target; a bar at the side shows where the window is in a long list. It sets the list's
## window from its height. On the ring's layer; hidden, it does no work.

const LAYER: int = RadialMenuView.LAYER
const GROUND_ALPHA: float = 0.78
## Sizes at 1080 px high, by default (`HudText`).
const WIDTH_PX: float = 672.0
const TOP_PX: float = 118.0
const HEAD_PX: float = 92.0
const LINE_PX: float = 32.0
const PAD_PX: float = 22.0
const NAME_PX: float = 19.0
const CLASS_PX: float = 15.0
const RANGE_PX: float = 17.0
const GROUP_PX: float = 19.0
const COLUMN_PX: float = 13.0
const TITLE_PX: float = 22.0
## A name too wide for its column shrinks to this share of its size before it is cut with an ellipsis.
const MIN_TEXT_SHARE: float = 0.75
const MIN_TEXT_PX: int = 9
## How much lower the hint stands with text twice as large.
const HINT_LOWER_PX: float = 12.0
## Where the class column starts and the range column ends, as shares of the panel's inner width.
const CLASS_AT: float = 0.5
const TITLE: String = "ALL CONTACTS"
const HEADING: String = "TACTICAL PAUSE · ALL CONTACTS"

var list: TargetList = null
## The line under the panel: what select and back do.
var hint: String = ""
## The ship's current target (`TargetInfo.id`), 0 for none: its entry carries a small triangle.
var selected_id: int = 0
## The ring sits at the right side instead, and the list with it.
var right_side: bool = false

## What the last draw put on screen (tests read it).
var drawn_panel := Rect2()
var drawn_lines: Array[String] = []
var drawn_highlight := Rect2()
var draws: int = 0

var _canvas: ListCanvas = null


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_canvas = ListCanvas.new()
	_canvas.name = "ListCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.view = self
	add_child(_canvas)
	set_showing(false)


## Shows or hides the layer; hidden, it does no work at all.
func set_showing(showing: bool) -> void:
	visible = showing
	set_process(showing)
	if showing:
		refresh()


func refresh() -> void:
	if _canvas != null:
		_fit(_viewport_size())
		_canvas.queue_redraw()


func _process(_delta: float) -> void:
	refresh()  # the window may resize under an open menu


## The panel in a window of `viewport`: in the ring's half, the ring's centre over it where it fits.
static func panel_rect(viewport: Vector2, ring_right_side: bool = false) -> Rect2:
	var s: float = RadialLayout.scale_for(viewport)
	var width: float = minf(WIDTH_PX * HudText.larger() * s, viewport.x * 0.5 - 2.0 * RadialLayout.SIDE_MARGIN_PX * s)
	var x: float = RadialLayout.centre(viewport, ring_right_side).x
	var half: float = viewport.x * 0.5
	var low: float = (half if ring_right_side else 0.0) + width * 0.5 + RadialLayout.SIDE_MARGIN_PX * s
	var high: float = (viewport.x if ring_right_side else half) - width * 0.5
	x = clampf(x, minf(low, high), maxf(low, high))
	var top: float = TOP_PX * s
	return Rect2(Vector2(x - width * 0.5, top), Vector2(width, maxf(viewport.y - 2.0 * top, LINE_PX * HudText.larger() * s * 3.0)))


## Lines a panel of `panel`'s height holds under its title and column names.
static func window_for(panel: Rect2, s: float) -> int:
	return maxi(int(floorf((panel.size.y - (HEAD_PX * HudText.larger() + PAD_PX) * s) / (LINE_PX * HudText.larger() * s))), 1)


func _viewport_size() -> Vector2:
	return _canvas.size if _canvas.size.x > 0.0 else Vector2(get_viewport().get_visible_rect().size)


# The list scrolls by the window the panel holds now.
func _fit(viewport: Vector2) -> void:
	if list == null:
		return
	var window: int = window_for(panel_rect(viewport, right_side), RadialLayout.scale_for(viewport))
	if window != list.window:
		list.window = window
		list.set_highlight(list.highlight())


## Draws the list on `canvas`. Called from the canvas's `_draw`.
func paint(canvas: Control) -> void:
	drawn_lines = []
	drawn_highlight = Rect2()
	if list == null or not visible:
		return
	var size: Vector2 = canvas.size
	var s: float = RadialLayout.scale_for(size)
	var larger: float = HudText.larger()
	var panel: Rect2 = panel_rect(size, right_side)
	var font: Font = HudPainter.font()
	var line: Color = Factions.HUD_LINE_COLOR
	var box := StyleBoxFlat.new()
	box.bg_color = Color(line.r * 0.06, line.g * 0.06, line.b * 0.06, GROUND_ALPHA)
	box.border_color = Color(line.r, line.g, line.b, 0.55)
	box.set_border_width_all(maxi(roundi(2.0 * s), 1))
	box.set_corner_radius_all(roundi(10.0 * s))
	canvas.draw_style_box(box, panel)
	_centred(canvas, font, HEADING, Vector2(size.x * 0.5, RadialLayout.HEADING_Y_PX * s), HudText.of(RadialMenuView.HEADING_PX) * s, line)
	var left: float = panel.position.x + PAD_PX * s
	var right: float = panel.end.x - PAD_PX * s
	_text(canvas, font, TITLE, Vector2(left, panel.position.y + 40.0 * larger * s), HudText.of(TITLE_PX) * s, line, right - left)
	var count_text: String = "%d CONTACTS  ·  NEAREST FIRST" % list.entry_count()
	_text_right(canvas, font, count_text, Vector2(right, panel.position.y + 38.0 * larger * s), HudText.of(COLUMN_PX) * s, Color(line, 0.75))
	var name_x: float = left + 18.0 * s
	var class_x: float = left + (right - left) * CLASS_AT
	var range_x: float = right - 14.0 * s
	var column_y: float = panel.position.y + 72.0 * larger * s
	var dim := Color(line, 0.55)
	_text(canvas, font, "NAME", Vector2(name_x, column_y), HudText.of(COLUMN_PX) * s, dim, 200.0 * larger * s)
	_text(canvas, font, "CLASS", Vector2(class_x, column_y), HudText.of(COLUMN_PX) * s, dim, 200.0 * larger * s)
	_text_right(canvas, font, "RANGE", Vector2(range_x, column_y), HudText.of(COLUMN_PX) * s, dim)
	canvas.draw_line(Vector2(left - 6.0 * s, column_y + 10.0 * s), Vector2(right + 6.0 * s, column_y + 10.0 * s), Color(line, 0.35),
			maxf(1.0 * s, 1.0))
	var range_room: float = GameFonts.line_width(font, "88.8 km", maxi(roundi(HudText.of(RANGE_PX) * s), MIN_TEXT_PX)) + 12.0 * s
	var y: float = panel.position.y + (HEAD_PX * larger + 4.0) * s
	var lit: int = list.highlighted_row()
	var step: float = LINE_PX * larger * s
	for index: int in range(list.first, mini(list.first + list.window, list.rows.size())):
		var row: Dictionary = list.rows[index]
		var color: Color = row.get("color", line)
		var base: float = y + step * 0.68
		if bool(row.get("header", false)):
			var label: String = str(row["label"])
			_text(canvas, font, label, Vector2(left, base), HudText.of(GROUP_PX) * s, color, right - left)
			var label_w: float = GameFonts.line_width(font, label, maxi(roundi(HudText.of(GROUP_PX) * s), MIN_TEXT_PX))
			var count: String = str(row.get("count", ""))
			_text(canvas, font, count, Vector2(left + label_w + 10.0 * s, base), HudText.of(CLASS_PX) * s, Color(color, 0.7), 80.0 * larger * s)
			var rule_x: float = left + label_w + 10.0 * s + GameFonts.line_width(font, count, maxi(roundi(HudText.of(CLASS_PX) * s), MIN_TEXT_PX)) + 14.0 * s
			canvas.draw_line(Vector2(rule_x, y + step * 0.45), Vector2(right, y + step * 0.45), Color(color, 0.45), maxf(1.0 * s, 1.0))
		else:
			if index == lit:
				drawn_highlight = Rect2(Vector2(left - 8.0 * s, y + 2.0 * s), Vector2(right - left + 2.0 * s, step - 4.0 * s))
				canvas.draw_rect(drawn_highlight, Color(color, 0.36), true)
				canvas.draw_rect(drawn_highlight, Color(color, 0.9), false, maxf(1.0 * s, 1.0))
				canvas.draw_rect(Rect2(drawn_highlight.position, Vector2(5.0 * s, drawn_highlight.size.y)), color, true)
				color = color.lerp(Color.WHITE, 0.3)
			if _is_selected(row):
				var tip := Vector2(name_x - 6.0 * s, y + step * 0.5)
				canvas.draw_colored_polygon(PackedVector2Array([tip + Vector2(-8.0, -6.0) * s, tip, tip + Vector2(-8.0, 6.0) * s]), color)
			_text(canvas, font, str(row.get("label", "")), Vector2(name_x, base), HudText.of(NAME_PX) * s, color, class_x - name_x - 12.0 * s)
			var what: String = str(row.get("class", ""))
			_text(canvas, font, what if not what.is_empty() else "-", Vector2(class_x, base), HudText.of(CLASS_PX) * s, Color(color, 0.8),
					range_x - range_room - class_x)
			_text_right(canvas, font, str(row.get("sub", "")), Vector2(range_x, base), HudText.of(RANGE_PX) * s, color)
		y += step
	_scroll_bar(canvas, panel, s)
	var hint_at := Vector2(panel.get_center().x, panel.end.y + (34.0 + HINT_LOWER_PX * (larger - 1.0)) * s)
	var plate: Rect2 = RadialMenuView.lines_plate(size, font, hint, hint_at, HudText.of(RadialMenuView.HINT_PX) * s, s)
	canvas.draw_rect(plate, Color(0.0, 0.0, 0.0, RadialMenuView.PLATE_ALPHA), true)
	_centred(canvas, font, hint, Vector2(plate.get_center().x, hint_at.y), HudText.of(RadialMenuView.HINT_PX) * s, line)
	drawn_panel = panel
	draws += 1


func _is_selected(row: Dictionary) -> bool:
	var source: Variant = row.get("source")
	return selected_id != 0 and source is TargetInfo and (source as TargetInfo).id == selected_id


# Where the window is in a list longer than it.
func _scroll_bar(canvas: Control, panel: Rect2, s: float) -> void:
	var total: int = list.rows.size()
	if total <= list.window:
		return
	var line: Color = Factions.HUD_LINE_COLOR
	var x: float = panel.end.x - 8.0 * s
	var top: float = panel.position.y + HEAD_PX * HudText.larger() * s
	var bottom: float = panel.end.y - 12.0 * s
	canvas.draw_line(Vector2(x, top), Vector2(x, bottom), Color(line, 0.18), maxf(4.0 * s, 2.0))
	var t0: float = top + (bottom - top) * float(list.first) / float(total)
	var t1: float = top + (bottom - top) * float(mini(total, list.first + list.window)) / float(total)
	canvas.draw_line(Vector2(x, t0), Vector2(x, t1), Color(line, 0.75), maxf(6.0 * s, 3.0))


# One line from `at` (its baseline's left end), shrunk and then cut with an ellipsis to fit `room`.
func _text(canvas: Control, font: Font, text: String, at: Vector2, px: float, color: Color, room: float) -> void:
	if text.is_empty():
		return
	var fitted: Array = fit_text(font, text, px, room)
	GameFonts.draw_shadowed(canvas, font, at, fitted[0], fitted[1], color)
	drawn_lines.append(fitted[0])


func _text_right(canvas: Control, font: Font, text: String, at: Vector2, px: float, color: Color) -> void:
	var size: int = maxi(roundi(px), MIN_TEXT_PX)
	_text(canvas, font, text, at - Vector2(GameFonts.line_width(font, text, size), 0.0), px, color, INF)


func _centred(canvas: Control, font: Font, text: String, middle: Vector2, px: float, color: Color) -> void:
	var size: int = maxi(roundi(px), MIN_TEXT_PX)
	_text(canvas, font, text, middle - Vector2(GameFonts.line_width(font, text, size) * 0.5, -float(size) * 0.35), px, color, INF)


## `[text, px]`: `text` at `px`, or smaller down to `MIN_TEXT_SHARE` of it, or cut with an ellipsis, so it fits `room`.
static func fit_text(font: Font, text: String, px: float, room: float) -> Array:
	var size: int = maxi(roundi(px), MIN_TEXT_PX)
	return HudText.fit(font, text, size, room, maxi(int(float(size) * MIN_TEXT_SHARE / HudText.larger()), MIN_TEXT_PX))


## The control the list draws on, full window.
class ListCanvas extends Control:
	var view: TargetListView = null

	func _draw() -> void:
		if view != null:
			view.paint(self)
