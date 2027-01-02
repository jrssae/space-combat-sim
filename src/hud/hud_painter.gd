class_name HudPainter
extends RefCounted
## Draws the HUD's instruments on one canvas (M3-T29): the 2D layer and each console screen hold one, so there is a single set of drawing
## code. `paint` runs inside that canvas's `_draw`. Data comes from the `HudFrame`, places from the `HudSurface`.
##
## Elements: boresight cross, (optionally, `settings.hud_velocity_marker`) a prograde circle with wings or retrograde circle with a cross, the
## drift sphere by the speed readout, target box (corner brackets) with name, range, closing speed and a hull bar, an edge arrow for an
## off-screen target, the lead mark, the status line; speed with the direction of travel against the nose (horizontal then vertical
## degrees) and the range and closing speed to the reference point, hull bar with the ship's damage wireframe above it, a fuel bar (only
## when the tank is finite), weapon charge and fire mode, the radar sphere with the target's damage wireframe beside it, whether the running
## lights are on (M3-T27), a grid with a reticle and the target's offset from the nose on it.

const LINE_COLOR: Color = HudLayout.LINE_COLOR
## Behind the chase view's gauges.
const PLATE_COLOR: Color = Color(0.0, 0.0, 0.0, 0.8)
## A caption's baseline above its bar, layout px.
const CAPTION_ABOVE_PX: float = 6.0
## The speed's baseline above the angles, the first REF or ALT line below them and the step between those lines, layout px, by default.
const SPEED_ABOVE_PX: float = 24.0
const READOUT_FIRST_PX: float = 22.0
const READOUT_LINE_PX: float = 19.0
## The target panel's rows from its name's baseline (whose it is, the range), and the picked part's under the hull bar, by default.
const PANEL_WHO_PX: float = -20.0
const PANEL_RANGE_PX: float = 19.0
const PANEL_PART_PX: float = 15.0
## The bearing marker's ticks, px from its middle along both axes.
const TICK_FROM_PX: float = 6.0
const TICK_TO_PX: float = 13.0
## A screen's status and acknowledgement lines, layout px.
const SCREEN_LINE_PX: float = 15.0
## Text sizes by default (`HudText`), layout px: the small captions, the picked part, a target's range and what the ship itself says (REF and ALT among it), the rows of
## a list, the angles, the lines at the top, and the target panel's name.
const CAPTION_SIZE: float = 14.0
const PART_SIZE: float = 16.0
const READOUT_SIZE: float = 17.0
const ROW_SIZE: float = 18.0
const ANGLES_SIZE: float = 19.0
const STATUS_SIZE: float = 21.0
const NAME_SIZE: float = 22.0
const ACK_SIZE: float = 19.0
const SPEED_SIZE: float = 26.0
const WIRE_SIZE: float = 15.0
## A line of what is damaged beside the own wireframe, and the step to the next.
const DAMAGE_SIZE: float = 14.0
const DAMAGE_LINE_PX: float = 17.0

## The lost part of a nearly lost hull's bar while it is lit: solid enough that the bar blinks along its whole length.
const LOW_TRACK_ALPHA: float = 0.4
## What is left of it in the dark half, in the chase view: how much that is can be read at any moment.
const LOW_FILL_ALPHA: float = 0.35
## A hit draws the own wireframe this much brighter.
const FLASH_GAIN: float = 4.0

## What of a surface one painter draws: the gauges and the rest have layers of their own on the window.
enum Part { WHOLE, MARKS, GAUGES }

## What the last radar paint cost, us (a readout): the dot buffers and the draws.
static var radar_paint_us: int = 0

## What the last `paint` was asked to draw (tests and the console read it).
var painted: Array[StringName] = []
## With `record_text` on, every text of the last paint as it was drawn: `{text, rect}`, the rect its capitals' box (tests).
var record_text: bool:
	set(value):
		_brush.record_text = value
	get:
		return _brush.record_text
var text_boxes: Array[Dictionary]:
	get:
		return _brush.text_boxes
## And its gauges' parts, plates and arcs (`HudBrush.shapes`).
var shapes: Array[Dictionary]:
	get:
		return _brush.shapes

