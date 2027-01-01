class_name HudMarksPainter
extends RefCounted
## The marks of `HudPainter` that line up with the world: the boresight and the direction of travel, the target's box, lead and label, the
## waypoint, far capitals and the hull bars a tender's pilot sees.

const LINE_COLOR: Color = HudLayout.LINE_COLOR
## An arrow to something off screen, px, and how wide it opens from its tip, rad.
const ARROW_PX: float = 24.0
const ARROW_OPENS: float = 2.75
## How far in from its back the arrow is notched, share of its size: a plain triangle would read the same turned by a third.
const ARROW_NOTCH: float = 0.35
## Where to aim: white, a circle, so it is neither the waypoint's diamond nor a part of the target's box.
const LEAD_COLOR: Color = Color.WHITE
const LEAD_PX: float = 10.0
const HIT_COLOR: Color = Color(1.0, 0.22, 0.12)
const HIT_ARC_PX: float = 9.0
## In the chase view a light line this wide goes round the arc, so it stands apart from a target's red box behind it.
const HIT_LINE_PX: float = 1.5
const HIT_LINE_COLOR: Color = Color(1.0, 0.92, 0.88)
## A mark's dark edge is this much wider than its line.
const EDGE_WIDER: float = 2.2
## Text sizes by default (`HudText`): a target's name line, what stands under it, and the smaller lines.
const NAME_PX: float = 18.0
const LINE_PX: float = 17.0
const NOTE_PX: float = 15.0
const FAR_PX: float = 14.0
const WORD_PX: float = 13.0
## The gap round a mark before its label, and between a label's rows.
const LABEL_GAP_PX: float = 8.0
const ROW_GAP_PX: float = 7.0
const LABEL_BAR_PX: float = 6.0
## The plate behind a label, dark enough for red text over a lit planet, and how far it reaches past the rows.
const LABEL_PLATE: Color = Color(0.0, 0.0, 0.0, 0.8)
const LABEL_PAD_PX: float = 4.0
const LABEL_SHARE: float = 0.34
const MIN_BAR_PX: float = 60.0
const MAX_BAR_PX: float = 160.0
const CUE_BAR_PX: float = 120.0
## A dash of an unlocked target's box: a share of its side, between the least and the most, layout px.
const DASH_SHARE: float = 1.0 / 12.0
const DASH_LEAST_PX: float = 4.0
const DASH_MOST_PX: float = 12.0
## An arm of a locked target's brackets: a share of the box's side, at least this long.
const BRACKET_SHARE: float = 0.28
const BRACKET_LEAST_PX: float = 8.0
## Half as wide as the mark on a picked part is, and as the waypoint's diamond.
const PART_PX: float = 7.0
const WAYPOINT_PX: float = 12.0
## The boresight's four ticks, from and to this far from its middle.
const BORESIGHT_FROM_PX: float = 4.0
const BORESIGHT_TO_PX: float = 14.0
## The marker of the way the ship flies: its circle, how far its wings and its fin reach past that, its name's place off the circle, and how far
## out the cross in a backward one goes, share of the circle.
const VELOCITY_PX: float = 11.0
const VELOCITY_WING_PX: float = 10.0
const VELOCITY_FIN_PX: float = 8.0
const VELOCITY_NAME_OFF_PX := Vector2(4.0, -2.0)
const VELOCITY_CROSS_SHARE: float = 0.7
## A far capital's hexagon, half its size on the hull and at the view's border; its class's baseline over it and its range's under it; and the
## chevron that points the way: how far out, how long its sides are and how wide it opens, rad.
const CAPITAL_HALF_PX := Vector2(16.0, 7.0)
const CAPITAL_EDGE_HALF_PX := Vector2(11.0, 5.0)
const CAPITAL_LABEL_UP_PX: float = 7.0
const CAPITAL_RANGE_DOWN_PX: float = 17.0
const CHEVRON_OUT_PX: float = 24.0
const CHEVRON_PX: float = 9.0
const CHEVRON_OPENS: float = 2.5
## The word that names what sets a hull bar, off the bar's lower right corner.
const REPAIR_WORD_OFF_PX := Vector2(6.0, 2.0)

