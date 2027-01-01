class_name HudScreensLayout
extends RefCounted
## The cockpit console's three screens (octagon, left, right): `HudLayout.compute` moves what is not on the window onto them here.
## `HudLayout.fill_grid` and `HudStatusLayout.roster_rows` are the layout's own, shared with this file and not for other callers.
##
## A screen has a fixed size in the cabin, so its text grows less than the window's (`HudText`): as far as everything on it still fits.

const OCTAGON_MOST: float = 1.35
const LEFT_MOST: float = 1.3
const RIGHT_MOST: float = 1.35
## The hull bar's caption on the left screen starts out larger than the rest, and so does the speed, which keeps its size.
const LEFT_HULL_MOST: float = 1.25
## The room the wing's rows have on the right screen with the largest text, layout px.
const ROWS_ROOM_PX: float = 78.0


# The cockpit view with screens: the window keeps only what must line up with the world; everything else goes to the console.
static func split_onto_screens(input: HudInput, f: HudFrame) -> void:
	f.items = [HudSurface.BORESIGHT, HudSurface.VELOCITY, HudSurface.TARGET_MARKS, HudSurface.WAYPOINT]
	f.roster_rows = []
	f.screens = {}
	for id: StringName in input.screen_sizes:
		var size: Vector2 = input.screen_sizes[id]
		match id:
			&"octagon":
				f.screens[id] = octagon_screen(input, size)
			&"left":
				f.screens[id] = left_screen(size)
			&"right":
				f.screens[id] = right_screen(input, size)


static func _screen(size: Vector2, units: float) -> HudSurface:
	var surface := HudSurface.new()
	surface.size = size
	surface.scale = size.y / units
	return surface


# Larger text moves what stands on a screen from its default place (px at the screen's scale) to the one it has at the largest text
# there is room for.
static func _at(by_default: float, at_most: float, most: float) -> float:
	if HudText.scale <= 1.0:
		return by_default
	return lerpf(by_default, at_most, clampf((HudText.scale - 1.0) / (most - 1.0), 0.0, 1.0))


# Radar and tactical grid: a red grid filling the display, the sphere over it, and AUTO-TRACK across the top when it is on.
static func octagon_screen(input: HudInput, size: Vector2) -> HudSurface:
	var surface: HudSurface = _screen(size, HudLayout.OCTAGON_UNITS)
	surface.items = [HudSurface.GRID, HudSurface.RADAR, HudSurface.TRACKING]
	surface.text_most = OCTAGON_MOST
	surface.grid_color = HudLayout.OCTAGON_GRID_COLOR
	surface.grid_line_alpha = HudLayout.OCTAGON_GRID_ALPHA
	HudLayout.fill_grid(input, surface, Rect2(Vector2.ZERO, size))
	surface.radar_centre = size * 0.5
	surface.radar_radius_px = 0.40 * size.y
	surface.radar_labels = true
	surface.tracking_pos = Vector2(size.x * 0.5, 30.0 * surface.scale)
	return surface


# Own ship: damage wireframe and drift sphere above, the speed large with its angles and reference under them, and at the bottom the hull as
# a thick full-width bar: in the cockpit view this screen is its only place, so it reads first.
static func left_screen(size: Vector2) -> HudSurface:
	var surface: HudSurface = _screen(size, HudLayout.SIDE_SCREEN_UNITS)
	var s: float = surface.scale
	var width: float = size.x / s  # in layout units
	surface.items = [HudSurface.SPEED, HudSurface.HULL_BAR, HudSurface.FUEL_BAR, HudSurface.RUNNING_LIGHTS, HudSurface.DRIFT, HudSurface.OWN_SILHOUETTE]
	surface.own_silhouette_rect = Rect2(Vector2(8.0, 22.0) * s, Vector2(minf(130.0, width * 0.38), 78.0) * s)
	surface.text_most = LEFT_MOST
	surface.own_damage_size = HudText.of(HudPainter.DAMAGE_SIZE, LEFT_MOST)
	surface.own_damage_step = HudPainter.DAMAGE_LINE_PX * HudText.grown(HudPainter.DAMAGE_SIZE, s, LEFT_MOST)
	surface.wire_caption_size = HudText.of(14.0, LEFT_MOST)  # as the drift sphere's across from it
	surface.drift_radius_px = 38.0 * s
	surface.drift_centre = Vector2(width - 8.0 - 38.0, 22.0 + 38.0) * s
	surface.speed_pos = Vector2(width * 0.5, _at(164.0, 158.5, LEFT_MOST)) * s
	surface.speed_steps = Vector3(24.0, 22.0, _at(19.0, 21.0, LEFT_MOST))
	surface.speed_size = 36.0
	surface.speed_text_width = (width - 16.0) * s
	surface.speed_max_lines = 2  # REF and ALT: a third would run into the hull bar
	surface.running_lights_pos = Vector2(_at(54.0, 59.0, LEFT_MOST), _at(18.0, 19.0, LEFT_MOST)) * s  # the top row, beside YOU: the speed block below runs wide
	surface.own_stealth_pos = Vector2(158.0, 18.0) * s  # the same row, after the lights: the altitude runs beside the hull bar's caption
	if HudText.scale > 1.0:  # larger, between the wireframe and the sphere
		surface.own_stealth_pos = Vector2(146.0, 46.0) * s
	var beside: float = surface.own_silhouette_rect.end.x / s + 6.0
	var under: float = _at(26.0, 28.0, LEFT_MOST)
	surface.own_damage_rect = Rect2(Vector2(beside, under) * s, Vector2(surface.drift_centre.x / s - 38.0 - 6.0 - beside, 104.0 - under) * s)
	surface.fuel_rect = Rect2(Vector2(8.0, _at(122.0, 125.0, LEFT_MOST)) * s, Vector2(60.0, 5.0) * s)  # under the silhouette, left of the speed
	surface.hull_rect = Rect2(Vector2(8.0, 219.0) * s, Vector2(width - 16.0, 26.0) * s)
	surface.bar_caption_size = HudText.of(20.0, LEFT_HULL_MOST)
	surface.hull_percent = true
	surface.hull_word_inside = true
	return surface


