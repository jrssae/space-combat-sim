class_name RadialMenuView
extends CanvasLayer
## Draws a `RadialMenu` (architecture §18.19, M5-T25): the ring vertically centred at the left side (`RadialLayout`), the
## highlighted slice lit, each entry's label and second line in its colour (an empty one's dimmed), the stick's pointer in the hub, the page's
## heading at the top and a hint under the ring. It runs while the game is paused, and only while it shows: closed, it is
## hidden and does not process. Above the HUD (40) and the comms menu (42), below the debug overlay (50) and the pause menu
## (60). The focus pull (T44, `FocusPullView`, layer 44) blurs and dims everything under it while the menu shows.

const LAYER: int = 45
const HUB_COLOR: Color = Color(0.0, 0.0, 0.0, 0.6)
const PLATE_ALPHA: float = 0.72
## Text sizes at 1080 px high by default: larger text comes with a larger ring (`RadialLayout`), smaller text (`HudText`) is smaller on the same one.
const LABEL_PX: float = 22.0
const SUB_PX: float = 18.0
const HEADING_PX: float = 26.0
const HINT_PX: float = 20.0
const MIN_TEXT_PX: int = 9
## A line too wide for its slice goes onto two, then shrinks to this size, and only then is cut.
const LEAST_PX: float = 14.0
## From one line's middle to the next, as a share of their size, and how solid an empty entry is, and one the pilot points at.
const LINE_STEP: float = 1.12
const EMPTY_ALPHA: float = 0.55
const EMPTY_LIT_ALPHA: float = 0.8
## A label stays this far off the hub, the rim and the vertical spoke, share of the ring's radius.
const LABEL_MARGIN: float = 0.03
## The plate behind the lines under the ring reaches this far past them.
const HINT_PAD_PX: Vector2 = Vector2(16.0, 9.0)

var menu: RadialMenu = null
## The direction last pointed (x right, y up, 0..1): the pointer in the hub.
var pointer: Vector2 = Vector2.ZERO
## The line under the ring: what select and back do on this page.
var hint: String = ""
## The ring sits at the right side instead (T43's panel then takes the left).
var right_side: bool = false
## A list shows in the ring's place (the target menu's "more" list): the ring is not drawn, the focus pull stays.
var ring_hidden: bool = false

## What the last draw put on screen (tests read it).
var drawn_centre: Vector2 = Vector2.ZERO
var drawn_radius: float = 0.0
var drawn_labels: Array[String] = []
var drawn_heading: String = ""
var drawn_plate: Rect2 = Rect2()
var draws: int = 0

var _canvas: RingCanvas = null
var _focus: FocusPullView = null


func _ready() -> void:
	layer = LAYER
	process_mode = Node.PROCESS_MODE_ALWAYS
	_canvas = RingCanvas.new()
	_canvas.name = "RingCanvas"
	_canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	_canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_canvas.view = self
	add_child(_canvas)
	# A sibling, not a child: it must go on easing back after this layer hides.
	_focus = FocusPullView.new()
	_focus.name = "FocusPull"
	if get_parent() != null:
		get_parent().add_child.call_deferred(_focus)
	else:
		add_child(_focus)
	set_showing(false)


func _exit_tree() -> void:
	if _focus != null and is_instance_valid(_focus) and _focus.get_parent() != self:
		_focus.queue_free()


## Shows or hides the layer; hidden, it does no work at all.
func set_showing(showing: bool) -> void:
	visible = showing
	set_process(showing)
	if _focus != null:
		_focus.set_open(showing)
	if showing:
		refresh()


## The focus pull's eased amount now, 0..1 (0 sharp).
func focus_amount() -> float:
	return _focus.amount() if _focus != null else 0.0


## The model changed (a new highlight, a new page): draw it.
func refresh() -> void:
	if _canvas != null:
		_canvas.queue_redraw()


func _process(_delta: float) -> void:
	refresh()  # the window may resize under an open menu


