class_name HudPainter
extends RefCounted
## Draws the HUD's instruments on one canvas (M3-T29): the 2D layer and each console screen hold one, so there is a single set of drawing
## code. `paint` runs inside that canvas's `_draw`. Data comes from the `HudFrame`, places from the `HudSurface`.
##
## Elements: boresight cross, (optionally, `settings.hud_velocity_marker`) a prograde circle with wings or retrograde circle with a cross, the
## drift sphere by the speed readout, target box (corner brackets) with name, range, closing speed and a hull bar, an edge arrow for an
## off-screen target, the lead diamond, the status line; speed with the direction of travel against the nose (horizontal then vertical
## degrees) and the range and closing speed to the reference point, hull bar with the ship's damage wireframe above it, a fuel bar (only
## when the tank is finite), weapon charge and fire mode, the radar sphere with the target's damage wireframe beside it, whether the running
## lights are on (M3-T27), a grid with a reticle and the target's offset from the nose on it.

const LINE_COLOR: Color = HudLayout.LINE_COLOR
const TEXT_SHADOW: Color = Color(0.0, 0.0, 0.0, 0.8)
## Every text size is drawn this much larger than the layout names it (M8-T21: the game's font is thin at the old sizes).
const TEXT_SCALE: float = 1.2
## The speed's baseline above the angles, the first REF or ALT line below them and the step between those lines, layout px.
const SPEED_ABOVE_PX: float = 24.0
const READOUT_FIRST_PX: float = 22.0
const READOUT_LINE_PX: float = 19.0
## A screen's status and acknowledgement lines, layout px.
const SCREEN_LINE_PX: float = 13.0
## The font's capitals' height over its size.
const CAP_HEIGHT: float = 0.72
## How opaque the part of a hull bar is that will heal by itself.
const PALE_ALPHA: float = 0.35
## A dash of an unlocked target's box: a share of its side, between the least and the most, layout px.
const DASH_SHARE: float = 1.0 / 12.0
const DASH_LEAST_PX: float = 4.0
const DASH_MOST_PX: float = 12.0

## What the last radar paint cost, us (a readout): the dot buffers and the draws.
static var radar_paint_us: int = 0

## What the last `paint` was asked to draw (tests and the console read it).
var painted: Array[StringName] = []
## With `record_text` on, every text of the last paint as it was drawn: `{text, rect}`, the rect its capitals' box (tests).
var record_text: bool = false
var text_boxes: Array[Dictionary] = []

var _canvas: CanvasItem = null
var _font: Font = null
var _radar: HudRadarPainter = null
# The radar's batch of plain marks of `shape` (the GPU test reads the allies' circles).
func _dots(shape: int = RadarMarks.CIRCLE) -> RadarDotBatch:
	return _radar.dots[shape]


func _init(canvas: CanvasItem) -> void:
	_canvas = canvas
	_font = GameFonts.body()
	_radar = HudRadarPainter.new(canvas, _text)


## How many times the radar's dot multimeshes rebuilt after Godot moved their buffers (tests read it).
func radar_dot_rebuilds() -> int:
	return _radar.rebuilds()


## The HUD's font, for what is drawn beside the instruments (the comms panel's subtitles).
static func font() -> Font:
	return GameFonts.body()