var _brush: HudBrush = null
var _canvas: CanvasItem = null
# What this picture's marks and labels have taken of the view so far.
var _taken: Array[Rect2] = []
# The widest a label's line gets, px: with larger text it is drawn smaller before it covers more of the view.
var _widest: float = INF


## One row of a label: a line of text, or a gauge as tall as the row.
class Row extends RefCounted:
	var text: String = ""
	var px: float = 0.0
	var color: Color = Color.WHITE
	var size: Vector2 = Vector2.ZERO
	## Draws the row's gauge into its rect; unset for text.
	var gauge: Callable = Callable()


func _init(brush: HudBrush) -> void:
	_brush = brush
	_canvas = brush.canvas


## Draws the marks of `items`, from `f`.
func paint(f: HudFrame, items: Array[StringName], s: float, w: float) -> void:
	_taken = f.keep_clear.duplicate()
	_widest = LABEL_SHARE * f.view_area.size.x
	if items.has(HudSurface.BORESIGHT):
		_boresight(f, s, w)
	if items.has(HudSurface.VELOCITY):
		_velocity(f, s, w)
	if items.has(HudSurface.TARGET_MARKS):
		_target(f, s, w, items.has(HudSurface.TARGET_LABEL))
	if items.has(HudSurface.WAYPOINT):
		_waypoint(f, s, w)
	if items.has(HudSurface.CAPITALS):
		_capitals(f, s, w)
	if items.has(HudSurface.REPAIRS):
		_repairs(f, s, w)
	if items.has(HudSurface.HIT):  # last, so that no label's plate covers an arc
		_hits(f, s, w)


func _brackets(rect: Rect2, color: Color, w: float, arm: float) -> void:
	var tl: Vector2 = rect.position
	var br: Vector2 = rect.end
	var tr := Vector2(br.x, tl.y)
	var bl := Vector2(tl.x, br.y)
	for corner: Array in [[tl, Vector2(arm, 0.0), Vector2(0.0, arm)], [tr, Vector2(-arm, 0.0), Vector2(0.0, arm)],
			[bl, Vector2(arm, 0.0), Vector2(0.0, -arm)], [br, Vector2(-arm, 0.0), Vector2(0.0, -arm)]]:
		_stroke(PackedVector2Array([corner[0] + corner[1], corner[0], corner[0] + corner[2]]), color, w)


# A stealthy enemy without a lock: the box in dashes, each side starting and ending on one so its corners are whole.
func _dashed_box(rect: Rect2, color: Color, s: float, w: float) -> void:
	var side: float = rect.size.x
	var count: int = maxi(roundi((side / clampf(side * DASH_SHARE, DASH_LEAST_PX * s, DASH_MOST_PX * s) + 1.0) * 0.5), 2)
	var dash: float = side / float(2 * count - 1)
	var lines := PackedVector2Array()
	for i: int in count:
		var from: float = dash * float(2 * i)
		for across: float in [0.0, side]:
			lines.append_array([rect.position + Vector2(from, across), rect.position + Vector2(from + dash, across),
					rect.position + Vector2(across, from), rect.position + Vector2(across, from + dash)])
	_strokes(lines, color, w)


# A navigation target's mark: a diamond, so a gate or a bay never reads as a ship.
func _nav_diamond(rect: Rect2, color: Color, w: float) -> void:
	_diamond(rect.get_center(), rect.size.x * 0.5, color, w)
	var tick := Vector2(rect.size.x * 0.1, 0.0)
	_stroke(PackedVector2Array([rect.get_center() - tick, rect.get_center() + tick]), color, w * 0.75)


func _diamond(c: Vector2, r: float, color: Color, w: float) -> void:
	_stroke(PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0),
			c + Vector2(0.0, -r)]), color, w)


# --- boresight, velocity marker -----------------------------------------------------------------------------


