class_name HudLayout
extends RefCounted
## The combat HUD's layout (architecture §15.9, D26), pure: `compute(input) -> HudFrame`. It projects with the camera's own
## matrices (clip = projection x view x point; behind the camera when clip.w <= 0; NDC to pixels with y down) so it agrees with
## `Camera3D.unproject_position`, and it knows nothing about nodes, fonts or drawing: `Hud` draws the frame it returns.
##
## Sizes scale with viewport height / 1080. Colours come from `Factions` (hostile red, friendly blue, neutral or unknown
## yellow; the HUD's own line work is green).

const BORESIGHT_RANGE_M: float = 1000.0
const MIN_SPEED_FOR_MARKER_MPS: float = 1.0
const MIN_BOX_PX: float = 24.0
## A target's box and a place's diamond are never wider than this: over a station they mark its middle, not its outline.
const MAX_BOX_PX: float = 320.0
## A place's diamond is this much wider than its box.
const NAV_GROW: float = 1.3
## Marks and labels stay this far off the window's edges, an arrow to something off screen farther, and as far off the gauges.
const VIEW_MARGIN_PX: float = 8.0
const EDGE_MARGIN_PX: float = 48.0
const ARROW_CLEAR_PX: float = 30.0
## In the cockpit view the console's screens begin here.
const COCKPIT_VIEW_BOTTOM_PX: float = 700.0
## The room the lines at the top centre, a roster row and a line of the objectives may take.
const TOP_LINES_PX: Vector2 = Vector2(760.0, 104.0)
const ROSTER_ROOM_PX: float = 420.0
## What the longest row takes more of it with text twice as large.
const ROSTER_MORE_PX: float = 600.0
const OBJECTIVES_ROOM_PX: float = 460.0
const GRID_SPAN_DEG: float = 30.0
const LINE_COLOR: Color = Factions.HUD_LINE_COLOR
const AMBER: Color = Color(1.0, 0.8, 0.2)
const RED: Color = Color(1.0, 0.3, 0.25)
## The octagon's grid: red, with the rings and own ship in the line colour.
const OCTAGON_GRID_COLOR: Color = Color(0.95, 0.12, 0.10)
const OCTAGON_GRID_ALPHA: float = 0.2  # dim enough that the radar's red hostile contacts stand off it
## The console's indicator lamps, by id: lit in this colour, dark otherwise.
const LAMP_COLORS: Dictionary = {&"assist": Color(0.92, 0.95, 1.0), &"guns": Color(1.0, 0.16, 0.12), &"lights": Color(0.92, 0.95, 1.0),
		&"track": Color(1.0, 0.16, 0.12)}
## The screens' heights in layout units; a screen's scale is its pixel height over this, so what it shows fits at any resolution.
const OCTAGON_UNITS: float = 300.0
const SIDE_SCREEN_UNITS: float = 250.0
## The right screen's charge bar: its share of the screen's width.
const CHARGE_BAR_WIDTH_SHARE: float = 40.0 / 640.0
## The wing roster, top left (at 1080 px; scaled): its first row's top-left corner, the row pitch and the hull bar.
const ROSTER_ORIGIN: Vector2 = Vector2(48.0, 48.0)
const ROSTER_ROW_PX: float = 24.0
const ROSTER_TEXT_PX: float = 18.0
const ROSTER_BAR: Vector2 = Vector2(64.0, 8.0)
## Where a capital's rows have what a system is doing, right of the row's start: clear of the longest label (`INTERCEPTORS`).
const SHIP_STATE_PX: float = 234.0
## The interaction hold's bar across the top (M7-T27): its share of the window's width, and its top and height (at 1080 px; scaled),
## above the status line.
const INTERACT_BAR_WIDTH_SHARE: float = 0.6
const INTERACT_BAR_TOP_PX: float = 6.0
const INTERACT_BAR_HEIGHT_PX: float = 10.0
## The acknowledgement line's baseline below the status line's (under AUTO-TRACK's, 26 px below it).
const ACK_BELOW_STATUS_PX: float = 56.0
## The skip prompt's text size (M7-T54): alone over a cinematic, it reads larger than an acknowledgement.
const PROMPT_TEXT_PX: float = 28.0
## The size of an autopilot's notice, px at 1080p.
const NOTICE_TEXT_PX: float = 28.0
## An autopilot's abort prompt sits this far below the acknowledgement line's baseline (M10-T100): what the autopilot says there
## (docking, the gate, a cargo visit) reads above the prompt, never under it.
const ABORT_BELOW_ACK_PX: float = 34.0
const STATUS_Y_PX: float = 36.0
const TRACKING_Y_PX: float = 64.0
## What stands before a target's people while it is marked as an objective.
const OBJECTIVE_WORD: String = "OBJECTIVE"
## The objectives list (M5-T05), top right (at 1080 px; scaled): the caption's baseline below the FPS counter, and the line pitch.
const OBJECTIVES_TOP_PX: float = 110.0
const OBJECTIVE_ROW_PX: float = 24.0
const OBJECTIVES_SIDE_PX: float = 48.0
## The protected ships' block under the objectives (M7-T54, at 1080 px; scaled): the gap above its caption, a row's pitch, and
## the hull bar under each name.
const ESCORT_GAP_PX: float = 14.0
const ESCORT_ROW_PX: float = 44.0
const ESCORT_NAME_PX: float = 22.0
const ESCORT_BAR: Vector2 = Vector2(240.0, 10.0)


