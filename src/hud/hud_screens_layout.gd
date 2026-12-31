class_name HudScreensLayout
extends RefCounted
## The cockpit console's three screens (octagon, left, right): `HudLayout.compute` moves what is not on the window onto them here.
## `HudLayout.fill_grid` and `HudStatusLayout.roster_rows` are the layout's own, shared with this file and not for other callers.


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


# Radar and tactical grid: a red grid filling the display, the sphere over it, and AUTO-TRACK across the top when it is on.
static func octagon_screen(input: HudInput, size: Vector2) -> HudSurface:
	var surface: HudSurface = _screen(size, HudLayout.OCTAGON_UNITS)
	surface.items = [HudSurface.GRID, HudSurface.RADAR, HudSurface.TRACKING]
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
	surface.wire_caption_size = 14.0  # as the drift sphere's across from it
	surface.drift_radius_px = 38.0 * s
	surface.drift_centre = Vector2(width - 8.0 - 38.0, 22.0 + 38.0) * s
	surface.speed_pos = Vector2(width * 0.5, 164.0) * s
	surface.speed_size = 36.0
	surface.speed_text_width = (width - 16.0) * s
	surface.speed_max_lines = 2  # REF and ALT: a third would run into the hull bar
	surface.running_lights_pos = Vector2(54.0, 18.0) * s  # the top row, beside YOU: the speed block below runs wide
	surface.own_stealth_pos = Vector2(158.0, 18.0) * s  # the same row, after the lights: the altitude runs beside the hull bar's caption
	surface.fuel_rect = Rect2(Vector2(8.0, 122.0) * s, Vector2(60.0, 5.0) * s)  # under the silhouette, left of the speed
	surface.hull_rect = Rect2(Vector2(8.0, 219.0) * s, Vector2(width - 16.0, 26.0) * s)
	surface.bar_caption_size = 20.0
	surface.hull_percent = true
	surface.hull_word_inside = true
	return surface


# The selected target across the full width, a divider, then the small charge bar at the right edge with the wing and the lines to its left.
static func right_screen(input: HudInput, size: Vector2) -> HudSurface:
	var surface: HudSurface = _screen(size, HudLayout.SIDE_SCREEN_UNITS)
	var s: float = surface.scale
	var width: float = size.x / s
	surface.items = [HudSurface.TARGET_PANEL, HudSurface.TARGET_SILHOUETTE, HudSurface.CHARGE_BAR, HudSurface.STATUS, HudSurface.ACK, HudSurface.ROSTER]
	surface.target_panel_pos = Vector2(8.0, 36.0) * s
	surface.target_bar_rect = Rect2(Vector2(8.0, 61.0) * s, Vector2(width * 0.52, 8.0) * s)
	surface.target_silhouette_rect = Rect2(Vector2(width - 8.0 - 108.0, 6.0) * s, Vector2(108.0, 78.0) * s)
	surface.target_text_width = (width - 8.0 - 108.0 - 8.0 - 8.0) * s  # clear of the silhouette
	surface.divider_y = 90.0 * s
	var bar_width: float = width * HudLayout.CHARGE_BAR_WIDTH_SHARE
	surface.charge_vertical = true
	surface.charge_caption_pos = Vector2(width - 6.0, 106.0) * s
	surface.charge_rect = Rect2(Vector2(width - 6.0 - bar_width, 114.0) * s, Vector2(bar_width, 250.0 - 114.0 - 6.0) * s)
	var text_width: float = width - 8.0 - 6.0 - bar_width - 8.0
	surface.roster_caption_pos = Vector2(8.0, 106.0) * s
	surface.roster_text_size = 17.0
	surface.roster_rows = HudStatusLayout.roster_rows(input, Vector2(8.0, 112.0) * s, s, 20.0)
	surface.roster_text_width = (text_width - HudLayout.ROSTER_BAR.x - 10.0) * s  # a long tag stops short of the charge bar
	surface.lines_centred = false
	surface.lines_width = text_width * s
	surface.ack_pos = Vector2(8.0, 206.0) * s
	surface.status_pos = Vector2(8.0, 224.0) * s
	return surface