func _boresight(f: HudFrame, s: float, w: float) -> void:
	if not f.boresight_visible:
		return
	var lines := PackedVector2Array()
	for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		lines.append_array([f.boresight_pos + d * BORESIGHT_FROM_PX * s, f.boresight_pos + d * BORESIGHT_TO_PX * s])
	_strokes(lines, LINE_COLOR, w)


# A red arc toward each attacker, fading as the hit does.
func _hits(f: HudFrame, s: float, w: float) -> void:
	for arc: Vector3 in f.hit_arcs:
		var from: float = arc.x - arc.y
		var to: float = arc.x + arc.y
		var thick: float = HIT_ARC_PX * s
		var line: float = 0.0 if f.cockpit else maxf(HIT_LINE_PX * s, 1.0)
		_canvas.draw_arc(f.hit_centre, f.hit_radius_px, from, to, 32, Color(HudBrush.SHADOW, HudBrush.SHADOW.a * arc.z), thick + 2.0 * (w + line))
		if line > 0.0:
			var past: float = line / f.hit_radius_px
			var light := Color(HIT_LINE_COLOR, arc.z)
			_canvas.draw_arc(f.hit_centre, f.hit_radius_px, from - past, to + past, 32, light, thick + 2.0 * line)
			if _brush.record_text:
				_brush.note(&"hit_line", Rect2(f.hit_centre, Vector2.ZERO).grow(f.hit_radius_px + thick * 0.5 + line), light)
		_canvas.draw_arc(f.hit_centre, f.hit_radius_px, from, to, 32, Color(HIT_COLOR, arc.z), thick)
		if _brush.record_text:
			_brush.note(&"hit", Rect2(f.hit_centre, Vector2.ZERO).grow(f.hit_radius_px), Color(HIT_COLOR, arc.z))


func _velocity(f: HudFrame, s: float, w: float) -> void:
	if not f.velocity_visible:
		return
	var v: Vector2 = f.velocity_pos
	var r: float = VELOCITY_PX * s
	_ring(v, r, LINE_COLOR, w)
	# Named, so it is clear these show the direction of travel (a fixed direction in space), not a position on the ship.
	_brush.text("RETRO" if f.retrograde else "PRO", v + Vector2(r, -r) + VELOCITY_NAME_OFF_PX * s, HudText.of(WORD_PX) * s, LINE_COLOR)
	if f.retrograde:
		var k: Vector2 = Vector2(r, r) * VELOCITY_CROSS_SHARE
		_strokes(PackedVector2Array([v - k, v + k, v + Vector2(-k.x, k.y), v + Vector2(k.x, -k.y)]), LINE_COLOR, w)
	else:
		var wing: float = r + VELOCITY_WING_PX * s
		_strokes(PackedVector2Array([v + Vector2(r, 0.0), v + Vector2(wing, 0.0), v - Vector2(r, 0.0), v - Vector2(wing, 0.0),
				v - Vector2(0.0, r), v - Vector2(0.0, r + VELOCITY_FIN_PX * s)]), LINE_COLOR, w)


# --- target ---------------------------------------------------------------------------------------------------


func _target(f: HudFrame, s: float, w: float, labelled: bool) -> void:
	if not f.target_present:
		return
	var color: Color = f.target_color
	if f.target_on_screen:
		var mark: Rect2 = f.target_box
		if f.target_nav:
			mark = mark.grow(mark.size.x * 0.5 * (HudLayout.NAV_GROW - 1.0))
			_nav_diamond(mark, color, w)
		elif not f.target_locked:
			_dashed_box(mark, color, s, w)
		else:
			_brackets(mark, color, w, maxf(BRACKET_LEAST_PX * s, mark.size.x * BRACKET_SHARE))
		if labelled:
			_target_label(f, mark, s, w)
		_taken.append(mark)
	elif f.edge_arrow_visible:
		_arrow(f.edge_arrow_pos, f.edge_arrow_angle, color, s, w, true)
		if labelled or f.edge_arrow_named:
			var rows: Array[Row] = [_line("%s  %s" % [f.target_name, HudReadouts.target_range_line(f)], HudText.of(LINE_PX) * s, color)]
			if f.cue_present:
				rows.append(_line(f.cue_text, HudText.of(NOTE_PX) * s, f.cue_color))
			_label(rows, _arrow_rect(f.edge_arrow_pos, s), f, s, true)
	if f.subsystem_marker_visible:
		_subsystem_marker(f.subsystem_marker_pos, f.subsystem_color, s, w)
	if f.lead_visible:
		_ring(f.lead_pos, LEAD_PX * s, LEAD_COLOR, w)
		_canvas.draw_circle(f.lead_pos, 1.5 * w, HudBrush.SHADOW)
		_canvas.draw_circle(f.lead_pos, w, LEAD_COLOR)