## One wingman's line in the roster: the hull bar (outline `bar_rect`, filled to `hull`, in `color`), and the callsign and tag
## (`text`, baseline left at `text_pos`); `down` rows have an empty bar and read DOWN. A capital's system has what it is doing in a
## column of its own, `state` at `state_pos`.
class RosterRow extends RefCounted:
	var text: String = ""
	var text_pos: Vector2 = Vector2.ZERO
	var bar_rect: Rect2 = Rect2()
	var hull: float = 0.0
	var color: Color = Factions.FRIENDLY_COLOR
	var down: bool = false
	var state: String = ""
	var state_pos: Vector2 = Vector2.ZERO
	var state_color: Color = LINE_COLOR


static func compute(input: HudInput) -> HudFrame:
	var f := HudFrame.new()
	f.viewport_size = input.viewport_size
	f.size = input.viewport_size
	f.cockpit = input.cockpit
	f.scale = maxf(input.viewport_size.y / 1080.0, 0.25)  # a floor, so a degenerate viewport cannot ask for a zero-size font
	_markers(input, f)
	HudGaugesLayout.compute(input, f)
	_grid(input, f)
	_radar(input, f)
	HudStatusLayout.wing(input, f)
	HudStatusLayout.objectives(input, f)
	HudStatusLayout.escorts(input, f)
	_room(input, f)
	_target(input, f)
	_waypoint(input, f)
	CapitalMarksLayout.compute(input, f)
	MineMarks.compute(input, f)
	RepairMarks.compute(input, f)
	f.status_line = input.status_line
	f.items = HudSurface.ALL_ITEMS.duplicate()
	if not f.grid_visible:
		f.items.erase(HudSurface.GRID)
	f.lamps = {&"assist": input.assist, &"guns": input.armed and input.guns_ready, &"lights": input.running_lights, &"track": input.tracking}
	if on_screens(input):
		HudScreensLayout.split_onto_screens(input, f)
	elif not input.cockpit:
		f.items.append(HudSurface.PLATES)
	if not f.objective_lines.is_empty():
		f.items.append(HudSurface.OBJECTIVES)  # on the window in both views
	if not f.escort_rows.is_empty():
		f.items.append(HudSurface.ESCORT)
	if not f.capital_marks.is_empty():
		f.items.append(HudSurface.CAPITALS)  # on the window in both views: they line up with the world
	if not f.repair_marks.is_empty() or f.at_hand != null:
		f.items.append(HudSurface.REPAIRS)  # as well
	if not input.clock_text.is_empty():
		f.clock_text = input.clock_text
		f.clock_mark = input.clock_mark
		f.items.append(HudSurface.CLOCK)
	HudHitsLayout.compute(input, f)
	HudStatusLayout.interact(input, f)
	return f


