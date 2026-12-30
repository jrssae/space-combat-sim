class_name HudMarksPainter
extends RefCounted
## The marks of `HudPainter` that line up with the world: the boresight and the direction of travel, the target's box, lead and label, the
## waypoint, far capitals and the hull bars a tender's pilot sees.

const LINE_COLOR: Color = HudLayout.LINE_COLOR
## A dash of an unlocked target's box: a share of its side, between the least and the most, layout px.
const DASH_SHARE: float = 1.0 / 12.0
const DASH_LEAST_PX: float = 4.0
const DASH_MOST_PX: float = 12.0

var _brush: HudBrush = null
var _canvas: CanvasItem = null


func _init(brush: HudBrush) -> void:
	_brush = brush
	_canvas = brush.canvas


## Draws the marks `surface` lists, from `f`.
func paint(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var items: Array[StringName] = surface.items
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


func _brackets(rect: Rect2, color: Color, w: float, arm: float) -> void:
	var tl: Vector2 = rect.position
	var br: Vector2 = rect.end
	var tr := Vector2(br.x, tl.y)
	var bl := Vector2(tl.x, br.y)
	for corner: Array in [[tl, Vector2(arm, 0.0), Vector2(0.0, arm)], [tr, Vector2(-arm, 0.0), Vector2(0.0, arm)],
			[bl, Vector2(arm, 0.0), Vector2(0.0, -arm)], [br, Vector2(-arm, 0.0), Vector2(0.0, -arm)]]:
		_canvas.draw_line(corner[0], corner[0] + corner[1], color, w)
		_canvas.draw_line(corner[0], corner[0] + corner[2], color, w)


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
	_canvas.draw_multiline(lines, color, w)


# A navigation target's mark (M7-T27): a diamond round its box, so a gate or a bay never reads as a ship. Returns its lowest point.
func _nav_diamond(rect: Rect2, color: Color, w: float) -> float:
	var c: Vector2 = rect.get_center()
	var r: float = rect.size.x * 0.5 * 1.3
	_canvas.draw_polyline(PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0),
			c + Vector2(0.0, -r)]), color, w)
	_canvas.draw_line(c + Vector2(-r * 0.2, 0.0), c + Vector2(r * 0.2, 0.0), color, w * 0.75)
	return c.y + r


# --- boresight, velocity marker -----------------------------------------------------------------------------


func _boresight(f: HudFrame, s: float, w: float) -> void:
	if not f.boresight_visible:
		return
	var c: Vector2 = f.boresight_pos
	var r: float = 14.0 * s
	var gap: float = 4.0 * s
	for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_canvas.draw_line(c + d * gap, c + d * r, LINE_COLOR, w)


func _velocity(f: HudFrame, s: float, w: float) -> void:
	if not f.velocity_visible:
		return
	var v: Vector2 = f.velocity_pos
	var r: float = 11.0 * s
	_canvas.draw_arc(v, r, 0.0, TAU, 28, LINE_COLOR, w)
	# Named, so it is clear these show the direction of travel (a fixed direction in space), not a position on the ship.
	_brush.text("RETRO" if f.retrograde else "PRO", v + Vector2(r + 4.0 * s, -r - 2.0 * s), 13.0 * s, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.8))
	if f.retrograde:
		_canvas.draw_line(v + Vector2(-r, -r) * 0.7, v + Vector2(r, r) * 0.7, LINE_COLOR, w)
		_canvas.draw_line(v + Vector2(-r, r) * 0.7, v + Vector2(r, -r) * 0.7, LINE_COLOR, w)
	else:
		_canvas.draw_line(v + Vector2(r, 0.0), v + Vector2(r + 10.0 * s, 0.0), LINE_COLOR, w)
		_canvas.draw_line(v + Vector2(-r, 0.0), v + Vector2(-r - 10.0 * s, 0.0), LINE_COLOR, w)
		_canvas.draw_line(v + Vector2(0.0, -r), v + Vector2(0.0, -r - 8.0 * s), LINE_COLOR, w)


# --- target ---------------------------------------------------------------------------------------------------