# What `painted` was picked from.
var _listed: Array[StringName] = []
var _part: Part = Part.WHOLE
# The largest scale of text the surface has room for.
var _most: float = INF
var _canvas: CanvasItem = null
var _brush: HudBrush = null
var _marks: HudMarksPainter = null
var _radar: HudRadarPainter = null


func _init(canvas: CanvasItem) -> void:
	_canvas = canvas
	_brush = HudBrush.new(canvas)
	_marks = HudMarksPainter.new(_brush)
	_radar = HudRadarPainter.new(canvas, _brush.text)


## How many times the radar's dot multimeshes rebuilt after Godot moved their buffers (tests read it).
func radar_dot_rebuilds() -> int:
	return _radar.rebuilds()


## The HUD's font, for what is drawn beside the instruments (the comms panel's subtitles).
static func font() -> Font:
	return GameFonts.body()


## Draws what `surface` lists, from `f`: all of it, or on a layer of a HUD drawn on two its `part` alone.
func paint(f: HudFrame, surface: HudSurface, part: Part = Part.WHOLE) -> void:
	if surface.items != _listed or part != _part:  # the same list nearly every frame
		_listed = surface.items.duplicate()
		_part = part
		painted = _listed if part == Part.WHOLE \
				else _listed.filter(func(item: StringName) -> bool: return HudSurface.GAUGES.has(item) == (part == Part.GAUGES))
	_brush.start()
	_most = surface.text_most
	var s: float = surface.scale
	var w: float = maxf(1.0, 2.0 * s)  # 2 px lines at 1080p
	var items: Array[StringName] = painted
	if items.has(HudSurface.PLATES):
		for plate: Rect2 in surface.plates:
			_canvas.draw_rect(plate, PLATE_COLOR, true)
	_marks.paint(f, items, s, w)
	if items.has(HudSurface.TARGET_PANEL):
		_draw_target_panel(f, surface, s, w)
	if items.has(HudSurface.GRID):
		_draw_grid(surface, f, s, w)
	if items.has(HudSurface.SPEED):
		_draw_speed(f, surface, s)
	if items.has(HudSurface.HULL_BAR):
		_draw_hull_bar(f, surface, s, w)
	if items.has(HudSurface.FUEL_BAR) and not f.fuel_unlimited:
		_brush.bar(surface.fuel_rect, f.fuel_fraction, LINE_COLOR, w)
		_brush.text("FUEL", surface.fuel_rect.position - Vector2(0.0, CAPTION_ABOVE_PX * s), _sized(READOUT_SIZE) * s, LINE_COLOR)
	if items.has(HudSurface.CHARGE_BAR) and f.armed:
		if surface.charge_vertical:
			_draw_vertical_charge(f, surface, s, w)
		else:
			_brush.bar(surface.charge_rect, f.charge_fraction, LINE_COLOR, w)
			_brush.text(f.charge_text, surface.charge_rect.position - Vector2(0.0, CAPTION_ABOVE_PX * s), surface.bar_caption_size * s, f.charge_color)
	if items.has(HudSurface.RUNNING_LIGHTS):
		_brush.text(f.running_lights_text, surface.running_lights_pos, _sized(READOUT_SIZE) * s, HudLayout.AMBER if f.running_lights_dark else LINE_COLOR)
	if items.has(HudSurface.RADAR):
		var before_us: int = Time.get_ticks_usec()
		_radar.paint_radar(f, surface, s, w)
		radar_paint_us = Time.get_ticks_usec() - before_us
	if items.has(HudSurface.DRIFT):
		_radar.paint_drift(f, surface, s, w)
	if items.has(HudSurface.OWN_SILHOUETTE):
		_draw_wire(f.own_wire, surface.own_silhouette_rect, "YOU", surface.wire_caption_size * s, 1.0, 1.0 + f.hit_flash * FLASH_GAIN)
		if not f.own_damage.is_empty():
			_draw_own_damage(f, surface, s)
	if items.has(HudSurface.TARGET_SILHOUETTE):
		_draw_wire(f.target_wire, surface.target_silhouette_rect, "" if items.has(HudSurface.TARGET_PANEL) else f.target_name,
				surface.wire_caption_size * s, f.target_wire_alpha)
	if items.has(HudSurface.TRACKING) and f.tracking:
		_brush.text("AUTO-TRACK", surface.tracking_pos, _sized(ANGLES_SIZE) * s, HudLayout.AMBER, HORIZONTAL_ALIGNMENT_CENTER)
	if items.has(HudSurface.STATUS) and not f.status_line.is_empty():
		_line(surface, f.status_line, surface.status_pos, _sized(STATUS_SIZE) * s)
	if items.has(HudSurface.ACK) and not f.ack_line.is_empty():
		_line(surface, f.ack_line, surface.ack_pos, surface.ack_text_size * s)
	if items.has(HudSurface.ROSTER):
		_draw_roster(surface, s, w, f.ack_line if items.has(HudSurface.ACK) else "")
	if items.has(HudSurface.OBJECTIVES):
		_draw_objectives(f, s)
	if items.has(HudSurface.ESCORT):
		_draw_escorts(f, s, w)
	if items.has(HudSurface.CLOCK):
		HudClock.paint(_brush, f)
	if items.has(HudSurface.INTERACT):
		_brush.bar(f.interact_rect, f.interact_progress, LINE_COLOR, w)


