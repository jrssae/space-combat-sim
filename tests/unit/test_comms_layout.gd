extends GutTest
## CommsLayout (architecture §18 D53, M5-T06): where the subtitle plate goes and how big its text is. It stays legible at 960x540
## and 1920x1080, inside the window, centred at the bottom, and clear of the chase view's bottom-corner gauges and radar.

const SIZES: Array[Vector2] = [Vector2(960.0, 540.0), Vector2(1280.0, 720.0), Vector2(1920.0, 1080.0), Vector2(3840.0, 2160.0)]


# About what the HUD font makes of three wrapped lines.
func _lines(layout: CommsLayout, count: int) -> float:
	return float(count) * float(layout.text_px) * 1.2


# --- the cockpit view ---


func test_in_the_cockpit_view_the_plate_hangs_at_the_top_and_grows_down() -> void:
	for size: Vector2 in SIZES:
		var layout: CommsLayout = CommsLayout.compute(size, true)
		var one: Rect2 = layout.plate(_lines(layout, 1))
		var three: Rect2 = layout.plate(_lines(layout, 3))
		assert_almost_eq(one.position.y, 216.0 * size.y / 1080.0, 0.5, "%s: its top edge" % size)
		assert_eq(three.position, one.position, "%s: a longer line grows it down" % size)
		assert_gt(three.end.y, one.end.y)
		assert_lt(three.end.y, size.y * 0.5, "%s: and it stays off the crosshair" % size)


func test_no_cabins_screen_is_under_the_plate() -> void:
	var seen: int = 0
	for folder: String in DirAccess.get_directories_at("res://assets/generated"):
		var path: String = "res://assets/generated/%s/hardpoints.json" % folder
		if not FileAccess.file_exists(path):
			continue
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		if not data.has("screens") or not data.has("cockpit_camera"):
			continue
		seen += 1
		var eye: Vector3 = JsonFile.vec3(data["cockpit_camera"]["position"])
		for size: Vector2 in SIZES:
			var layout: CommsLayout = CommsLayout.compute(size, true)
			var lowest: float = maxf(layout.plate(_lines(layout, 3)).end.y, HudLayout.COCKPIT_VIEW_BOTTOM_PX * size.y / 1080.0)
			for id: String in data["screens"]:
				assert_gt(_top_of(data["screens"][id], eye, size), lowest, "%s's %s screen at %s" % [folder, id, size])
	if seen == 0:
		pending("no ship with console screens is generated")


# The highest pixel of a console screen, seen from `eye` straight ahead.
func _top_of(screen: Dictionary, eye: Vector3, window: Vector2) -> float:
	var up: Vector3 = JsonFile.vec3(screen["up"])
	var side: Vector3 = up.cross(JsonFile.vec3(screen["normal"]))
	var top: float = INF
	for x: float in [-0.5, 0.5]:
		for y: float in [-0.5, 0.5]:
			var at: Vector3 = JsonFile.vec3(screen["center"]) + side * x * float(screen["size"][0]) + up * y * float(screen["size"][1]) - eye
			if at.z < -0.001:
				top = minf(top, window.y * 0.5 * (1.0 + at.y / at.z / tan(deg_to_rad(75.0 * 0.5))))
	return top


# --- legibility ------------------------------------------------------------------------------------------------------------


func test_text_never_falls_under_the_legible_floor_and_scales_up_with_the_window() -> void:
	var small: CommsLayout = CommsLayout.compute(Vector2(960.0, 540.0))
	var full: CommsLayout = CommsLayout.compute(Vector2(1920.0, 1080.0))
	assert_gte(small.text_px, 16, "960x540: still readable")
	assert_gte(small.callsign_px, 14)
	assert_gte(full.text_px, 24, "1080p: a TV-distance subtitle")
	assert_gt(full.text_px, small.text_px)
	assert_gte(CommsLayout.compute(Vector2(3840.0, 2160.0)).text_px, 2 * full.text_px - 2, "and it grows with the window")


func test_a_line_wraps_to_a_comfortable_width_at_every_size() -> void:
	var chars_per_line: Array[float] = []
	for size: Vector2 in SIZES:
		var layout: CommsLayout = CommsLayout.compute(size)
		chars_per_line.append(layout.text_width() / (float(layout.text_px) * CommsLayout.MONO_ADVANCE))
	for n: float in chars_per_line:
		assert_between(n, 40.0, 80.0, "a monospace HUD font fits 40 to 80 characters on a line")


# --- placement -------------------------------------------------------------------------------------------------------------


