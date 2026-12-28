class_name HudLayout
extends RefCounted
## The combat HUD's layout (architecture §15.9, D26), pure: `compute(input) -> HudFrame`. It projects with the camera's own
## matrices (clip = projection x view x point; behind the camera when clip.w <= 0; NDC to pixels with y down) so it agrees with
## `Camera3D.unproject_position`, and it knows nothing about nodes, fonts or drawing: `Hud` draws the frame it returns.
##
## Sizes scale with viewport height / 1080. Colours come from `Factions` (hostile red, friendly blue, neutral or unknown
## yellow; the HUD's own line work is green).

const BORESIGHT_RANGE_M: float = 1000.0
## The room the REF and ALT lines have beside the drift sphere, layout px (the cockpit's is centred, so it is the full width).
const CHASE_SPEED_TEXT_PX: float = 248.0
const COCKPIT_SPEED_TEXT_PX: float = 268.0
const MIN_SPEED_FOR_MARKER_MPS: float = 1.0
const MIN_BOX_PX: float = 24.0
const EDGE_MARGIN_PX: float = 48.0
const GRID_SPAN_DEG: float = 30.0
const LINE_COLOR: Color = Factions.HUD_LINE_COLOR
const AMBER: Color = Color(1.0, 0.8, 0.2)
const RED: Color = Color(1.0, 0.3, 0.25)
## The octagon's grid (M3-T29): red, with the rings and own ship in the line colour.
## The chase view's radar radius at 1080p; a bigger radar draws everything on it larger by the same ratio.
const RADAR_RADIUS_UNITS: float = 78.0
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
const PROMPT_TEXT_PX: float = 24.0
## The size of an autopilot's notice, px at 1080p.
const NOTICE_TEXT_PX: float = 24.0
## An autopilot's abort prompt sits this far below the acknowledgement line's baseline (M10-T100): what the autopilot says there
## (docking, the gate, a cargo visit) reads above the prompt, never under it.
const ABORT_BELOW_ACK_PX: float = 34.0
const STATUS_Y_PX: float = 36.0
## The objectives list (M5-T05), top right (at 1080 px; scaled): the caption's baseline below the FPS counter, and the line pitch.
const OBJECTIVES_TOP_PX: float = 110.0
const OBJECTIVE_ROW_PX: float = 24.0
## The protected ships' block under the objectives (M7-T54, at 1080 px; scaled): the gap above its caption, a row's pitch, and
## the hull bar under each name.
const ESCORT_GAP_PX: float = 14.0
const ESCORT_ROW_PX: float = 44.0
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
	_target(input, f)
	_gauges(input, f)
	_grid(input, f)
	_radar(input, f)
	_waypoint(input, f)
	CapitalMarksLayout.compute(input, f)
	MineMarks.compute(input, f)
	RepairMarks.compute(input, f)
	HudStatusLayout.wing(input, f)
	HudStatusLayout.objectives(input, f)
	HudStatusLayout.escorts(input, f)
	f.status_line = input.status_line
	f.items = HudSurface.ALL_ITEMS.duplicate()
	if not f.grid_visible:
		f.items.erase(HudSurface.GRID)
	f.lamps = {&"assist": input.assist, &"guns": input.armed and input.guns_ready, &"lights": input.running_lights, &"track": input.tracking}
	if on_screens(input):
		HudScreensLayout.split_onto_screens(input, f)
	if not f.objective_lines.is_empty():
		f.items.append(HudSurface.OBJECTIVES)  # on the window in both views
	if not f.escort_rows.is_empty():
		f.items.append(HudSurface.ESCORT)
	if not f.capital_marks.is_empty():
		f.items.append(HudSurface.CAPITALS)  # on the window in both views: they line up with the world
	if not f.repair_marks.is_empty() or f.at_hand != null:
		f.items.append(HudSurface.REPAIRS)  # as well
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
	f.target_name = t.display_name
	f.target_iff = "" if t.role == Targetable.Role.BEACON else Factions.table().display_name(t.faction).to_upper()
	if t.disabled:
		f.target_iff += "  DISABLED"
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
		f.target_name = TargetMenu.UNKNOWN_LABEL
		f.target_iff = ""
		f.target_hull = -1.0
		f.target_hull_word = ""
		f.target_relation = Factions.Relation.NEUTRAL
		f.target_color = TargetCategories.COLORS[TargetCategories.Category.UNKNOWN]
		f.target_nav = false
	if f.target_nav and input.approach_cue != null:
		_cue(input.approach_cue, f)
	var shown: Dictionary = project(input, t.position)
	if bool(shown["in_front"]) and on_screen(input, shown["pos"]):
		f.target_on_screen = true
		f.target_box = _box_around(input, f, t, shown["pos"])
	else:
		var edge: Dictionary = edge_arrow(input, f, t.position)
		f.edge_arrow_pos = edge["pos"]
		f.edge_arrow_angle = edge["angle"]
		f.edge_arrow_visible = true
	if f.target_nav or not f.target_locked:
		return  # a place to fly to, not to shoot at (M7-T27), or shot at by eye: no lead
	if not t.subsystem.is_empty() and not input.target_unknown:
		_subsystem(input, f, t)
	if not input.armed:
		return  # no gun to lead with
	if input.is_beam:
		# Nothing to lead: the diamond stands on the target itself, or the part picked, while the beam reaches it.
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