## Draws what `surface` lists, from `f`.
func paint(f: HudFrame, surface: HudSurface) -> void:
	painted = surface.items
	text_boxes = []
	var s: float = surface.scale
	var w: float = maxf(1.0, 2.0 * s)  # 2 px lines at 1080p
	var items: Array[StringName] = surface.items
	if items.has(HudSurface.BORESIGHT):
		_draw_boresight(f, s, w)
	if items.has(HudSurface.VELOCITY):
		_draw_velocity(f, s, w)
	if items.has(HudSurface.TARGET_MARKS):
		_draw_target_marks(f, s, w, items.has(HudSurface.TARGET_LABEL))
	if items.has(HudSurface.TARGET_PANEL):
		_draw_target_panel(f, surface, s, w)
	if items.has(HudSurface.WAYPOINT):
		_draw_waypoint(f, s, w)
	if items.has(HudSurface.CAPITALS):
		_draw_capital_marks(f, s, w)
	if items.has(HudSurface.REPAIRS):
		_draw_repair_marks(f, s, w)
	if items.has(HudSurface.GRID):
		_draw_grid(surface, f, s, w)
	if items.has(HudSurface.SPEED):
		_draw_speed(f, surface, s)
	if items.has(HudSurface.HULL_BAR):
		var inside: bool = surface.bar_percent  # a screen's bar is tall enough to hold the part's name, and what runs above it is not wide enough
		var caption: String = "  ".join(Array(["HULL", "" if inside else f.hull_word, "GOD" if f.god else ""]).filter(func(part: String) -> bool: return not part.is_empty()))
		_captioned_bar(surface, surface.hull_rect, f.hull_fraction, f.hull_color, caption, s, w, f.hull_healable)
		if inside and not f.hull_word.is_empty():
			_text(f.hull_word, surface.hull_rect.position + Vector2(8.0 * s, surface.hull_rect.size.y * 0.5 + 6.0 * s), 14.0 * s, Color.WHITE)
		_draw_own_stealth(f, surface, caption, s)
	if items.has(HudSurface.FUEL_BAR) and not f.fuel_unlimited:
		_bar(surface.fuel_rect, f.fuel_fraction, LINE_COLOR, w)
		_text("FUEL", surface.fuel_rect.position + Vector2(0.0, -6.0 * s), 14.0 * s, LINE_COLOR)
	if items.has(HudSurface.CHARGE_BAR) and f.armed:
		if surface.charge_vertical:
			_draw_vertical_charge(f, surface, s, w)
		else:
			_captioned_bar(surface, surface.charge_rect, f.charge_fraction, LINE_COLOR, f.charge_text, s, w)
	if items.has(HudSurface.RUNNING_LIGHTS):
		_text(f.running_lights_text, surface.running_lights_pos, 14.0 * s, HudLayout.AMBER if f.running_lights_dark else LINE_COLOR)
	if items.has(HudSurface.RADAR):
		var before_us: int = Time.get_ticks_usec()
		_radar.paint_radar(f, surface, s, w)
		radar_paint_us = Time.get_ticks_usec() - before_us
	if items.has(HudSurface.DRIFT):
		_radar.paint_drift(f, surface, s, w)
	if items.has(HudSurface.OWN_SILHOUETTE):
		_draw_wire(f.own_wire, surface.own_silhouette_rect, "YOU")
	if items.has(HudSurface.TARGET_SILHOUETTE):
		_draw_wire(f.target_wire, surface.target_silhouette_rect, "" if items.has(HudSurface.TARGET_PANEL) else f.target_name,
				f.target_wire_alpha)
	if items.has(HudSurface.TRACKING) and f.tracking:
		_text("AUTO-TRACK", surface.tracking_pos, 16.0 * s, HudLayout.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	if items.has(HudSurface.STATUS) and not f.status_line.is_empty():
		_line(surface, f.status_line, surface.status_pos, 18.0 * s)
	if items.has(HudSurface.ACK) and not f.ack_line.is_empty():
		_line(surface, f.ack_line, surface.ack_pos, surface.ack_text_size * s)
	if items.has(HudSurface.ROSTER):
		_draw_roster(surface, s, w)
	if items.has(HudSurface.OBJECTIVES):
		_draw_objectives(f, s)
	if items.has(HudSurface.ESCORT):
		_draw_escorts(f, s, w)
	if items.has(HudSurface.INTERACT):
		_bar(f.interact_rect, f.interact_progress, LINE_COLOR, w)


# The wing roster (M3-T11): per wingman a hull bar in the wing's colour, the callsign and what it is doing.
func _draw_roster(surface: HudSurface, s: float, w: float) -> void:
	if surface.roster_caption_pos != Vector2.ZERO and not surface.roster_rows.is_empty():
		_text("WING", surface.roster_caption_pos, 12.0 * s, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.7))
	for row: HudLayout.RosterRow in surface.roster_rows:
		_bar(row.bar_rect, row.hull, row.color, w)
		_fitted(row.text, row.text_pos, surface.roster_text_size * s, row.color if row.down else LINE_COLOR, surface.roster_text_width)
		if not row.state.is_empty():
			_text(row.state, row.state_pos, surface.roster_text_size * s, row.state_color)