# The selected target across the full width, a divider, then the small charge bar at the right edge with the wing and the lines to its left.
static func right_screen(input: HudInput, size: Vector2) -> HudSurface:
	var surface: HudSurface = _screen(size, HudLayout.SIDE_SCREEN_UNITS)
	var s: float = surface.scale
	var width: float = size.x / s
	surface.items = [HudSurface.TARGET_PANEL, HudSurface.TARGET_SILHOUETTE, HudSurface.CHARGE_BAR, HudSurface.STATUS, HudSurface.ACK, HudSurface.ROSTER]
	surface.text_most = RIGHT_MOST
	surface.target_panel_pos = Vector2(8.0, _at(36.0, 41.0, RIGHT_MOST)) * s
	surface.panel_steps = Vector3(_at(HudPainter.PANEL_WHO_PX, -24.0, RIGHT_MOST), _at(HudPainter.PANEL_RANGE_PX, 20.5, RIGHT_MOST), _at(HudPainter.PANEL_PART_PX, 19.5, RIGHT_MOST))
	surface.target_bar_rect = Rect2(Vector2(8.0, _at(61.0, 66.0, RIGHT_MOST)) * s, Vector2(width * 0.52, 8.0) * s)
	surface.target_silhouette_rect = Rect2(Vector2(width - 8.0 - 108.0, 6.0) * s, Vector2(108.0, 78.0) * s)
	surface.target_text_width = (width - 8.0 - 108.0 - 8.0 - 8.0) * s  # clear of the silhouette
	surface.divider_y = _at(90.0, 97.0, RIGHT_MOST) * s
	var bar_width: float = width * HudLayout.CHARGE_BAR_WIDTH_SHARE
	surface.charge_vertical = true
	var caption_y: float = _at(106.0, 115.0, RIGHT_MOST)
	surface.charge_caption_pos = Vector2(width - 6.0, caption_y) * s
	surface.charge_rect = Rect2(Vector2(width - 6.0 - bar_width, caption_y + 8.0) * s, Vector2(bar_width, 250.0 - caption_y - 8.0 - 6.0) * s)
	var text_width: float = width - 8.0 - 6.0 - bar_width - 8.0
	surface.roster_caption_pos = Vector2(8.0, caption_y) * s
	var pitch: float = clampf(ROWS_ROOM_PX / maxf(float(input.roster.size()), 1.0), 20.0, 20.0 * RIGHT_MOST)
	var rows_most: float = clampf(pitch / 17.5, 1.0, RIGHT_MOST)
	pitch = _at(20.0, pitch, RIGHT_MOST)
	surface.roster_text_size = HudText.of(17.0, rows_most)
	surface.roster_rows = HudStatusLayout.roster_rows(input, Vector2(8.0, caption_y + _at(6.0, 4.0, RIGHT_MOST)) * s, s, pitch, HudText.grown(17.0, s, rows_most))
	surface.roster_text_width = (text_width - HudLayout.ROSTER_BAR.x - 10.0) * s  # a long tag stops short of the charge bar
	surface.lines_centred = false
	surface.lines_width = text_width * s
	surface.ack_pos = Vector2(8.0, _at(206.0, 211.0, RIGHT_MOST)) * s
	surface.status_pos = Vector2(8.0, _at(224.0, 229.0, RIGHT_MOST)) * s  # room for a second line
	return surface