## Whether the instruments are on the console's screens: the cockpit view, in a ship that has them.
static func on_screens(input: HudInput) -> bool:
	return input.cockpit and not input.screen_sizes.is_empty()


## Pixel position of a World-frame point and whether it is in front of the camera: `{"in_front": bool, "pos": Vector2}`.
## `pos` is meaningful only when `in_front`.
static func project(input: HudInput, point: Vector3) -> Dictionary:
	var p_view: Vector3 = input.camera_transform.affine_inverse() * point
	var clip: Vector4 = input.projection * Vector4(p_view.x, p_view.y, p_view.z, 1.0)
	if clip.w <= 1e-6:
		return {"in_front": false, "pos": Vector2.ZERO}
	var ndc := Vector2(clip.x / clip.w, clip.y / clip.w)
	return {"in_front": true, "pos": Vector2((ndc.x * 0.5 + 0.5) * input.viewport_size.x, (0.5 - ndc.y * 0.5) * input.viewport_size.y)}


static func on_screen(input: HudInput, pos: Vector2) -> bool:
	return pos.x >= 0.0 and pos.y >= 0.0 and pos.x <= input.viewport_size.x and pos.y <= input.viewport_size.y


# Where a mark may stand (over the console in the cockpit view), and what of the HUD is already there.
static func _room(input: HudInput, f: HudFrame) -> void:
	var s: float = f.scale
	f.view_area = Rect2(Vector2.ZERO, input.viewport_size)
	if on_screens(input):
		f.view_area.size.y = COCKPIT_VIEW_BOTTOM_PX * s
	f.keep_clear = f.plates.duplicate()
	f.keep_clear.append_array(input.covered)
	if not on_screens(input) and not (f.ack_line.is_empty() and input.status_line.is_empty()):
		var top := Vector2(TOP_LINES_PX.x * HudText.larger(), HudText.stacked(TOP_LINES_PX.y, s)) * s
		f.keep_clear.append(Rect2(Vector2(f.ack_pos.x - top.x * 0.5, 0.0), top))
	if not on_screens(input) and not f.roster_rows.is_empty():
		var first: Rect2 = f.roster_rows[0].bar_rect
		f.keep_clear.append(first.expand(Vector2(first.position.x + (ROSTER_ROOM_PX + ROSTER_MORE_PX * (HudText.larger() - 1.0)) * s, f.roster_rows[-1].text_pos.y)))
	if not f.objective_lines.is_empty() or not f.escort_rows.is_empty():
		var end := Vector2(input.viewport_size.x, OBJECTIVES_TOP_PX * s)
		if not f.objective_lines.is_empty():
			end.y = (f.objective_lines[-1]["pos"] as Vector2).y
		if not f.escort_rows.is_empty():
			end.y = f.escort_rows[-1].bar_rect.end.y
		var width: float = OBJECTIVES_ROOM_PX * s
		if HudText.scale > 1.0:
			width = maxf(width, HudStatusLayout.objectives_room(input.viewport_size, s) + OBJECTIVES_SIDE_PX * s)
		f.keep_clear.append(Rect2(end.x - width, (OBJECTIVES_TOP_PX - 20.0) * s, width, end.y - (OBJECTIVES_TOP_PX - 20.0) * s))


## Colour of a damage zone: the HUD's own green when untouched, then yellow, orange and red as it is wrecked (severity 0..1).
static func damage_color(severity: float) -> Color:
	if severity <= 0.0:
		return Factions.HUD_LINE_COLOR
	if severity < 0.34:
		return Color(1.0, 0.9, 0.2)
	if severity < 0.67:
		return Color(1.0, 0.55, 0.15)
	return RED


static func hull_color(fraction: float) -> Color:
	if fraction > 0.5:
		return Factions.HUD_LINE_COLOR
	if fraction > 0.25:
		return AMBER
	return RED


# --- boresight and velocity marker ---------------------------------------------------------------------------------