# A square at least MIN_BOX_PX (scaled) wide, or the target's projected bounding radius if that is larger.
static func _box_around(input: HudInput, f: HudFrame, t: TargetReadout, centre: Vector2) -> Rect2:
	var half: float = 0.5 * MIN_BOX_PX * f.scale
	if t.bounding_radius > 0.0:
		var right: Vector3 = input.camera_transform.basis.x
		var edge: Dictionary = project(input, t.position + right * t.bounding_radius)
		if bool(edge["in_front"]):
			half = maxf(half, ((edge["pos"] as Vector2) - centre).length())
	return Rect2(centre - Vector2(half, half), Vector2(half, half) * 2.0)


## On the screen border, pointing the way to a point that is off screen or behind the camera: `{"pos": Vector2, "angle": float}`.
static func edge_arrow(input: HudInput, f: HudFrame, point: Vector3) -> Dictionary:
	var p_view: Vector3 = input.camera_transform.affine_inverse() * point
	var dir := Vector2(p_view.x, -p_view.y)  # screen frame: x right, y down; the side the target is on
	if dir.length() < 1e-4:
		dir = Vector2(0.0, 1.0)  # dead ahead of or behind the camera's axis: point down
	dir = dir.normalized()
	var half: Vector2 = input.viewport_size * 0.5 - Vector2.ONE * EDGE_MARGIN_PX * f.scale
	# Scale `dir` out from the centre until it meets the inset border.
	var k: float = minf(half.x / maxf(absf(dir.x), 1e-6), half.y / maxf(absf(dir.y), 1e-6))
	return {"pos": input.viewport_size * 0.5 + dir * k, "angle": dir.angle()}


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
	f.waypoint_label = input.waypoint_label
	f.waypoint_range_m = input.own_position.distance_to(input.waypoint_near if input.waypoint_near.is_finite() else input.waypoint_position)
	var shown: Dictionary = project(input, input.waypoint_position)
	if bool(shown["in_front"]) and on_screen(input, shown["pos"]):
		f.waypoint_on_screen = true
		f.waypoint_pos = shown["pos"]
		return
	var edge: Dictionary = edge_arrow(input, f, input.waypoint_position)
	f.waypoint_edge_visible = true
	f.waypoint_edge_pos = edge["pos"]
	f.waypoint_edge_angle = edge["angle"]


# --- bottom-edge gauges --------------------------------------------------------------------------------------------


static func _gauges(input: HudInput, f: HudFrame) -> void:
	f.hull_fraction = clampf(input.hull_fraction, 0.0, 1.0)
	f.hull_color = hull_color(f.hull_fraction)
	f.hull_word = ShipLife.word_of(input.hull_part)
	f.hull_healable = clampf(input.hull_healable, 0.0, 1.0)
	f.god = input.god
	f.own_stealth = HudLockNote.OWN[input.own_spotted]
	f.own_stealth_color = HudLockNote.own_color(input.own_spotted)
	f.fuel_fraction = clampf(input.fuel_fraction, 0.0, 1.0)
	f.fuel_unlimited = input.fuel_unlimited
	f.own_layout = input.damage_layout
	f.own_zones = input.damage_zones
	f.own_wire = input.own_wire
	f.charge_fraction = clampf(input.charge_fraction, 0.0, 1.0)
	f.armed = input.armed or not input.tool_text.is_empty()
	f.fire_mode = input.fire_mode
	f.charge_text = ("CHARGE  %s %s" % [input.fire_mode, input.beams if input.gun_bears < 0 else HudLockNote.ARC[input.gun_bears]]).strip_edges().to_upper()
	if input.shield_up:  # no longer than the bar under it
		f.charge_text = "%s  SHIELD UP" % (("%s ON" % input.fire_mode).to_upper() if input.beams.to_lower() == "on" else "CHARGE")
	if input.tubes.z >= 0:
		f.charge_text = tubes_text(input.fire_mode, input.tubes)
	if input.missiles_left >= 0:  # how many are left shows in every mode; while they are chosen the bar is the next one's
		f.charge_text = "MISSILES  %d" % input.missiles_left if input.missiles_chosen \
				else "%s  MSL %d" % [f.charge_text, input.missiles_left]
	if not input.tool_text.is_empty():
		f.charge_text = input.tool_text
	var w: float = input.viewport_size.x
	var h: float = input.viewport_size.y
	var s: float = f.scale
	var bar := Vector2(260.0, 14.0) * s
	var margin: float = 48.0 * s
	f.speed_pos = Vector2(w * 0.5, h - 76.0 * s)  # room for three lines under it
	f.speed_align_right = not input.cockpit
	f.speed_text_width = COCKPIT_SPEED_TEXT_PX * s
	if not input.cockpit:
		# Chase view: the ship fills the middle, so the readout sits above the radar in the bottom-right corner,
		# with room under it for the REF and ALT lines even when the name wraps.
		f.speed_pos = Vector2(w - margin, h - 56.0 * s - 38.0 * s - 2.0 * 78.0 * s - 84.0 * s)
		f.speed_text_width = CHASE_SPEED_TEXT_PX * s
	f.hull_rect = Rect2(Vector2(margin, h - 96.0 * s), bar)
	f.fuel_rect = Rect2(Vector2(margin, h - 56.0 * s), bar)
	f.charge_rect = Rect2(Vector2(w - margin - bar.x, h - 56.0 * s), bar)
	f.running_lights_dark = not input.running_lights
	f.running_lights_text = "LIGHTS OFF" if f.running_lights_dark else "LIGHTS ON"
	f.running_lights_pos = f.charge_rect.position + Vector2(0.0, -28.0 * s)
	var outline := Vector2(150.0, 112.0) * s
	f.own_silhouette_rect = Rect2(Vector2(margin, h - 104.0 * s - outline.y - 24.0 * s), outline)