# The mission's active objectives (M5-T05), right-aligned at the top right: optional ones fainter.
func _draw_objectives(f: HudFrame, s: float) -> void:
	var faint := Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.7)
	_text("OBJECTIVES", f.objectives_caption_pos, 12.0 * s, faint, HORIZONTAL_ALIGNMENT_RIGHT)
	for line: Dictionary in f.objective_lines:
		_text(String(line["text"]), line["pos"] as Vector2, 15.0 * s, LINE_COLOR if bool(line["primary"]) else faint,
				HORIZONTAL_ALIGNMENT_RIGHT)


# The protected ships (M7-T54) under the objectives: each name and hull over its bar, right-aligned.
func _draw_escorts(f: HudFrame, s: float, w: float) -> void:
	_text("ESCORT", f.escort_caption_pos, 12.0 * s, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.7), HORIZONTAL_ALIGNMENT_RIGHT)
	for row: HudLayout.RosterRow in f.escort_rows:
		_text(row.text, row.text_pos, 15.0 * s, row.color, HORIZONTAL_ALIGNMENT_RIGHT)
		_bar(row.bar_rect, row.hull, row.color, w)


# --- helpers --------------------------------------------------------------------------------------------------


func _text(text: String, pos: Vector2, size: float, color: Color, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var px: int = text_px(size)
	var width: float = GameFonts.line_width(_font, text, px)
	var origin: Vector2 = pos
	if align == HORIZONTAL_ALIGNMENT_CENTER:
		origin.x -= width * 0.5
	elif align == HORIZONTAL_ALIGNMENT_RIGHT:
		origin.x -= width
	GameFonts.draw_line(_canvas, _font, origin + Vector2(1.5, 1.5), text, px, TEXT_SHADOW)
	GameFonts.draw_line(_canvas, _font, origin, text, px, color)
	if record_text:
		text_boxes.append({"text": text, "rect": Rect2(origin.x, origin.y - CAP_HEIGHT * float(px), width, CAP_HEIGHT * float(px))})


## The size in pixels a text of layout size `size` is drawn at.
static func text_px(size: float) -> int:
	return int(size * TEXT_SCALE)


# `text` at `size`, or as much smaller as it takes to fit `room` px (0: no limit).
func _fitted(text: String, pos: Vector2, size: float, color: Color, room: float, align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_LEFT) -> void:
	var width: float = GameFonts.line_width(_font, text, text_px(size))
	_text(text, pos, size * room / width if room > 0.0 and width > room else size, color, align)


# A status or acknowledgement line: centred on the 2D layer, on a screen starting at `at`, smaller, and wrapped to the room it has.
func _line(surface: HudSurface, text: String, at: Vector2, size: float) -> void:
	if surface.lines_centred:
		_text(text, at, size, LINE_COLOR, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var fitted: float = SCREEN_LINE_PX * surface.scale
	var y: float = at.y
	for line: String in HudReadouts.wrap_words(text, _font, float(text_px(fitted)), surface.lines_width):
		_text(line, Vector2(at.x, y), fitted, LINE_COLOR)
		y += _font.get_height(text_px(fitted))


# A stealthy ship's own state: where the surface has a place for it, else after the hull bar's `caption`.
func _draw_own_stealth(f: HudFrame, surface: HudSurface, caption: String, s: float) -> void:
	if f.own_stealth.is_empty():
		return
	if surface.own_stealth_pos != Vector2.ZERO:
		_text(f.own_stealth, surface.own_stealth_pos, 14.0 * s, f.own_stealth_color)
		return
	var size: float = surface.bar_caption_size * s
	var after: float = GameFonts.line_width(_font, caption + "  ", text_px(size))
	_text(f.own_stealth, surface.hull_rect.position + Vector2(after, -6.0 * s), size, f.own_stealth_color)


# The bar that stands up at a screen's edge: its label and fire mode right-aligned above it, filling from the bottom.
func _draw_vertical_charge(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var rect: Rect2 = surface.charge_rect
	_text(f.charge_text, surface.charge_caption_pos, 12.0 * s, LINE_COLOR, HORIZONTAL_ALIGNMENT_RIGHT)
	_canvas.draw_rect(rect, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.15), true)
	var filled: float = rect.size.y * clampf(f.charge_fraction, 0.0, 1.0)
	_canvas.draw_rect(Rect2(Vector2(rect.position.x, rect.end.y - filled), Vector2(rect.size.x, filled)), Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.8), true)
	_canvas.draw_rect(rect, LINE_COLOR, false, w * 0.75)


# A gauge with its caption above it and, where the surface asks, its number at the far end.
func _captioned_bar(surface: HudSurface, rect: Rect2, fraction: float, color: Color, caption: String, s: float, w: float,
		pale: float = 0.0) -> void:
	_bar(rect, fraction, color, w, pale)
	var size: float = surface.bar_caption_size * s
	_text(caption, rect.position + Vector2(0.0, -6.0 * s), size, color)
	if surface.bar_percent:
		_text("%d%%" % roundi(fraction * 100.0), Vector2(rect.end.x, rect.position.y - 6.0 * s), size, color, HORIZONTAL_ALIGNMENT_RIGHT)


# A gauge filled to `fraction`; `pale` is the share past that which will fill by itself (a hull that heals).
func _bar(rect: Rect2, fraction: float, color: Color, w: float, pale: float = 0.0) -> void:
	_canvas.draw_rect(rect, Color(color.r, color.g, color.b, 0.15), true)
	var filled: float = rect.size.x * clampf(fraction, 0.0, 1.0)
	_canvas.draw_rect(Rect2(rect.position, Vector2(filled, rect.size.y)), Color(color.r, color.g, color.b, 0.8), true)
	if pale > 0.0:
		var more: float = minf(rect.size.x * pale, rect.size.x - filled)
		_canvas.draw_rect(Rect2(rect.position + Vector2(filled, 0.0), Vector2(more, rect.size.y)), Color(color.r, color.g, color.b, PALE_ALPHA), true)
	_canvas.draw_rect(rect, color, false, w * 0.75)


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


func _draw_boresight(f: HudFrame, s: float, w: float) -> void:
	if not f.boresight_visible:
		return
	var c: Vector2 = f.boresight_pos
	var r: float = 14.0 * s
	var gap: float = 4.0 * s
	for d: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		_canvas.draw_line(c + d * gap, c + d * r, LINE_COLOR, w)


func _draw_velocity(f: HudFrame, s: float, w: float) -> void:
	if not f.velocity_visible:
		return
	var v: Vector2 = f.velocity_pos
	var r: float = 11.0 * s
	_canvas.draw_arc(v, r, 0.0, TAU, 28, LINE_COLOR, w)
	# Named, so it is clear these show the direction of travel (a fixed direction in space), not a position on the ship.
	_text("RETRO" if f.retrograde else "PRO", v + Vector2(r + 4.0 * s, -r - 2.0 * s), 11.0 * s, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.8))
	if f.retrograde:
		_canvas.draw_line(v + Vector2(-r, -r) * 0.7, v + Vector2(r, r) * 0.7, LINE_COLOR, w)
		_canvas.draw_line(v + Vector2(-r, r) * 0.7, v + Vector2(r, -r) * 0.7, LINE_COLOR, w)
	else:
		_canvas.draw_line(v + Vector2(r, 0.0), v + Vector2(r + 10.0 * s, 0.0), LINE_COLOR, w)
		_canvas.draw_line(v + Vector2(-r, 0.0), v + Vector2(-r - 10.0 * s, 0.0), LINE_COLOR, w)
		_canvas.draw_line(v + Vector2(0.0, -r), v + Vector2(0.0, -r - 8.0 * s), LINE_COLOR, w)