func _target(f: HudFrame, s: float, w: float, labelled: bool) -> void:
	if not f.target_present:
		return
	var color: Color = f.target_color
	var label: String = "%s  %s" % [f.target_name, HudReadouts.target_range_line(f)]
	if f.target_on_screen:
		var box: Rect2 = f.target_box
		var bottom: float = box.end.y
		if f.target_nav:
			bottom = _nav_diamond(box, color, w)
		elif not f.target_locked:
			_dashed_box(box, color, s, w)
		else:
			_brackets(box, color, w, maxf(8.0 * s, box.size.x * 0.28))
		if labelled:
			var above: String = "  ".join(Array([f.target_iff, f.target_lock_note]).filter(func(part: String) -> bool: return not part.is_empty()))
			if not above.is_empty():
				_brush.text(above, Vector2(box.position.x, box.position.y - 8.0 * s), 15.0 * s, color)  # the transponder's answer, and who gives the lock
			_brush.text(label, Vector2(box.position.x, bottom + 20.0 * s), 18.0 * s, color)
			if f.target_hull >= 0.0:
				var bar := Rect2(Vector2(box.position.x, bottom + 27.0 * s), Vector2(maxf(box.size.x, 60.0 * s), 6.0 * s))
				_brush.bar(bar, f.target_hull, color, w, f.target_healable)
				if not f.target_hull_word.is_empty():
					_brush.text(f.target_hull_word, bar.end + Vector2(6.0, 1.0) * s, 13.0 * s, f.target_hull_word_color)
			if not f.subsystem_line.is_empty():
				_brush.text(f.subsystem_line, Vector2(box.position.x, bottom + 46.0 * s), 15.0 * s, f.subsystem_color)
			if f.cue_present:
				_brush.text(f.cue_text, Vector2(box.position.x, bottom + 42.0 * s), 17.0 * s, f.cue_color)
				_brush.cue_bar(Rect2(Vector2(box.position.x, bottom + 49.0 * s), Vector2(maxf(box.size.x, 120.0 * s), 6.0 * s)), f, w)
	elif f.edge_arrow_visible:
		var p: Vector2 = f.edge_arrow_pos
		var a: float = f.edge_arrow_angle
		var size: float = 16.0 * s
		var tip: Vector2 = p + Vector2.from_angle(a) * size
		var left: Vector2 = p + Vector2.from_angle(a + 2.5) * size * 0.8
		var right: Vector2 = p + Vector2.from_angle(a - 2.5) * size * 0.8
		_canvas.draw_colored_polygon(PackedVector2Array([tip, left, right]), Color(color.r, color.g, color.b, 0.85))
		if labelled:
			_brush.text(label, p + Vector2(0.0, 28.0 * s), 17.0 * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			if f.cue_present:
				_brush.text(f.cue_text, p + Vector2(0.0, 48.0 * s), 15.0 * s, f.cue_color, HORIZONTAL_ALIGNMENT_CENTER)
	if f.subsystem_marker_visible:
		_subsystem_marker(f.subsystem_marker_pos, f.subsystem_color, s, w)
	if f.lead_visible:
		var l: Vector2 = f.lead_pos
		var r: float = 9.0 * s
		_canvas.draw_polyline(PackedVector2Array([l + Vector2(0.0, -r), l + Vector2(r, 0.0), l + Vector2(0.0, r), l + Vector2(-r, 0.0), l + Vector2(0.0, -r)]), color, w)


# A square with a cross where the picked subsystem sits on the hull.
func _subsystem_marker(at: Vector2, color: Color, s: float, w: float) -> void:
	var r: float = 7.0 * s
	_canvas.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), color, false, w)
	_canvas.draw_line(at + Vector2(-r * 0.5, 0.0), at + Vector2(r * 0.5, 0.0), color, w)
	_canvas.draw_line(at + Vector2(0.0, -r * 0.5), at + Vector2(0.0, r * 0.5), color, w)