## What the charge bar says of a capital's launch tubes (`HudInput.tubes`): `MISSILES  3/4  37 LEFT`.
static func tubes_text(mode: String, tubes: Vector3i) -> String:
	var said: String = "EMPTY" if tubes.z == 0 else "TUBES LOST" if tubes.y == 0 else "%d/%d  %d LEFT" % [tubes.x, tubes.y, tubes.z]
	return "%s  %s" % [mode.to_upper(), said]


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
	f.radar_radius_px = RADAR_RADIUS_UNITS * f.scale
	f.radar_centre = Vector2(input.viewport_size.x * 0.5, input.viewport_size.y - 216.0 * f.scale)
	if not input.cockpit:
		# Chase view: bottom-right corner, over the charge bar.
		f.radar_centre = Vector2(input.viewport_size.x - 48.0 * f.scale - 138.0 * f.scale, input.viewport_size.y - 56.0 * f.scale - 38.0 * f.scale - f.radar_radius_px)
	if input.target != null and input.target.damage_layout != DamageZones.Layout.NONE and not input.target_unknown:
		f.target_layout = input.target.damage_layout
		f.target_zones = input.target.damage_zones
	if input.target != null and input.target_wire != null:
		f.target_wire = input.target_wire
		f.target_wire_alpha = input.target_wire_alpha
		var outline := Vector2(150.0, 112.0) * f.scale
		if input.cockpit:
			f.target_silhouette_rect = Rect2(f.radar_centre + Vector2(f.radar_radius_px + 28.0 * f.scale, -outline.y * 0.5), outline)
		else:
			f.target_silhouette_rect = Rect2(f.radar_centre + Vector2(-f.radar_radius_px - 28.0 * f.scale - outline.x, -outline.y * 0.5), outline)
	f.drift_radius_px = 58.0 * f.scale
	# Beside the speed readout: to its left, on the same lines (the readout is right-aligned in the chase view, centred in the cockpit).
	if input.cockpit:
		f.drift_centre = f.speed_pos + Vector2(-COCKPIT_SPEED_TEXT_PX * 0.5 * f.scale - f.drift_radius_px - 8.0 * f.scale, -30.0 * f.scale)
	else:
		f.drift_centre = f.speed_pos + Vector2(-(CHASE_SPEED_TEXT_PX + 8.0) * f.scale - f.drift_radius_px, 0.0)
	var contacts: RadarContacts = input.radar_contacts if input.radar_contacts != null else RadarContacts.from_infos(input.contacts)
	var before_us: int = Time.get_ticks_usec()
	f.radar_plot = RadarModel.plot(contacts, input.selected_id, input.own_position, input.own_basis, input.faction,
			0 if input.target_unknown else input.selected_id)
	f.radar_plot_us = Time.get_ticks_usec() - before_us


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


## The roster's short form of a wingman's activity: `FORM`, `ATK RAIDER 3` (the target when known), `EVADE`, `DOWN`...
static func roster_tag(behaviour: String, target: String = "", down: bool = false) -> String:
	return HudStatusLayout.roster_tag(behaviour, target, down)


## A prompt and its hold's bar alone, placed as the HUD places an interaction's.
static func prompt_frame(viewport: Vector2, prompt: String, progress: float, below_ack: bool = false) -> HudFrame:
	return HudStatusLayout.prompt_frame(viewport, prompt, progress, below_ack)


## The objectives list's line for one objective.
static func objective_text(objective: Dictionary) -> String:
	return HudStatusLayout.objective_text(objective)


## A protected ship's line over its bar.
static func escort_text(escort: Dictionary) -> String:
	return HudStatusLayout.escort_text(escort)


# The left screen's surface, for the tests.
static func _left_screen(size: Vector2) -> HudSurface:
	return HudScreensLayout.left_screen(size)