# --- target ---------------------------------------------------------------------------------------------------


func _draw_target_marks(f: HudFrame, s: float, w: float, labelled: bool) -> void:
	if not f.target_present:
		return
	var color: Color = f.target_color
	var label: String = _target_line(f)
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
				_text(above, Vector2(box.position.x, box.position.y - 8.0 * s), 13.0 * s, color)  # the transponder's answer, and who gives the lock
			_text(label, Vector2(box.position.x, bottom + 20.0 * s), 15.0 * s, color)
			if f.target_hull >= 0.0:
				var bar := Rect2(Vector2(box.position.x, bottom + 27.0 * s), Vector2(maxf(box.size.x, 60.0 * s), 6.0 * s))
				_bar(bar, f.target_hull, color, w, f.target_healable)
				if not f.target_hull_word.is_empty():
					_text(f.target_hull_word, bar.end + Vector2(6.0, 1.0) * s, 11.0 * s, f.target_hull_word_color)
			if not f.subsystem_line.is_empty():
				_text(f.subsystem_line, Vector2(box.position.x, bottom + 46.0 * s), 13.0 * s, f.subsystem_color)
			if f.cue_present:
				_text(f.cue_text, Vector2(box.position.x, bottom + 42.0 * s), 14.0 * s, f.cue_color)
				_cue_bar(Rect2(Vector2(box.position.x, bottom + 49.0 * s), Vector2(maxf(box.size.x, 120.0 * s), 6.0 * s)), f, w)
	elif f.edge_arrow_visible:
		var p: Vector2 = f.edge_arrow_pos
		var a: float = f.edge_arrow_angle
		var size: float = 16.0 * s
		var tip: Vector2 = p + Vector2.from_angle(a) * size
		var left: Vector2 = p + Vector2.from_angle(a + 2.5) * size * 0.8
		var right: Vector2 = p + Vector2.from_angle(a - 2.5) * size * 0.8
		_canvas.draw_colored_polygon(PackedVector2Array([tip, left, right]), Color(color.r, color.g, color.b, 0.85))
		if labelled:
			_text(label, p + Vector2(0.0, 28.0 * s), 14.0 * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			if f.cue_present:
				_text(f.cue_text, p + Vector2(0.0, 48.0 * s), 13.0 * s, f.cue_color, HORIZONTAL_ALIGNMENT_CENTER)
	if f.subsystem_marker_visible:
		_subsystem_marker(f.subsystem_marker_pos, f.subsystem_color, s, w)
	if f.lead_visible:
		var l: Vector2 = f.lead_pos
		var r: float = 9.0 * s
		_canvas.draw_polyline(PackedVector2Array([l + Vector2(0.0, -r), l + Vector2(r, 0.0), l + Vector2(0.0, r), l + Vector2(-r, 0.0), l + Vector2(0.0, -r)]), color, w)


# A square with a cross where the picked subsystem sits on the hull (M10-T18).
func _subsystem_marker(at: Vector2, color: Color, s: float, w: float) -> void:
	var r: float = 7.0 * s
	_canvas.draw_rect(Rect2(at - Vector2(r, r), Vector2(r, r) * 2.0), color, false, w)
	_canvas.draw_line(at + Vector2(-r * 0.5, 0.0), at + Vector2(r * 0.5, 0.0), color, w)
	_canvas.draw_line(at + Vector2(0.0, -r * 0.5), at + Vector2(0.0, r * 0.5), color, w)


# The target's readout as a panel, for a screen: name, then range and closing speed, then its hull.
func _draw_target_panel(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var at: Vector2 = surface.target_panel_pos
	if surface.divider_y > 0.0:
		_canvas.draw_line(Vector2(8.0 * s, surface.divider_y), Vector2(surface.size.x - 8.0 * s, surface.divider_y), Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.45), w * 0.5)
	if not f.target_present:
		_text("NO TARGET", at, 18.0 * s, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.5))
		return
	_fitted(f.target_name if f.target_iff.is_empty() else "%s  %s" % [f.target_name, f.target_iff], at, 20.0 * s, f.target_color,
			surface.target_text_width)
	if f.cue_present:
		# A place with an interaction (M8-T18): the range, then the cue's closing speed and state, and its bar where a hull would be.
		_fitted("%s  %s" % [HudReadouts.range_text(f.target_range_m), f.cue_text], at + Vector2(0.0, 26.0 * s), 16.0 * s, f.cue_color,
				surface.target_text_width)
		_cue_bar(surface.target_bar_rect, f, w)
		return
	var range_line: String = _range_line(f)
	_fitted(range_line if f.target_lock_note.is_empty() else "%s  %s" % [range_line, f.target_lock_note], at + Vector2(0.0, 26.0 * s), 16.0 * s,
			LINE_COLOR, surface.target_text_width)
	if f.target_hull >= 0.0:
		_bar(surface.target_bar_rect, f.target_hull, f.target_color, w, f.target_healable)
	var under := Vector2(surface.target_bar_rect.position.x, surface.target_bar_rect.end.y + 18.0 * s)
	var room: float = surface.target_text_width
	if not f.target_hull_word.is_empty():  # what sets the bar, right of the picked part's line
		_text(f.target_hull_word, under + Vector2(room, 0.0), 12.0 * s, f.target_hull_word_color, HORIZONTAL_ALIGNMENT_RIGHT)
		room -= GameFonts.line_width(_font, f.target_hull_word + "  ", text_px(12.0 * s))
	if not f.subsystem_line.is_empty():
		_fitted(f.subsystem_line, under, 14.0 * s, f.subsystem_color, room)