## Draws the menu on `canvas`. Called from the canvas's `_draw`.
func paint(canvas: Control) -> void:
	drawn_labels = []
	if menu == null or not menu.is_open() or ring_hidden:
		return
	var size: Vector2 = canvas.size
	var outer: float = RadialLayout.outer_radius(size)
	var inner: float = RadialLayout.inner_radius(size)
	var at: Vector2 = RadialLayout.centre(size, right_side)
	var s: float = outer / RadialLayout.OUTER_PX
	var count: int = menu.slice_count()
	var tint: Color = menu.color()
	var rim := Color(tint.r, tint.g, tint.b, 0.55)
	var font: Font = HudPainter.font()
	canvas.draw_circle(at, outer, Color(tint.r * 0.08, tint.g * 0.08, tint.b * 0.08, PLATE_ALPHA))
	canvas.draw_circle(at, inner, HUB_COLOR)
	var slots: Array[Dictionary] = menu.slots()
	var lit: int = menu.highlight()
	if lit >= 0:
		var lit_color: Color = slots[lit].get("color", tint)
		var polygon: PackedVector2Array = RadialLayout.slice_polygon(at, inner, outer, lit, count)
		canvas.draw_colored_polygon(polygon, Color(lit_color.r, lit_color.g, lit_color.b, 0.36))
		polygon.append(polygon[0])
		canvas.draw_polyline(polygon, lit_color, maxf(3.0 * s, 1.5), true)
	canvas.draw_arc(at, outer, 0.0, TAU, 96, rim, maxf(2.0 * s, 1.0), true)
	canvas.draw_arc(at, inner, 0.0, TAU, 64, rim, maxf(2.0 * s, 1.0), true)
	for i: int in (count if count > 1 else 0):
		var line: PackedVector2Array = RadialLayout.spoke(at, inner, outer, i, count)
		canvas.draw_line(line[0], line[1], rim, maxf(2.0 * s, 1.0), true)
	var room: float = label_room(size, count)
	for i: int in count:
		_draw_entry(canvas, font, slots[i], i == lit, RadialLayout.label_pos(Vector2.ZERO, RadialLayout.label_radius(size), i, count), at, s, room, tint)
		drawn_labels.append(str(slots[i].get("label", "")))
	# The stick in the hub.
	var line_color: Color = Factions.HUD_LINE_COLOR
	canvas.draw_line(at, RadialLayout.pointer_tip(at, inner, pointer), line_color, maxf(3.0 * s, 1.5), true)
	canvas.draw_circle(at, maxf(6.0 * s, 2.5), line_color)
	drawn_heading = menu.title().to_upper()
	var hs: float = RadialLayout.scale_for(size)
	centred(canvas, font, drawn_heading, Vector2(size.x * 0.5, RadialLayout.HEADING_Y_PX * hs), HudText.of(HEADING_PX) * hs, line_color, size.x)
	var under: Array[Array] = [[hint, on_ring(HINT_PX) * s, RadialLayout.line_below(size, false)]]
	var detail: String = str(menu.highlighted().get("detail", ""))
	if not detail.is_empty():
		under.append([detail, on_ring(SUB_PX) * s, RadialLayout.line_below(size, true)])
	drawn_plate = Rect2()
	for line: Array in under:
		drawn_plate = lines_plate(canvas.size, font, line[0], at + Vector2(0.0, outer + float(line[2])), line[1], s, drawn_plate)
	canvas.draw_rect(drawn_plate, Color(0.0, 0.0, 0.0, PLATE_ALPHA), true)
	for line: Array in under:
		centred(canvas, font, line[0], Vector2(drawn_plate.get_center().x, at.y + outer + float(line[2])), line[1], line_color, drawn_plate.size.x)
	drawn_centre = at
	drawn_radius = outer
	draws += 1


# An entry's label over its second line, both round `middle` (from the ring's center `at`).
func _draw_entry(canvas: Control, font: Font, slot: Dictionary, lit: bool, middle: Vector2, at: Vector2, s: float, room: float, tint: Color) -> void:
	var color: Color = slot.get("color", tint)
	if lit:
		color = color.lerp(Color.WHITE, 0.35)
	if bool(slot.get("empty", false)):
		color.a *= EMPTY_LIT_ALPHA if lit else EMPTY_ALPHA
	for row: Array in label_rows(font, canvas.size, str(slot.get("label", "")), str(slot.get("sub", "")), middle, s, room):
		var line_color: Color = color if row[2] == LABEL_PX else Color(color, 0.9 * color.a)
		var box: Rect2 = row[3]
		GameFonts.draw_shadowed(canvas, font, at + Vector2(box.position.x, box.get_center().y + float(row[1]) * 0.35), row[0], row[1], line_color)


## An entry's label and second line laid out in at most `room` round `middle`, both from the ring's center: rows of
## `[text, px, LABEL_PX or SUB_PX, its box]`. They keep between the hub and the rim: a line too long for that wraps.
static func label_rows(font: Font, size: Vector2, label: String, sub: String, middle: Vector2, s: float, room: float) -> Array[Array]:
	var rows: Array[Array] = []
	var height: float = on_ring(LABEL_PX) * s
	var span := Vector2.ZERO
	for tried: int in 2:  # how tall the block is depends on what wraps, and the room on how tall it is
		span = label_span(size, middle, height)
		rows = []
		height = 0.0
		for part: Array in [[label, LABEL_PX], [sub, SUB_PX]]:
			if str(part[0]).is_empty():
				continue
			var fitted: Array = fit_lines(font, part[0], on_ring(part[1]) * s, LEAST_PX * s, minf(room, span.y - span.x))
			var step: float = float(fitted[1]) * LINE_STEP
			for line: String in fitted[0]:
				rows.append([line, fitted[1], part[1], Rect2(0.0, height, GameFonts.line_width(font, line, fitted[1]), step)])
				height += step
	var widest: float = 0.0
	for row: Array in rows:
		widest = maxf(widest, (row[3] as Rect2).size.x)
	var x: float = clampf(middle.x, span.x + widest * 0.5, maxf(span.y - widest * 0.5, span.x + widest * 0.5))
	for row: Array in rows:
		var box: Rect2 = row[3]
		row[3] = Rect2(x - box.size.x * 0.5, middle.y - height * 0.5 + box.position.y, box.size.x, box.size.y)
	return rows