# The size of a text that is `size` layout px by default, on the surface being drawn.
func _sized(size: float) -> float:
	return HudText.of(size, _most)


# The wing roster (M3-T11): per wingman a hull bar in the wing's colour, the callsign and what it is doing.
func _draw_roster(surface: HudSurface, s: float, w: float, ack: String) -> void:
	if surface.roster_caption_pos != Vector2.ZERO and not surface.roster_rows.is_empty():
		_brush.text("WING", surface.roster_caption_pos, _sized(CAPTION_SIZE) * s, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.7))
	var size: float = surface.roster_text_size * s
	var gap: float = 8.0 * s
	for row: HudLayout.RosterRow in surface.roster_rows:
		_brush.bar(row.bar_rect, row.hull, row.color, w)
		var room: float = surface.roster_text_width if row.state.is_empty() else row.state_pos.x + gap - row.text_pos.x
		_brush.fitted(row.text, row.text_pos, size, row.color if row.down else LINE_COLOR, room)
		if not row.state.is_empty():
			# A label a little too long for its column moves its state along.
			var label_x: float = row.text_pos.x + minf(_brush.width_of(row.text, size), room)
			var state_at := Vector2(maxf(row.state_pos.x, label_x + 0.5 * gap), row.state_pos.y)
			# Beside the line in the middle it stops short of it.
			var beside: bool = surface.lines_centred and not ack.is_empty() and absf(row.state_pos.y - surface.ack_pos.y) < 0.75 * float(HudBrush.px_of(size))
			var end_x: float = surface.ack_pos.x - 0.5 * _brush.width_of(ack, surface.ack_text_size * s) - gap
			var state_room: float = maxf(end_x - state_at.x, 1.0) if beside else 0.0
			var state_size: float = size
			if surface.lines_centred:  # larger rows also leave the middle clear, where the pilot aims
				state_size = _brush.size_in(row.state, size, maxf(surface.ack_pos.x - HudStatusLayout.AIM_CLEAR_PX * s - state_at.x, 1.0))
			_brush.fitted(row.state, state_at, state_size, row.state_color, state_room)


# The mission's active objectives (M5-T05), right-aligned at the top right: optional ones fainter.
func _draw_objectives(f: HudFrame, s: float) -> void:
	var faint := Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.7)
	_brush.text("OBJECTIVES", f.objectives_caption_pos, _sized(CAPTION_SIZE) * s, faint, HORIZONTAL_ALIGNMENT_RIGHT)
	for line: Dictionary in f.objective_lines:
		_brush.text(String(line["text"]), line["pos"] as Vector2, _sized(ROW_SIZE) * s, LINE_COLOR if bool(line["primary"]) else faint,
				HORIZONTAL_ALIGNMENT_RIGHT)