# The approach cue's bar (M8-T18): filled to the stopping distance, a tick at the room left; braking is due when the fill meets
# the tick.
func _cue_bar(rect: Rect2, f: HudFrame, w: float) -> void:
	_bar(rect, f.cue_fill, f.cue_color, w)
	if f.cue_mark >= 0.0:
		var x: float = rect.position.x + rect.size.x * f.cue_mark
		_canvas.draw_line(Vector2(x, rect.position.y - rect.size.y * 0.75), Vector2(x, rect.end.y + rect.size.y * 0.75), f.cue_color, w)


static func _target_line(f: HudFrame) -> String:
	return "%s  %s" % [f.target_name, _range_line(f)]


# The target's range, and how fast it closes, or that there is no lock to tell it by.
static func _range_line(f: HudFrame) -> String:
	var range_text: String = HudReadouts.range_text(f.target_range_m)
	return "%s  %+.0f m/s" % [range_text, f.target_closing_mps] if f.target_locked else "%s  %s" % [range_text, HudLockNote.NO_LOCK]


# The route's next waypoint (M3-T09): a plain diamond with `NAV n` and the range, or an edge arrow. T11 draws the final look.
func _draw_waypoint(f: HudFrame, s: float, w: float) -> void:
	if not f.waypoint_present:
		return
	var label: String = "%s  %s" % [f.waypoint_label, HudReadouts.range_text(f.waypoint_range_m)]
	if f.waypoint_on_screen:
		var c: Vector2 = f.waypoint_pos
		var r: float = 12.0 * s
		_canvas.draw_polyline(PackedVector2Array([c + Vector2(0.0, -r), c + Vector2(r, 0.0), c + Vector2(0.0, r), c + Vector2(-r, 0.0),
				c + Vector2(0.0, -r)]), LINE_COLOR, w)
		_text(label, c + Vector2(0.0, r + 19.0 * s), 14.0 * s, LINE_COLOR, HORIZONTAL_ALIGNMENT_CENTER)
	elif f.waypoint_edge_visible:
		var p: Vector2 = f.waypoint_edge_pos
		var a: float = f.waypoint_edge_angle
		var size: float = 14.0 * s
		_canvas.draw_polyline(PackedVector2Array([p + Vector2.from_angle(a + 2.5) * size * 0.8, p + Vector2.from_angle(a) * size,
				p + Vector2.from_angle(a - 2.5) * size * 0.8]), LINE_COLOR, w)
		_text(label, p + Vector2(0.0, 26.0 * s), 13.0 * s, LINE_COLOR, HORIZONTAL_ALIGNMENT_CENTER)