static func _markers(input: HudInput, f: HudFrame) -> void:
	var nose: Dictionary = project(input, input.sight_point if input.has_sight_point \
			else input.own_position - input.own_basis.z * BORESIGHT_RANGE_M)
	f.boresight_pos = nose["pos"]
	f.boresight_visible = bool(nose["in_front"]) and on_screen(input, f.boresight_pos)
	var velocity: Vector3 = relative_velocity(input)
	f.speed_mps = velocity.length()
	f.tracking = input.tracking
	_velocity_readout(input, f, velocity)
	if f.speed_mps < MIN_SPEED_FOR_MARKER_MPS or not input.show_velocity_marker:
		return
	var heading: Vector3 = velocity / f.speed_mps
	var prograde: Dictionary = project(input, input.own_position + heading * BORESIGHT_RANGE_M)
	if bool(prograde["in_front"]):
		f.velocity_pos = prograde["pos"]
		f.velocity_visible = on_screen(input, f.velocity_pos)
		return
	# Prograde is behind the camera: show retrograde (the point the ship is moving away from) instead.
	var retro: Dictionary = project(input, input.own_position - heading * BORESIGHT_RANGE_M)
	f.retrograde = true
	f.velocity_pos = retro["pos"]
	f.velocity_visible = bool(retro["in_front"]) and on_screen(input, f.velocity_pos)


## The ship's velocity against its reference (M6-T08): what the speed, the velocity marker, the drift sphere and the angles show.
static func relative_velocity(input: HudInput) -> Vector3:
	return input.own_velocity - input.reference_velocity if input.has_reference else input.own_velocity


# The speed with its direction against the nose, the reference's name, range and closing speed, and the altitude.
static func _velocity_readout(input: HudInput, f: HudFrame, velocity: Vector3) -> void:
	if f.speed_mps >= MIN_SPEED_FOR_MARKER_MPS:
		f.drift_dir = RadarModel.radar_direction(input.own_basis.transposed() * velocity)
		var angles: Vector2 = velocity_angles_deg(input.own_basis, velocity)
		f.velocity_h_deg = angles.x
		f.velocity_v_deg = angles.y
		f.velocity_angles_valid = true
	if input.has_reference:
		var offset: Vector3 = input.reference_position - input.own_position
		f.reference_range_m = offset.length()
		f.reference_valid = true
		f.reference_name = input.reference_name
		if f.reference_range_m > 1e-3:
			# Positive when the ship is closing on the reference: the ship's velocity relative to it, along the line to it.
			f.reference_closing_mps = (input.own_velocity - input.reference_velocity).dot(offset / f.reference_range_m)
	f.altitude_valid = not is_nan(input.altitude_m)
	if f.altitude_valid:
		f.altitude_m = input.altitude_m
		f.altitude_body = input.altitude_body


## Direction of `velocity` against the nose of a ship with orientation `basis` (-Z forward): `x` is the horizontal angle,
## positive to the right of the nose, in -180..180 (180 = flying backward); `y` the vertical angle, positive above the nose,
## in -90..90. A velocity of zero gives (0, 0).
static func velocity_angles_deg(basis: Basis, velocity: Vector3) -> Vector2:
	var v: Vector3 = basis.transposed() * velocity
	if v.length_squared() < 1e-12:
		return Vector2.ZERO
	var horizontal: float = rad_to_deg(atan2(v.x, -v.z))
	var vertical: float = rad_to_deg(atan2(v.y, Vector2(v.x, v.z).length()))
	return Vector2(horizontal, vertical)


# --- target box, edge arrow, lead ------------------------------------------------------------------------------------