# The protected ships (M7-T54) under the objectives: each name and hull over its bar, right-aligned.
func _draw_escorts(f: HudFrame, s: float, w: float) -> void:
	_brush.text("ESCORT", f.escort_caption_pos, _sized(CAPTION_SIZE) * s, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.7), HORIZONTAL_ALIGNMENT_RIGHT)
	for row: HudLayout.RosterRow in f.escort_rows:
		_brush.text(row.text, row.text_pos, _sized(ROW_SIZE) * s, row.color, HORIZONTAL_ALIGNMENT_RIGHT)
		_brush.bar(row.bar_rect, row.hull, row.color, w)


# A status or acknowledgement line: centred on the 2D layer, on a screen starting at `at`, smaller, and wrapped to the room it has.
func _line(surface: HudSurface, text: String, at: Vector2, size: float) -> void:
	if surface.lines_centred:
		var room: float = surface.lines_width if surface.lines_width > 0.0 else surface.size.x - 2.0 * HudLayout.VIEW_MARGIN_PX * surface.scale
		_brush.text(text, at, _brush.size_in(text, size, room), LINE_COLOR, HORIZONTAL_ALIGNMENT_CENTER)
		return
	var fitted: float = _sized(SCREEN_LINE_PX) * surface.scale
	if _brush.width_of(text, fitted) > surface.lines_width:  # a line that has to wrap does so at the size there is room for
		fitted = minf(fitted, SCREEN_LINE_PX * surface.scale)
	var y: float = at.y
	for line: String in HudReadouts.wrap_words(text, _brush.font, fitted, surface.lines_width):
		_brush.text(line, Vector2(at.x, y), fitted, LINE_COLOR)
		y += maxf(_brush.font.get_height(HudBrush.px_of(fitted)), ControlGlyph.HEIGHT * HudBrush.px_of(fitted) if text.contains(ControlSymbols.OPEN) else 0.0)


# A stealthy ship's own state: where the surface has a place for it, else after the hull bar's `caption`.
func _draw_own_stealth(f: HudFrame, surface: HudSurface, caption: String, s: float) -> void:
	if f.own_stealth.is_empty():
		return
	if surface.own_stealth_pos != Vector2.ZERO:
		_brush.text(f.own_stealth, surface.own_stealth_pos, _sized(READOUT_SIZE) * s, f.own_stealth_color)
		return
	var size: float = surface.bar_caption_size * s
	var after: float = _brush.width_of(caption + "  ", size)
	_brush.text(f.own_stealth, surface.hull_rect.position + Vector2(after, -CAPTION_ABOVE_PX * s), size, f.own_stealth_color)


# The bar that stands up at a screen's edge: its label and fire mode right-aligned above it, filling from the bottom.
func _draw_vertical_charge(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var rect: Rect2 = surface.charge_rect
	_brush.text(f.charge_text, surface.charge_caption_pos, _sized(CAPTION_SIZE) * s, f.charge_color, HORIZONTAL_ALIGNMENT_RIGHT)
	_canvas.draw_rect(rect, Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.15), true)
	var filled: float = rect.size.y * clampf(f.charge_fraction, 0.0, 1.0)
	_canvas.draw_rect(Rect2(Vector2(rect.position.x, rect.end.y - filled), Vector2(rect.size.x, filled)), Color(LINE_COLOR.r, LINE_COLOR.g, LINE_COLOR.b, 0.8), true)
	_canvas.draw_rect(rect, LINE_COLOR, false, w * 0.75)