# The route's next waypoint (M3-T09): a plain diamond with `NAV n` and the range, or an edge arrow. T11 draws the final look.
func _waypoint(f: HudFrame, s: float, w: float) -> void:
	if not f.waypoint_present:
		return
	var label: String = "%s  %s" % [f.waypoint_label, HudReadouts.range_text(f.waypoint_range_m)]
	if f.waypoint_on_screen:
		var c: Vector2 = f.waypoint_pos
		var r: float = 12.0 * s
		_canvas.draw_polyline(PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0),
				c + Vector2(0.0, -r)]), LINE_COLOR, w)
		_brush.text(label, c + Vector2(0.0, r + 19.0 * s), 17.0 * s, LINE_COLOR, HORIZONTAL_ALIGNMENT_CENTER)
	elif f.waypoint_edge_visible:
		var p: Vector2 = f.waypoint_edge_pos
		var a: float = f.waypoint_edge_angle
		var size: float = 14.0 * s
		_canvas.draw_polyline(PackedVector2Array([p + Vector2.from_angle(a + 2.5) * size * 0.8, p + Vector2.from_angle(a) * size,
				p + Vector2.from_angle(a - 2.5) * size * 0.8]), LINE_COLOR, w)
		_brush.text(label, p + Vector2(0.0, 26.0 * s), 15.0 * s, LINE_COLOR, HORIZONTAL_ALIGNMENT_CENTER)


# Far capitals (M8-T08): a long hexagon, not a fighter's brackets, with the class above and the range below; off screen the same
# glyph at the border with a chevron pointing the way.
func _capitals(f: HudFrame, s: float, w: float) -> void:
	for mark: Dictionary in f.capital_marks:
		var c: Vector2 = mark["pos"]
		var color: Color = mark["color"]
		var range_text: String = HudReadouts.range_text(float(mark["range_m"]))
		if bool(mark["on_screen"]):
			var half := Vector2(16.0, 7.0) * s
			_capital_glyph(c, half, color, w)
			_brush.text(String(mark["label"]), c + Vector2(0.0, -half.y - 7.0 * s), 15.0 * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			_brush.text(range_text, c + Vector2(0.0, half.y + 17.0 * s), 15.0 * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			continue
		var a: float = float(mark["angle"])
		var half_edge := Vector2(11.0, 5.0) * s
		_capital_glyph(c, half_edge, color, w)
		var tip: Vector2 = c + Vector2.from_angle(a) * 24.0 * s
		_canvas.draw_polyline(PackedVector2Array([tip + Vector2.from_angle(a + 2.5) * 9.0 * s, tip,
				tip + Vector2.from_angle(a - 2.5) * 9.0 * s]), color, w)
		_brush.text("%s  %s" % [String(mark["label"]), range_text], c + Vector2(0.0, half_edge.y + 16.0 * s), 14.0 * s, color,
				HORIZONTAL_ALIGNMENT_CENTER)


# A hull bar under each damaged ship, with the word for what sets it.
func _repairs(f: HudFrame, s: float, w: float) -> void:
	for mark: RepairMarks.Mark in (f.repair_marks + [f.at_hand] if f.at_hand != null else f.repair_marks):
		_brush.bar(mark.rect, mark.share, mark.color, w, mark.healable)
		if not mark.name.is_empty():
			_brush.text(mark.name, Vector2(mark.rect.get_center().x, mark.rect.position.y - RepairMarks.HAND_NAME_UP_PX * s), 18.0 * s, mark.color,
					HORIZONTAL_ALIGNMENT_CENTER)
		if not mark.word.is_empty():
			_brush.text(mark.word, mark.rect.position + Vector2(mark.rect.size.x + 6.0 * s, mark.rect.size.y + 2.0 * s), 13.0 * s, mark.color)


# A capital's glyph: a hexagon `half` wide and tall each way from `c`, pointed at the sides.
func _capital_glyph(c: Vector2, half: Vector2, color: Color, w: float) -> void:
	var inset: float = half.x - half.y
	_canvas.draw_polyline(PackedVector2Array([c + Vector2(-half.x, 0.0), c + Vector2(-inset, -half.y), c + Vector2(inset, -half.y),
			c + Vector2(half.x, 0.0), c + Vector2(inset, half.y), c + Vector2(-inset, half.y), c + Vector2(-half.x, 0.0)]), color, w)