static func _target(input: HudInput, f: HudFrame) -> void:
	var t: TargetReadout = input.target
	if t == null:
		return
	f.target_present = true
	f.target_name = t.display_name.to_upper()
	f.target_iff = "" if t.role == Targetable.Role.BEACON else Factions.table().display_name(t.faction).to_upper()
	if not t.condition.is_empty():
		f.target_iff += "  " + t.condition
	if not t.warning.is_empty():
		f.target_iff += "  " + t.warning
	f.target_range_m = t.range_m
	f.target_closing_mps = t.closing_mps
	f.target_locked = t.is_locked()
	f.target_lock_note = "  ".join(Array([HudLockNote.ARC[input.gun_bears], input.target_lock_note]).filter(func(part: String) -> bool: return not part.is_empty())) \
			if f.target_locked else ""
	f.target_hull = t.hull_fraction
	f.target_hull_word = ShipLife.word_of(t.hull_part)
	f.target_hull_word_color = hull_color(t.hull_fraction)
	f.target_healable = clampf(input.target_healable, 0.0, 1.0)
	f.target_relation = Factions.relation(input.faction, t.faction)
	f.target_color = TargetCategories.color_for(f.target_relation, t.role, t.faction, t.station)  # its category's: a civilian is not an ally (M7-T56)
	if t.role == Targetable.Role.BEACON:
		f.target_nav = true
	if input.target_unknown:
		# Too far to tell what it is (M5-T25): no name, no hull, no faction colour.
		f.target_name = TargetMenu.UNKNOWN_LABEL.to_upper()
		f.target_iff = ""
		f.target_hull = -1.0
		f.target_hull_word = ""
		f.target_relation = Factions.Relation.NEUTRAL
		f.target_color = TargetCategories.COLORS[TargetCategories.Category.UNKNOWN]
		f.target_nav = false
	if input.target_objective:
		f.target_color = TargetCategories.COLORS[TargetCategories.Category.OBJECTIVES]
		f.target_iff = (OBJECTIVE_WORD + "  " + f.target_iff).strip_edges()
	if f.target_nav and input.approach_cue != null:
		_cue(input.approach_cue, f)
	var marked: Vector3 = t.position
	var shown: Dictionary = project(input, marked)
	var edge: Dictionary = {}
	if not _in_view(f, shown):
		# Its middle is out of the picture, but its hull may still fill it: then the box goes on that.
		edge = edge_arrow(input, f, t.position)
		marked = _hull_toward(input, t, edge["pos"])
		shown = project(input, marked)
	if _in_view(f, shown):
		f.target_on_screen = true
		f.target_box = _box_around(input, f, t, marked, shown["pos"])
	else:
		f.edge_arrow_pos = edge["pos"]
		f.edge_arrow_angle = edge["angle"]
		f.edge_arrow_visible = true
		f.edge_arrow_named = on_screens(input) and not input.target_screen_seen
	if f.target_nav or not f.target_locked:
		return  # a place to fly to, not to shoot at (M7-T27), or shot at by eye: no lead
	if not t.subsystem.is_empty() and not input.target_unknown:
		_subsystem(input, f, t)
	if not input.armed or f.target_relation == Factions.Relation.FRIENDLY:
		return  # no gun to lead with, or nobody to shoot at
	if input.is_beam:
		# Nothing to lead: the mark stands on the target itself, or the part picked, while the beam reaches it.
		var there: Dictionary = project(input, t.aim_position())
		if input.beam_reaches and bool(there["in_front"]):
			f.lead_pos = there["pos"]
			f.lead_visible = on_screen(input, f.lead_pos)
		return
	# The lead: where the bolt meets the target (a picked subsystem's point), from the mean muzzle position, hidden when there is no solution in range.
	var lead: Dictionary = InterceptMath.solve(input.muzzle_position, input.own_velocity, t.aim_position(), t.velocity,
			input.weapon_speed_mps, input.weapon_lifetime_s)
	if bool(lead["ok"]):
		var at: Dictionary = project(input, lead["lead_point"])
		if bool(at["in_front"]):
			f.lead_pos = at["pos"]
			f.lead_visible = on_screen(input, f.lead_pos)
			f.lead_tof_s = float(lead["t"])


# The picked kind's line (its count standing, the part aimed at and its state), its state colour and its marker on the hull
# (M10-T18; by kind, M10-T65). A kind with none left has no marker: the guns lead the whole ship.
static func _subsystem(input: HudInput, f: HudFrame, t: TargetReadout) -> void:
	var sub: Dictionary = t.subsystem
	var part: String = CapitalSubsystems.part_label(sub)
	f.subsystem_line = "%s  %s%s" % [sub["label"], part + "  " if not part.is_empty() else "", CapitalSubsystems.state_text(sub)]
	f.subsystem_fraction = float(sub["fraction"])
	f.subsystem_color = hull_color(f.subsystem_fraction) if bool(sub["works"]) else Factions.UNIDENTIFIED_COLOR
	if not bool(sub["works"]):
		return
	var shown: Dictionary = project(input, t.aim_position())
	if bool(shown["in_front"]) and on_screen(input, shown["pos"]):
		f.subsystem_marker_visible = true
		f.subsystem_marker_pos = shown["pos"]