# What the target is and who gives the lock over its mark, its name, range, hull, picked part and approach under it; all of it together
# beside the mark where one of the two has no room.
func _target_label(f: HudFrame, mark: Rect2, s: float, w: float) -> void:
	var over: Array[Row] = []
	var who: String = HudReadouts.target_who_line(f)
	if not who.is_empty():
		over.append(_line(who, HudText.of(NOTE_PX) * s, f.target_color))
	var under: Array[Row] = [_line("%s  %s" % [f.target_name, HudReadouts.target_range_line(f)], HudText.of(NAME_PX) * s, f.target_color)]
	var bar_px: float = clampf(mark.size.x, MIN_BAR_PX * s, MAX_BAR_PX * s)
	if f.target_hull >= 0.0:
		under.append(_gauge(Vector2(bar_px, LABEL_BAR_PX * s), func(rect: Rect2) -> void:
			_brush.bar(rect, f.target_hull, f.target_color, w, f.target_healable)
			if not f.target_hull_word.is_empty():
				_brush.text(f.target_hull_word, rect.end + Vector2(6.0, 1.0) * s, HudText.of(WORD_PX) * s, f.target_hull_word_color)))
	if not f.subsystem_line.is_empty():
		under.append(_line(f.subsystem_line, HudText.of(NOTE_PX) * s, f.subsystem_color))
	if f.cue_present:
		under.append(_line(f.cue_text, HudText.of(LINE_PX) * s, f.cue_color))
		under.append(_gauge(Vector2(maxf(bar_px, CUE_BAR_PX * s), LABEL_BAR_PX * s), func(rect: Rect2) -> void: _brush.cue_bar(rect, f, w)))
	var gap: float = LABEL_GAP_PX * s
	var over_size: Vector2 = _size_of(over, s)
	var above := Rect2(Vector2(mark.position.x, mark.position.y - gap - over_size.y), over_size)
	var below := Rect2(Vector2(mark.position.x, mark.end.y + gap), _size_of(under, s))
	var area: Rect2 = _label_area(f, s)
	if area.encloses(above) and area.encloses(below) and HudPlacing.is_free(above, _taken) and HudPlacing.is_free(below, _taken):
		_draw_rows(over, above, s, false)
		_draw_rows(under, below, s, false)
		return
	over.append_array(under)
	_label(over, mark, f, s, false)


# `rows` where there is room for them round `mark`: under it when that is free.
func _label(rows: Array[Row], mark: Rect2, f: HudFrame, s: float, centred: bool) -> void:
	var at: Rect2 = HudPlacing.beside(mark, _size_of(rows, s), LABEL_GAP_PX * s, _label_area(f, s), _taken, centred)
	if HudText.scale > 1.0 and not HudPlacing.is_free(at, _taken):
		at = HudPlacing.nearest_free(at, _label_area(f, s), _taken)
	_draw_rows(rows, at, s, centred)


static func _label_area(f: HudFrame, s: float) -> Rect2:
	return f.view_area.grow(-HudLayout.VIEW_MARGIN_PX * s)


func _line(text: String, px: float, color: Color) -> Row:
	var row := Row.new()
	row.text = text
	row.px = _brush.size_in(text, px, _widest)
	row.color = color
	row.size = Vector2(_brush.width_of(text, row.px), HudBrush.CAP_HEIGHT * float(HudBrush.px_of(row.px)))
	return row