# How whole the ship is, with its number. Nearly lost it blinks, its caption white: red text is too dark to read over a plate.
func _draw_hull_bar(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var rect: Rect2 = surface.hull_rect
	var inside: bool = surface.hull_word_inside
	var caption: String = "  ".join(Array(["HULL", "" if inside else f.hull_word, "GOD" if f.god else ""]).filter(func(part: String) -> bool: return not part.is_empty()))
	_brush.bar(rect, f.hull_fraction if f.hull_lit or not f.cockpit else 0.0, f.hull_color, w, f.hull_healable if f.hull_lit else 0.0, f.hit_flash,
			LOW_TRACK_ALPHA if f.hull_low and f.hull_lit else HudBrush.TRACK_ALPHA, HudBrush.FILL_ALPHA if f.hull_lit else LOW_FILL_ALPHA)
	var color: Color = Color.WHITE if f.hull_low else f.hull_color
	var size: float = surface.bar_caption_size * s
	_brush.text(caption, rect.position - Vector2(0.0, CAPTION_ABOVE_PX * s), size, color)
	if surface.hull_percent:
		_brush.text("%d%%" % roundi(f.hull_fraction * 100.0), Vector2(rect.end.x, rect.position.y - CAPTION_ABOVE_PX * s), size, color, HORIZONTAL_ALIGNMENT_RIGHT)
	if inside and not f.hull_word.is_empty():
		_brush.text(f.hull_word, rect.position + Vector2(8.0 * s, rect.size.y * 0.5 + 6.0 * HudText.grown(READOUT_SIZE, s, _most) * s), _sized(READOUT_SIZE) * s, Color.WHITE)
	_draw_own_stealth(f, surface, caption, s)


# The target's readout as a panel, for a screen: whose it is, its name, then range and closing speed, its hull, and the picked part.
func _draw_target_panel(f: HudFrame, surface: HudSurface, s: float, w: float) -> void:
	var at: Vector2 = surface.target_panel_pos
	var room: float = surface.target_text_width if not f.target_nav else surface.target_silhouette_rect.end.x - at.x
	if surface.divider_y > 0.0:
		_canvas.draw_line(Vector2(8.0 * s, surface.divider_y), Vector2(surface.size.x - 8.0 * s, surface.divider_y), Color(LINE_COLOR, 0.45), w * 0.5)
	if not f.target_present:
		_brush.text("NO TARGET", at, _sized(STATUS_SIZE) * s, Color(LINE_COLOR, 0.5))
		return
	_brush.fitted(HudReadouts.target_who_line(f), at + Vector2(0.0, surface.panel_steps.x * s), _sized(CAPTION_SIZE) * s, f.target_color, room, HORIZONTAL_ALIGNMENT_LEFT, 0.7)
	_brush.fitted(f.target_name, at, _sized(NAME_SIZE) * s, f.target_color, room, HORIZONTAL_ALIGNMENT_LEFT, 0.7)
	var second: Vector2 = at + Vector2(0.0, surface.panel_steps.y * s)
	if f.cue_present:
		# A place with an interaction: the range, then the cue's closing speed and state, and its bar where a hull would be.
		_brush.fitted("%s  %s" % [HudReadouts.target_range_line(f), f.cue_text], second, _sized(READOUT_SIZE) * s, f.cue_color, room)
		_brush.cue_bar(surface.target_bar_rect, f, w)
		return
	_brush.fitted(HudReadouts.target_range_line(f), second, _sized(READOUT_SIZE) * s, LINE_COLOR, room)
	if f.target_hull >= 0.0:
		_brush.bar(surface.target_bar_rect, f.target_hull, f.target_color, w, f.target_healable)
	var under := Vector2(surface.target_bar_rect.position.x, surface.target_bar_rect.end.y + surface.panel_steps.z * s)
	if not f.target_hull_word.is_empty():  # what sets the bar, right of the picked part's line
		_brush.text(f.target_hull_word, under + Vector2(room, 0.0), _sized(CAPTION_SIZE) * s, f.target_hull_word_color, HORIZONTAL_ALIGNMENT_RIGHT)
		room -= _brush.width_of(f.target_hull_word + "  ", _sized(CAPTION_SIZE) * s)
	if not f.subsystem_line.is_empty():
		_brush.fitted(f.subsystem_line, under, _sized(PART_SIZE) * s, f.subsystem_color, room, HORIZONTAL_ALIGNMENT_LEFT, 0.6)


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
		# Four ticks round an empty middle: the bearing of the target, not another contact on the radar over the grid.
		var ticks := PackedVector2Array()
		for corner: Vector2 in [Vector2(1.0, 1.0), Vector2(-1.0, 1.0), Vector2(1.0, -1.0), Vector2(-1.0, -1.0)]:
			ticks.append_array([m + corner * TICK_FROM_PX * s, m + corner * TICK_TO_PX * s])
		_canvas.draw_multiline(ticks, color, w)


# --- speed --------------------------------------------------------------------------------------------------------


func _draw_speed(f: HudFrame, surface: HudSurface, s: float) -> void:
	var align: HorizontalAlignment = HORIZONTAL_ALIGNMENT_RIGHT if surface.speed_align_right else HORIZONTAL_ALIGNMENT_CENTER
	var at: Vector2 = surface.speed_pos
	_brush.text("%.0f m/s" % f.speed_mps, at + Vector2(0.0, -surface.speed_steps.x * s), surface.speed_size * s, LINE_COLOR, align)
	_brush.text(HudReadouts.angles_text(f), at, _sized(ANGLES_SIZE) * s, LINE_COLOR, align)
	var y: float = surface.speed_steps.y
	var size: float = _sized(READOUT_SIZE) * s
	if HudText.scale > 1.0 and surface.speed_max_lines > 0:  # on a screen a larger line shrinks before it wraps
		for whole: String in HudReadouts.readout_lines(f, _brush.font, size, 0.0):
			size = maxf(minf(size, _brush.size_in(whole, size, surface.speed_text_width)), READOUT_SIZE * s)
	var lines: PackedStringArray = HudReadouts.readout_lines(f, _brush.font, size, surface.speed_text_width)
	if surface.speed_max_lines > 0 and lines.size() > surface.speed_max_lines:
		# No room for a wrapped name: REF stays on one line, drawn as small as it takes.
		lines = HudReadouts.readout_lines(f, _brush.font, size, 0.0)
	for line: String in lines:
		_brush.fitted(line, at + Vector2(0.0, y * s), size, LINE_COLOR, surface.speed_text_width, align, 0.5)
		y += surface.speed_steps.z


# --- damage wireframes -----------------------------------------------------------------------------------------


# A hull's damage wireframe (`HudWires`) fitted into `rect` at its own aspect, `gain` times as bright, with `caption` in `size` above;
# nothing for no texture.
func _draw_wire(texture: Texture2D, rect: Rect2, caption: String, size: float, alpha: float = 1.0, gain: float = 1.0) -> void:
	if texture == null or rect.size.x <= 0.0 or rect.size.y <= 0.0:
		return
	_canvas.draw_texture_rect(texture, wire_rect(rect, texture.get_size()), false, Color(gain, gain, gain, alpha))
	if not caption.is_empty():
		_brush.fitted(caption, rect.position + Vector2(0.0, -4.0), size, LINE_COLOR, rect.size.x)


# What is damaged of the own ship, worst first, as many lines as there is room for: the part at the left, how it is at the right.
func _draw_own_damage(f: HudFrame, surface: HudSurface, s: float) -> void:
	var rect: Rect2 = surface.own_damage_rect
	if not f.own_stealth.is_empty() and surface.own_stealth_pos.y > rect.position.y:  # the stealth's word stands in the first of their rows
		rect = rect.grow_side(SIDE_TOP, rect.position.y - surface.own_stealth_pos.y - 4.0 * s)
	var step: float = maxf(surface.own_damage_step * s, float(HudBrush.LEAST_PX) + 1.0)
	var size: float = surface.own_damage_size * s
	var y: float = rect.position.y + float(HudBrush.px_of(size)) * HudBrush.CAP_HEIGHT
	for line: Dictionary in OwnDamageList.shown(f.own_damage, floori((rect.end.y - y) / step) + 1):
		var color: Color = HudLayout.damage_color(float(line["severity"]))
		var state: String = line["state"]
		_brush.text(state, Vector2(rect.end.x, y), size, color, HORIZONTAL_ALIGNMENT_RIGHT)
		var taken: float = _brush.width_of(state + " ", size) if not state.is_empty() else 0.0
		var label: String = line["label"]
		if _brush.width_of(label, size) > rect.size.x - taken:
			label = OwnDamageList.short_of(label)
		_brush.fitted(label, Vector2(rect.position.x, y), size, color, rect.size.x - taken)
		y += step


## The largest rect of `texture_size`'s aspect inside `rect`, centred in it.
static func wire_rect(rect: Rect2, texture_size: Vector2) -> Rect2:
	if texture_size.x <= 0.0 or texture_size.y <= 0.0:
		return rect
	var k: float = minf(rect.size.x / texture_size.x, rect.size.y / texture_size.y)
	var fitted: Vector2 = texture_size * k
	return Rect2(rect.get_center() - fitted * 0.5, fitted)