static func _in_view(f: HudFrame, shown: Dictionary) -> bool:
	return bool(shown["in_front"]) and f.view_area.has_point(shown["pos"])


# The point of the target's hull nearest to what the pilot sees at `at` (px), as far off as the target is; its middle when none of its
# bounding sphere reaches there.
static func _hull_toward(input: HudInput, t: TargetReadout, at: Vector2) -> Vector3:
	if not input.target_hull_near.is_valid():
		return t.position
	var ndc := Vector2(at.x / input.viewport_size.x * 2.0 - 1.0, 1.0 - at.y / input.viewport_size.y * 2.0)
	var lens: Projection = input.projection
	var way: Vector3 = input.camera_transform.basis * Vector3((ndc.x + lens.z.x) / lens.x.x, (ndc.y + lens.z.y) / lens.y.y, -1.0).normalized()
	var to_target: Vector3 = t.position - input.camera_transform.origin
	if to_target.distance_to(way * maxf(to_target.dot(way), 0.0)) > t.bounding_radius:
		return t.position
	return input.target_hull_near.call(input.camera_transform.origin + way * to_target.length())


# A square as wide as the target's bounding sphere looks round `marked`, the point of it at `centre` px, between `MIN_BOX_PX` and
# `MAX_BOX_PX`, inside the view. One at its widest marks something far bigger than itself, so it may also step off the gauges.
static func _box_around(input: HudInput, f: HudFrame, t: TargetReadout, marked: Vector3, centre: Vector2) -> Rect2:
	var half: float = 0.5 * MIN_BOX_PX * f.scale
	if t.bounding_radius > 0.0:
		var right: Vector3 = input.camera_transform.basis.x
		var edge: Dictionary = project(input, marked + right * t.bounding_radius)
		if bool(edge["in_front"]):
			half = maxf(half, ((edge["pos"] as Vector2) - centre).length())
	var most: float = 0.5 * MAX_BOX_PX * f.scale / (NAV_GROW if f.target_nav else 1.0)
	var area: Rect2 = f.view_area.grow(-VIEW_MARGIN_PX * f.scale)
	var grown: float = minf(half, most) * (NAV_GROW - 1.0) if f.target_nav else 0.0  # the diamond's tips
	var box := Rect2(centre, Vector2.ZERO).grow(minf(half, most) + grown)
	box = HudPlacing.clear(box, area, f.keep_clear) if half > most else HudPlacing.inside(box, area)
	return box.grow(-grown)


## Near the view's border and clear of the gauges, pointing the way to a point that is off screen or behind the camera:
## `{"pos": Vector2, "angle": float}`.
static func edge_arrow(input: HudInput, f: HudFrame, point: Vector3) -> Dictionary:
	var p_view: Vector3 = input.camera_transform.affine_inverse() * point
	var dir := Vector2(p_view.x, -p_view.y)  # screen frame: x right, y down; the side the target is on
	if dir.length() < 1e-4:
		dir = Vector2(0.0, 1.0)  # dead ahead of or behind the camera's axis: point down
	dir = dir.normalized()
	var taken: Array[Rect2] = []
	for rect: Rect2 in f.keep_clear:
		taken.append(rect.grow(ARROW_CLEAR_PX * f.scale))
	return {"pos": HudPlacing.edge_point(f.view_area.grow(-EDGE_MARGIN_PX * f.scale), input.viewport_size * 0.5, dir, taken), "angle": dir.angle()}


# --- route waypoint (M3-T09) -------------------------------------------------------------------------------------------