static func _gauge(size: Vector2, draw: Callable) -> Row:
	var row := Row.new()
	row.size = size
	row.gauge = draw
	return row


static func _size_of(rows: Array[Row], s: float) -> Vector2:
	var size := Vector2(0.0, ROW_GAP_PX * HudText.larger() * s * float(maxi(rows.size() - 1, 0)))
	for row: Row in rows:
		size = Vector2(maxf(size.x, row.size.x), size.y + row.size.y)
	return size


func _draw_rows(rows: Array[Row], at: Rect2, s: float, centred: bool) -> void:
	if rows.is_empty():
		return
	_taken.append(at)
	var plate: Rect2 = at.grow(LABEL_PAD_PX * s)
	_canvas.draw_rect(plate, LABEL_PLATE, true)
	if _brush.record_text:
		_brush.note(&"plate", plate, LABEL_PLATE)
	var y: float = at.position.y
	for row: Row in rows:
		var x: float = at.get_center().x - row.size.x * 0.5 if centred else at.position.x
		if row.gauge.is_valid():
			row.gauge.call(Rect2(Vector2(x, y), row.size))
		else:
			_brush.text(row.text, Vector2(x, y + row.size.y), row.px, row.color)
		y += row.size.y + ROW_GAP_PX * HudText.larger() * s


# An arrowhead at `p` pointing along `angle`: filled for the target, open for the waypoint.
func _arrow(p: Vector2, angle: float, color: Color, s: float, w: float, filled: bool) -> void:
	var size: float = ARROW_PX * s
	var points: PackedVector2Array = arrow_points(p, angle, size)
	var outline: PackedVector2Array = points.duplicate()
	outline.append(points[0])
	_stroke(outline, color, w)
	if filled:
		_canvas.draw_colored_polygon(points, color)


## An arrowhead's outline: one back corner, its tip, the other back corner and the notch between them.
static func arrow_points(p: Vector2, angle: float, size: float) -> PackedVector2Array:
	var tip: Vector2 = p + Vector2.from_angle(angle) * size * 0.5
	return PackedVector2Array([tip + Vector2.from_angle(angle + ARROW_OPENS) * size, tip, tip + Vector2.from_angle(angle - ARROW_OPENS) * size,
			tip - Vector2.from_angle(angle) * size * (1.0 - ARROW_NOTCH)])


static func _arrow_rect(p: Vector2, s: float) -> Rect2:
	return Rect2(p, Vector2.ZERO).grow(ARROW_PX * s * 0.7)


# A square with a cross where the picked subsystem sits on the hull.
func _subsystem_marker(at: Vector2, color: Color, s: float, w: float) -> void:
	var r: float = PART_PX * s
	_stroke(PackedVector2Array([at + Vector2(-r, -r), at + Vector2(r, -r), at + Vector2(r, r), at + Vector2(-r, r), at + Vector2(-r, -r)]), color, w)
	_strokes(PackedVector2Array([at - Vector2(r * 0.5, 0.0), at + Vector2(r * 0.5, 0.0), at - Vector2(0.0, r * 0.5), at + Vector2(0.0, r * 0.5)]), color, w)


# The route's next waypoint: a plain diamond with `NAV n` and the range, or an open arrow at the view's border.
func _waypoint(f: HudFrame, s: float, w: float) -> void:
	if not f.waypoint_present:
		return
	var rows: Array[Row] = [_line("%s  %s" % [f.waypoint_label, HudReadouts.range_text(f.waypoint_range_m)], HudText.of(LINE_PX) * s, f.waypoint_color)]
	if f.waypoint_on_screen:
		var r: float = WAYPOINT_PX * s
		_diamond(f.waypoint_pos, r, f.waypoint_color, w)
		_label(rows, Rect2(f.waypoint_pos, Vector2.ZERO).grow(r), f, s, true)
	elif f.waypoint_edge_visible:
		_arrow(f.waypoint_edge_pos, f.waypoint_edge_angle, f.waypoint_color, s, w, false)
		_label(rows, _arrow_rect(f.waypoint_edge_pos, s), f, s, true)