# Far capitals (M8-T08): a long hexagon, not a fighter's brackets, with the class above and the range below; off screen the same
# glyph at the border with a chevron pointing the way.
func _draw_capital_marks(f: HudFrame, s: float, w: float) -> void:
	for mark: Dictionary in f.capital_marks:
		var c: Vector2 = mark["pos"]
		var color: Color = mark["color"]
		var range_text: String = HudReadouts.range_text(float(mark["range_m"]))
		if bool(mark["on_screen"]):
			var half := Vector2(16.0, 7.0) * s
			_capital_glyph(c, half, color, w)
			_text(String(mark["label"]), c + Vector2(0.0, -half.y - 7.0 * s), 13.0 * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			_text(range_text, c + Vector2(0.0, half.y + 17.0 * s), 13.0 * s, color, HORIZONTAL_ALIGNMENT_CENTER)
			continue
		var a: float = float(mark["angle"])
		var half_edge := Vector2(11.0, 5.0) * s
		_capital_glyph(c, half_edge, color, w)
		var tip: Vector2 = c + Vector2.from_angle(a) * 24.0 * s
		_canvas.draw_polyline(PackedVector2Array([tip + Vector2.from_angle(a + 2.5) * 9.0 * s, tip,
				tip + Vector2.from_angle(a - 2.5) * 9.0 * s]), color, w)
		_text("%s  %s" % [String(mark["label"]), range_text], c + Vector2(0.0, half_edge.y + 16.0 * s), 12.0 * s, color,
				HORIZONTAL_ALIGNMENT_CENTER)


# A capital's glyph: a hexagon `half` wide and tall each way from `c`, pointed at the sides.
func _draw_repair_marks(f: HudFrame, s: float, w: float) -> void:
	for mark: RepairMarks.Mark in (f.repair_marks + [f.at_hand] if f.at_hand != null else f.repair_marks):
		_bar(mark.rect, mark.share, mark.color, w, mark.healable)
		if not mark.name.is_empty():
			_text(mark.name, Vector2(mark.rect.get_center().x, mark.rect.position.y - RepairMarks.HAND_NAME_UP_PX * s), 15.0 * s, mark.color,
					HORIZONTAL_ALIGNMENT_CENTER)
		if not mark.word.is_empty():
			_text(mark.word, mark.rect.position + Vector2(mark.rect.size.x + 6.0 * s, mark.rect.size.y + 2.0 * s), 11.0 * s, mark.color)


func _capital_glyph(c: Vector2, half: Vector2, color: Color, w: float) -> void:
	var inset: float = half.x - half.y
	_canvas.draw_polyline(PackedVector2Array([c + Vector2(-half.x, 0.0), c + Vector2(-inset, -half.y), c + Vector2(inset, -half.y),
			c + Vector2(half.x, 0.0), c + Vector2(inset, half.y), c + Vector2(-inset, half.y), c + Vector2(-half.x, 0.0)]), color, w)


## "H +12.5  V -3.0" (degrees off the nose), or dashes when the ship is not moving.
static func angles_text(f: HudFrame) -> String:
	return HudReadouts.angles_text(f)


## "REF BABYLON 5  3.20 km  +450 m/s": what the speed is read against.
static func reference_text(f: HudFrame) -> String:
	return HudReadouts.reference_text(f)


## "ALT 412 km": the height above the body the ship is near, "" when none is near.
static func altitude_text(f: HudFrame) -> String:
	return HudReadouts.altitude_text(f)


## The REF and ALT readout as lines no wider than `max_width` (0: unlimited).
static func readout_lines(f: HudFrame, font: Font, size: float, max_width: float) -> PackedStringArray:
	return HudReadouts.readout_lines(f, font, size, max_width)


# --- targeting grid ---------------------------------------------------------------------------------------------


func _draw_grid(surface: HudSurface, f: HudFrame, s: float, w: float) -> void:
	if not surface.grid_visible:
		return
	var rect: Rect2 = surface.grid_rect
	var tint: Color = surface.grid_color
	var dim := Color(tint.r, tint.g, tint.b, surface.grid_line_alpha)
	_canvas.draw_rect(rect, Color(tint.r, tint.g, tint.b, 0.05), true)
	# Square cells from the middle out, so a wide rect simply has more of them across.
	var centre: Vector2 = rect.get_center()
	var cell: float = rect.size.y / float(surface.grid_cells)
	var across: int = ceili(rect.size.x * 0.5 / cell - 1e-3)
	var down: int = ceili(rect.size.y * 0.5 / cell - 1e-3)
	for i: int in range(-across, across + 1):
		var x: float = centre.x + cell * float(i)
		if x >= rect.position.x - 1e-3 and x <= rect.end.x + 1e-3:
			_canvas.draw_line(Vector2(x, rect.position.y), Vector2(x, rect.end.y), dim, w * 0.5)
	for i: int in range(-down, down + 1):
		var y: float = centre.y + cell * float(i)
		_canvas.draw_line(Vector2(rect.position.x, y), Vector2(rect.end.x, y), dim, w * 0.5)
	_canvas.draw_rect(rect, Color(tint.r, tint.g, tint.b, 0.5), false, w * 0.75)
	_canvas.draw_arc(centre, minf(rect.size.x, rect.size.y) * 0.12, 0.0, TAU, 32, LINE_COLOR, w)
	if surface.grid_marker_visible:
		var m: Vector2 = surface.grid_marker
		var color := Color(f.target_color.r, f.target_color.g, f.target_color.b, 1.0 if surface.grid_marker_inside else 0.5)
		if surface.grid_marker_diagonal:
			_canvas.draw_arc(m, 9.0 * s, 0.0, TAU, 20, color, w * 0.75)
			_canvas.draw_line(m + Vector2(-16.0, 16.0) * s, m + Vector2(16.0, -16.0) * s, color, w * 0.75)
		else:
			_canvas.draw_rect(Rect2(m - Vector2(5.0, 5.0) * s, Vector2(10.0, 10.0) * s), color, true)


# --- speed --------------------------------------------------------------------------------------------------------


func _draw_speed(f: HudFrame, surface: HudSurface, s: float) -> void:
	var align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_RIGHT if surface.speed_align_right else HORIZONTAL_ALIGNMENT_CENTER
	var at: Vector2 = surface.speed_pos
	_text("%.0f m/s" % f.speed_mps, at + Vector2(0.0, -SPEED_ABOVE_PX * s), surface.speed_size * s, LINE_COLOR, align)
	_text(angles_text(f), at, 16.0 * s, LINE_COLOR, align)
	var dim := Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.75)
	var y: float = READOUT_FIRST_PX
	var lines: PackedStringArray = readout_lines(f, _font, float(text_px(14.0 * s)), surface.speed_text_width)
	if surface.speed_max_lines > 0 and lines.size() > surface.speed_max_lines:
		# No room for a wrapped name: REF stays on one line, drawn as small as it takes.
		lines = readout_lines(f, _font, float(text_px(14.0 * s)), 0.0)
	for line: String in lines:
		_fitted(line, at + Vector2(0.0, y * s), 14.0 * s, dim, surface.speed_text_width, align)
		y += READOUT_LINE_PX



# --- damage wireframes -----------------------------------------------------------------------------------------


# A hull's damage wireframe (`HudWires`) fitted into `rect` at its own aspect, with `caption` above; nothing for
# no texture.
func _draw_wire(texture: Texture2D, rect: Rect2, caption: String, alpha: float = 1.0) -> void:
	if texture == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	_canvas.draw_texture_rect(texture, wire_rect(rect, texture.get_size()), false, Color(1.0, 1.0, 1.0, alpha))
	if not caption.is_empty():
		_text(caption, rect.position + Vector2(0.0, -4.0), 13.0 * (rect.size.y / 112.0), LINE_COLOR)


## The largest rect of `texture_size`'s aspect inside `rect`, centred in it.
static func wire_rect(rect: Rect2, texture_size: Vector2) -> Rect2:
	if texture_size.x <= 0.0 or texture_size.y <= 0.0:
		return rect
	var k: float = minf(rect.size.x / texture_size.x, rect.size.y / texture_size.y)
	var fitted: Vector2 = texture_size * k
	return Rect2(rect.get_center() - fitted * 0.5, fitted)