func test_the_plate_sits_inside_the_window_centered_at_the_bottom_or_in_the_cockpit_over_the_crosshair() -> void:
	for size: Vector2 in SIZES:
		for cockpit: bool in [false, true]:
			var layout: CommsLayout = CommsLayout.compute(size, cockpit)
			var plate: Rect2 = layout.plate(_lines(layout, 3))
			var label: String = "%s cockpit %s" % [size, cockpit]
			assert_true(Rect2(Vector2.ZERO, size).encloses(plate), "%s: inside the window" % label)
			assert_almost_eq(plate.get_center().x, size.x * 0.5, 0.5, "%s: centred" % label)
			if cockpit:
				assert_lt(plate.end.y, size.y * 0.5, "%s: over the crosshair, off the console's screens" % label)
			else:
				assert_gt(plate.position.y, size.y * 0.55, "%s: in the lower part of the picture" % label)
			assert_gt(size.y - plate.end.y, 0.0, "%s: clear of the very edge" % label)


func test_a_degenerate_window_keeps_the_plate_off_the_top_edge() -> void:
	var layout: CommsLayout = CommsLayout.compute(Vector2(64.0, 64.0))
	assert_gte(layout.plate(_lines(layout, 12)).position.y, 0.0)
	assert_gt(layout.text_width(), 0.0)


func test_a_taller_text_grows_the_plate_upwards_from_a_fixed_bottom() -> void:
	var layout: CommsLayout = CommsLayout.compute(Vector2(1920.0, 1080.0))
	var one: Rect2 = layout.plate(_lines(layout, 1))
	var three: Rect2 = layout.plate(_lines(layout, 3))
	assert_eq(one.end.y, three.end.y)
	assert_gt(three.size.y, one.size.y)
	assert_eq(one.size.x, three.size.x)


func test_the_plate_is_clear_of_the_chase_views_corner_gauges_and_radar() -> void:
	for size: Vector2 in SIZES:
		var input := HudInput.new()
		input.own_wire = PlaceholderTexture2D.new()
		input.target_wire = PlaceholderTexture2D.new()
		input.target = TargetReadout.new()
		input.viewport_size = size
		input.cockpit = false
		var frame: HudFrame = HudLayout.compute(input)
		var layout: CommsLayout = CommsLayout.compute(size, false)
		var plate: Rect2 = layout.plate(_lines(layout, 3))
		var radar := Rect2(frame.radar_centre - Vector2.ONE * frame.radar_radius_px, Vector2.ONE * frame.radar_radius_px * 2.0)
		assert_eq(frame.plates.size(), 5 if frame.scale < HudGaugesLayout.LEAST_WIDE else 4, "%s: a small window's wider charge bar has its own" % size)
		for rect: Rect2 in ([frame.hull_rect, frame.fuel_rect, frame.charge_rect, radar] as Array[Rect2]) + frame.plates:
			assert_false(plate.intersects(rect), "%s: the plate %s keeps off %s" % [size, plate, rect])


func test_the_plate_goes_above_text_it_would_cover_and_stays_where_it_is_otherwise() -> void:
	for size: Vector2 in SIZES:
		var layout: CommsLayout = CommsLayout.compute(size)
		var free: Rect2 = layout.plate(_lines(layout, 4))
		var caption := Rect2(0.0, size.y * 0.88, size.x, size.y * 0.12)
		assert_true(free.intersects(caption), "%s: the bar's caption is in the way" % size)
		var moved: Rect2 = layout.plate(_lines(layout, 4), [caption] as Array[Rect2])
		assert_lt(moved.end.y, caption.position.y, "%s: above it" % size)
		assert_eq(moved.size, free.size)
		var hint: float = (ControlHint.place(size)["bar"] as Rect2).end.y
		assert_gt(moved.position.y, hint, "%s: and still below the control hint" % size)
		assert_eq(layout.plate(_lines(layout, 4), [Rect2(0.0, 0.0, size.x, 20.0)] as Array[Rect2]), free, "%s: nothing in the way" % size)


# --- colour ----------------------------------------------------------------------------------------------------------------


func test_a_speaker_is_coloured_by_how_the_player_regards_their_faction() -> void:
	assert_eq(CommsLayout.faction_color(Factions.EARTH_ALLIANCE), Factions.FRIENDLY_COLOR)
	assert_eq(CommsLayout.faction_color(Factions.RAIDERS), Factions.HOSTILE_COLOR)
	assert_eq(CommsLayout.faction_color(Factions.NEUTRAL), Factions.CIVILIAN_COLOR, "another people's: the civilian colour")
	assert_eq(CommsLayout.faction_color(&"somebody_new"), Factions.CIVILIAN_COLOR, "an unknown faction reads as neutral")
	assert_eq(CommsLayout.faction_color(Factions.RAIDERS, Factions.RAIDERS), Factions.FRIENDLY_COLOR, "from the other side")