# Far capitals (M8-T08): a long hexagon, not a fighter's brackets, with the class above and the range below; off screen the same
# glyph at the border with a chevron pointing the way.
func _capitals(f: HudFrame, s: float, w: float) -> void:
	for mark: Dictionary in f.capital_marks:
		var c: Vector2 = mark["pos"]
		var color: Color = mark["color"]
		var range_text: String = HudReadouts.range_text(float(mark["range_m"]))
		if bool(mark["on_screen"]):
			var half: Vector2 = CAPITAL_HALF_PX * s
			_capital_glyph(c, half, color, w)
			_brush.text(String(mark["label"]), c + Vector2(0.0, -half.y - CAPITAL_LABEL_UP_PX * s), HudText.of(NOTE_PX) * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			_brush.text(range_text, c + Vector2(0.0, half.y + CAPITAL_RANGE_DOWN_PX * HudText.larger() * s), HudText.of(NOTE_PX) * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			continue
		var a: float = float(mark["angle"])
		_capital_glyph(c, CAPITAL_EDGE_HALF_PX * s, color, w)
		var tip: Vector2 = c + Vector2.from_angle(a) * CHEVRON_OUT_PX * s
		_stroke(PackedVector2Array([tip + Vector2.from_angle(a + CHEVRON_OPENS) * CHEVRON_PX * s, tip,
				tip + Vector2.from_angle(a - CHEVRON_OPENS) * CHEVRON_PX * s]), color, w)
		var rows: Array[Row] = [_line("%s  %s" % [String(mark["label"]), range_text], HudText.of(FAR_PX) * s, color)]
		_label(rows, _arrow_rect(c, s), f, s, true)


# A hull bar under each damaged ship, with the word for what sets it.
func _repairs(f: HudFrame, s: float, w: float) -> void:
	for mark: RepairMarks.Mark in (f.repair_marks + [f.at_hand] if f.at_hand != null else f.repair_marks):
		_brush.bar(mark.rect, mark.share, mark.color, w, mark.healable)
		if not mark.name.is_empty():
			_brush.text(mark.name, Vector2(mark.rect.get_center().x, mark.rect.position.y - RepairMarks.HAND_NAME_UP_PX * s), HudText.of(NAME_PX) * s, mark.color,
					HORIZONTAL_ALIGNMENT_CENTER)
		if not mark.word.is_empty():
			_brush.text(mark.word, mark.rect.end + REPAIR_WORD_OFF_PX * s, HudText.of(WORD_PX) * s, mark.color)


# A capital's glyph: a hexagon `half` wide and tall each way from `c`, pointed at the sides.
func _capital_glyph(c: Vector2, half: Vector2, color: Color, w: float) -> void:
	var inset: float = half.x - half.y
	_stroke(PackedVector2Array([c + Vector2(-half.x, 0.0), c + Vector2(-inset, -half.y), c + Vector2(inset, -half.y),
			c + Vector2(half.x, 0.0), c + Vector2(inset, half.y), c + Vector2(-inset, half.y), c + Vector2(-half.x, 0.0)]), color, w)


# A line through `points`, and separate lines by pairs of them, each with a dark edge so it reads over anything.
func _stroke(points: PackedVector2Array, color: Color, w: float) -> void:
	_canvas.draw_polyline(points, HudBrush.SHADOW, w * EDGE_WIDER)
	_canvas.draw_polyline(points, color, w)


func _strokes(pairs: PackedVector2Array, color: Color, w: float) -> void:
	_canvas.draw_multiline(pairs, HudBrush.SHADOW, w * EDGE_WIDER)
	_canvas.draw_multiline(pairs, color, w)


func _ring(c: Vector2, r: float, color: Color, w: float) -> void:
	_canvas.draw_arc(c, r, 0.0, TAU, 28, HudBrush.SHADOW, w * EDGE_WIDER)
	_canvas.draw_arc(c, r, 0.0, TAU, 28, color, w)