## The size on a ring of scale 1 of a text that is `size` by default: a larger ring enlarges its texts itself.
static func on_ring(size: float) -> float:
	return HudText.of(size, 1.0)


## The room across for a block `height` tall centered on `middle` (from the ring's center): `(left end, right end)`, between the hub and
## the rim on its own side, or from rim to rim for one right over or under the hub.
static func label_span(size: Vector2, middle: Vector2, height: float) -> Vector2:
	var outer: float = RadialLayout.outer_radius(size)
	var inner: float = RadialLayout.inner_radius(size)
	var margin: float = outer * LABEL_MARGIN
	var far: float = absf(middle.y) + height * 0.5
	var near: float = maxf(absf(middle.y) - height * 0.5, 0.0)
	var rim: float = maxf(sqrt(maxf(outer ** 2 - far ** 2, 0.0)) - margin, 0.0)
	if absf(middle.x) < 1.0:
		return Vector2(-rim, rim)
	var hub: float = minf(sqrt(maxf(inner ** 2 - near ** 2, 0.0)) + margin, rim)
	return Vector2(hub, rim) if middle.x > 0.0 else Vector2(-rim, -hub)


## `[lines, px]`: `text` meant for `px` in `room`: whole on one line, else on two, broken where they come out most even, else smaller down to
## `least`, and only then cut with an ellipsis.
static func fit_lines(font: Font, text: String, px: float, least: float, room: float) -> Array:
	var size: int = maxi(roundi(px), MIN_TEXT_PX)
	var lines := PackedStringArray([text])
	if GameFonts.line_width(font, text, size) > room:
		var best: float = INF
		var from: int = text.find(" ")
		while from >= 0:
			var broken := PackedStringArray([text.left(from).strip_edges(), text.substr(from + 1).strip_edges()])
			var widest: float = maxf(GameFonts.line_width(font, broken[0], size), GameFonts.line_width(font, broken[1], size))
			if widest < best:
				best = widest
				lines = broken
			from = text.find(" ", from + 1)
	var smallest: int = size
	for line: String in lines:
		smallest = mini(smallest, int(GameFonts.fit(font, line, size, room, maxi(roundi(least), MIN_TEXT_PX))[1]))
	for i: int in lines.size():
		lines[i] = GameFonts.fit(font, lines[i], smallest, room, smallest)[0]
	return [lines, smallest]


## How wide a label or its second line may be on a ring of `count` in a window of `size`: its slice where the labels stand.
static func label_room(size: Vector2, count: int) -> float:
	return 2.0 * RadialLayout.label_radius(size) * sin(PI / float(maxi(count, 2))) * 0.92


## The plate behind a line of `px` centered on `middle` with a ring's scale `s`, moved inside the window, and grown to hold `with` (a plate for
## the lines over it).
static func lines_plate(window: Vector2, font: Font, text: String, middle: Vector2, px: float, s: float, with: Rect2 = Rect2()) -> Rect2:
	var pad: Vector2 = HINT_PAD_PX * s
	var size := Vector2(GameFonts.line_width(font, text, maxi(roundi(px), MIN_TEXT_PX)), px) + pad * 2.0
	size.x = minf(size.x, window.x)
	var plate := Rect2(middle - size * 0.5, size)
	if with.size != Vector2.ZERO:
		plate = plate.merge(with)
	plate.position.x = clampf(plate.position.x, 0.0, maxf(window.x - plate.size.x, 0.0))
	return plate


## One line centered on `middle`, cut to fit `room`.
static func centred(canvas: Control, font: Font, text: String, middle: Vector2, px: float, color: Color, room: float) -> void:
	var size: int = maxi(roundi(px), MIN_TEXT_PX)
	var shown: String = GameFonts.fit(font, text, size, room, size)[0]
	GameFonts.draw_shadowed(canvas, font, middle + Vector2(-GameFonts.line_width(font, shown, size) * 0.5, float(size) * 0.35), shown, size, color)


## The control the ring draws on, full window.
class RingCanvas extends Control:
	var view: RadialMenuView = null

	func _draw() -> void:
		if view != null:
			view.paint(self)