# The route's next waypoint: a marker where it projects, or an edge arrow, with its label and range. A waypoint that sits
# on the selected target shows no marker of its own: the target's mark already names it and gives its range, and two labels
# on one spot ran into each other (M8-T33's play-test). Its square brackets on the radar stay.
static func _waypoint(input: HudInput, f: HudFrame) -> void:
	if not input.has_waypoint:
		return
	f.waypoint_radar_index = f.radar_plot.ids.find(input.waypoint_id) if input.waypoint_id != 0 else -1
	if input.waypoint_id != 0 and input.target != null and input.selected_id == input.waypoint_id:
		return
	f.waypoint_present = true
	f.waypoint_color = TargetCategories.COLORS[TargetCategories.Category.OBJECTIVES if input.waypoint_objective
			else TargetCategories.Category.NAVIGATION]
	f.waypoint_label = input.waypoint_label
	f.waypoint_range_m = input.own_position.distance_to(input.waypoint_near if input.waypoint_near.is_finite() else input.waypoint_position)
	var shown: Dictionary = project(input, input.waypoint_position)
	if bool(shown["in_front"]) and f.view_area.has_point(shown["pos"]):
		f.waypoint_on_screen = true
		f.waypoint_pos = shown["pos"]
		return
	var edge: Dictionary = edge_arrow(input, f, input.waypoint_position)
	f.waypoint_edge_visible = true
	f.waypoint_edge_pos = edge["pos"]
	f.waypoint_edge_angle = edge["angle"]


# --- targeting grid --------------------------------------------------------------------------------------------------


static func _grid(input: HudInput, f: HudFrame) -> void:
	f.grid_visible = input.cockpit or input.show_grid
	if on_screens(input):
		f.grid_visible = false  # its place is the octagon
	if not f.grid_visible:
		return
	var side: float = 260.0 * f.scale
	fill_grid(input, f, Rect2(Vector2(input.viewport_size.x * 0.5 - side * 0.5, input.viewport_size.y * 0.6 - side * 0.5), Vector2(side, side)))


# The grid on `surface`, in `rect`, with the marker for the selected target. Public for `HudScreensLayout`, which fills the octagon's.
static func fill_grid(input: HudInput, surface: HudSurface, rect: Rect2) -> void:
	surface.grid_visible = true
	surface.grid_rect = rect
	var side: float = minf(rect.size.x, rect.size.y)
	var t: TargetReadout = input.target
	if t == null:
		return
	# The target's bearing in the ship's frame, as angles off the nose: azimuth right and elevation up.
	var rel: Vector3 = input.own_basis.transposed() * (t.position - input.own_position)
	if -rel.z <= 1e-4:
		return  # behind the beam: no marker (the edge arrow covers it)
	var az: float = rad_to_deg(atan2(rel.x, -rel.z))
	var el: float = rad_to_deg(atan2(rel.y, -rel.z))
	surface.grid_marker_inside = absf(az) <= GRID_SPAN_DEG and absf(el) <= GRID_SPAN_DEG
	var nx: float = clampf(az / GRID_SPAN_DEG, -1.0, 1.0)
	var ny: float = clampf(el / GRID_SPAN_DEG, -1.0, 1.0)
	surface.grid_marker = rect.get_center() + Vector2(nx, -ny) * side * 0.5
	surface.grid_marker_visible = true


# --- radar -------------------------------------------------------------------------------------------------------------


static func _radar(input: HudInput, f: HudFrame) -> void:
	var contacts: RadarContacts = input.radar_contacts if input.radar_contacts != null else RadarContacts.from_infos(input.contacts)
	f.radar_plot = RadarModel.plot(contacts, input.selected_id, input.own_position, input.own_basis, input.faction,
			0 if input.target_unknown else input.selected_id)


# The approach cue's readout and bar for the target's box and panel (M8-T18): calm while on course, amber to brake or turn, red
# when it can no longer stop in reach.
static func _cue(cue: ApproachCue, f: HudFrame) -> void:
	f.cue_present = true
	f.cue_text = cue.readout_text()
	f.cue_fill = cue.bar_fill()
	f.cue_mark = cue.bar_mark()
	match cue.state:
		ApproachCue.State.OVERSHOOT:
			f.cue_color = RED
		ApproachCue.State.BRAKE, ApproachCue.State.ADJUST_COURSE:
			f.cue_color = AMBER
		_:
			f.cue_color = f.target_color
