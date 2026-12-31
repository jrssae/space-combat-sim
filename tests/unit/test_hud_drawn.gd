extends GutTest
## What the HUD's painter puts on its canvas, part by part (`HudBrush.shapes`): a hull bar's level through a flash and in the blink, and what
## is drawn over what.

const VIEW := Vector2(1920.0, 1080.0)
const SCREENS: Dictionary = {&"octagon": Vector2(560.0, 430.0), &"left": Vector2(500.0, 360.0), &"right": Vector2(500.0, 360.0)}


class Canvas extends Control:
	var painter: HudPainter = null
	var frame: HudFrame = null
	var surface: HudSurface = null

	func _init() -> void:
		painter = HudPainter.new(self)
		painter.record_text = true

	func _draw() -> void:
		painter.paint(frame, surface)


func _hud_input(cockpit: bool = false, view: Vector2 = VIEW) -> HudInput:
	var input := HudInput.new()
	input.viewport_size = view
	input.projection = Projection.create_perspective(75.0, view.x / view.y, 0.05, 100000.0)
	input.cockpit = cockpit
	input.screen_sizes = SCREENS if cockpit else {}
	input.own_wire = PlaceholderTexture2D.new()
	return input


func _target(at: Vector3, radius: float = 10.0) -> TargetReadout:
	var target := TargetReadout.new()
	target.id = 7
	target.display_name = "Raider 1"
	target.faction = Factions.RAIDERS
	target.position = at
	target.range_m = at.length()
	target.bounding_radius = radius
	target.hull_fraction = 0.8
	return target


# The painter after one real paint of `frame`, or of its screen `id`.
func _painted(frame: HudFrame, id: StringName = &"") -> HudPainter:
	var canvas := Canvas.new()
	canvas.frame = frame
	canvas.surface = frame if id.is_empty() else frame.screens[id]
	canvas.size = canvas.surface.size
	add_child_autofree(canvas)
	canvas.queue_redraw()
	await wait_process_frames(2)
	return canvas.painter


# The hull bar's parts by name, in both views.
func _hull_bar(input: HudInput) -> Dictionary:
	var frame: HudFrame = HudLayout.compute(input)
	var painter: HudPainter = await _painted(frame, &"left" if input.cockpit else &"")
	var rect: Rect2 = (frame.screens[&"left"] as HudSurface).hull_rect if input.cockpit else frame.hull_rect
	var parts: Dictionary = {"whole": rect}
	for shape: Dictionary in painter.shapes:
		if (shape["rect"] as Rect2).position == rect.position and (shape["rect"] as Rect2).size.y == rect.size.y:
			parts[shape["what"]] = shape
	return parts


func test_a_flash_whitens_what_is_left_of_the_hull_and_the_outline_never_the_lost_part() -> void:
	for cockpit: bool in [false, true]:
		var input: HudInput = _hud_input(cockpit)
		input.hull_fraction = 0.6
		input.hit_flash = 0.9
		var parts: Dictionary = await _hull_bar(input)
		var whole: Rect2 = parts["whole"]
		assert_almost_eq((parts[&"flash"]["rect"] as Rect2).size.x, whole.size.x * 0.6, 0.01, "the level reads through steady fire")
		assert_almost_eq((parts[&"flash"]["color"] as Color).a, 0.9, 0.01)
		assert_eq(parts[&"edge"]["color"], HudLayout.hull_color(0.6).lerp(Color.WHITE, 0.9))
		input.hit_flash = 0.0
		parts = await _hull_bar(input)
		assert_false(parts.has(&"flash"))
		assert_eq(parts[&"edge"]["color"], HudLayout.hull_color(0.6))


func test_a_nearly_lost_hulls_bar_blinks_along_its_whole_length() -> void:
	for cockpit: bool in [false, true]:
		var input: HudInput = _hud_input(cockpit)
		input.hull_fraction = 0.2
		input.now_s = 0.1
		var lit: Dictionary = await _hull_bar(input)
		assert_eq(lit[&"track"]["rect"], lit["whole"])
		assert_almost_eq((lit[&"track"]["color"] as Color).a, 0.4, 0.01, "lit from end to end")
		assert_almost_eq((lit[&"fill"]["rect"] as Rect2).size.x, (lit["whole"] as Rect2).size.x * 0.2, 0.01)
		input.now_s = 0.35
		var dark: Dictionary = await _hull_bar(input)
		assert_almost_eq((dark[&"track"]["color"] as Color).a, 0.15, 0.01)
		if cockpit:
			assert_eq((dark[&"fill"]["rect"] as Rect2).size.x, 0.0)
		else:  # what is left can be read all the time
			assert_eq(dark[&"fill"]["rect"], lit[&"fill"]["rect"])
			assert_almost_eq((dark[&"fill"]["color"] as Color).a, 0.35, 0.01)
		input.hull_fraction = 0.6
		assert_almost_eq(((await _hull_bar(input))[&"track"]["color"] as Color).a, 0.15, 0.01, "a sound one's stays faint")


func test_the_chase_views_gauges_are_at_full_strength_while_the_hull_is_nearly_lost() -> void:
	var input: HudInput = _hud_input()
	for share: float in [0.25, 0.1]:
		input.hull_fraction = share
		assert_eq(Hud.gauge_strength(HudLayout.compute(input)), 1.0)
	input.hull_fraction = 0.26
	assert_almost_eq(Hud.gauge_strength(HudLayout.compute(input)), float(Settings.get_value(&"hud_chase_opacity")), 1e-4)
	assert_lt(Hud.gauge_strength(HudLayout.compute(input)), 1.0)


func _luminance(c: Color) -> float:
	var l: Color = c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b


func test_red_text_reads_on_a_labels_plate_over_a_lit_planet() -> void:
	var ground: float = _luminance(Color.WHITE.blend(HudMarksPainter.LABEL_PLATE))
	assert_gt((_luminance(Factions.HOSTILE_COLOR) + 0.05) / (ground + 0.05), 3.0)


func test_no_label_covers_an_arc_toward_who_hit_the_ship() -> void:
	for cockpit: bool in [false, true]:
		var input: HudInput = _hud_input(cockpit)
		input.target = _target(Vector3(0.0, 40.0, -500.0))
		input.selected_id = 7
		input.has_waypoint = true
		input.waypoint_label = "NAV 1"
		input.waypoint_position = Vector3(0.0, -40.0, -900.0)
		input.hit_sides = [Vector4(1.0, 0.0, 0.0, 1.0)]
		var painter: HudPainter = await _painted(HudLayout.compute(input))
		var drawn: Array = painter.shapes.map(func(shape: Dictionary) -> StringName: return shape["what"])
		assert_true(drawn.has(&"plate"))
		assert_gt(drawn.find(&"hit"), drawn.rfind(&"plate"), "over every label, cockpit %s" % cockpit)


func test_the_cockpits_wireframe_is_named_as_large_as_the_drift_sphere_and_clear_of_the_lights() -> void:
	var input: HudInput = _hud_input(true)
	for lights: bool in [true, false]:
		input.running_lights = lights
		var frame: HudFrame = HudLayout.compute(input)
		var boxes: Dictionary = {}
		for box: Dictionary in (await _painted(frame, &"left")).text_boxes:
			boxes[box["text"]] = box["rect"]
		var you: Rect2 = boxes["YOU"]
		assert_almost_eq(you.size.y, (boxes["DRIFT"] as Rect2).size.y, 0.01)
		assert_gt((boxes["LIGHTS ON" if lights else "LIGHTS OFF"] as Rect2).position.x - you.end.x, 12.0 * (frame.screens[&"left"] as HudSurface).scale, "a gap between the two")


func test_no_text_is_smaller_than_eleven_pixels() -> void:
	for view: Vector2 in [Vector2(1280.0, 720.0), Vector2(960.0, 540.0), Vector2(640.0, 360.0)]:
		var input: HudInput = _hud_input(false, view)
		input.target = _target(Vector3(0.0, 0.0, -500.0))
		input.selected_id = 7
		input.roster = [{"callsign": "ALPHA 2", "hull": 1.0, "behaviour": "formation"}]
		input.objectives = [{"id": &"a", "text": "Hold the line", "primary": true}]
		var boxes: Array[Dictionary] = (await _painted(HudLayout.compute(input))).text_boxes
		assert_gt(boxes.size(), 8)
		for box: Dictionary in boxes:
			assert_gte((box["rect"] as Rect2).size.y, 11.0 * HudBrush.CAP_HEIGHT - 0.01, "%s at %s" % [box["text"], view])


func test_the_inner_rings_range_stands_at_its_lower_left() -> void:
	var frame: HudFrame = HudLayout.compute(_hud_input(true))
	var octagon: HudSurface = frame.screens[&"octagon"]
	for box: Dictionary in (await _painted(frame, &"octagon")).text_boxes:
		if box["text"] == "%d km" % int(RadarModel.LINEAR_RANGE_M / 1000.0):
			var rect: Rect2 = box["rect"]
			assert_lt(rect.end.x, octagon.radar_centre.x)
			assert_gt(rect.position.y, octagon.radar_centre.y)
			var ring: Vector2 = RadarModel.to_screen(Vector3(-0.7071, -0.7071, 0.0) * RadarModel.LINEAR_RADIUS, octagon.radar_centre, octagon.radar_radius_px)
			assert_lt(Vector2(rect.end.x, rect.position.y).distance_to(ring), 8.0 * octagon.scale, "beside its own ring")
			return
	fail_test("the ring has no range")


# With the head turned the console's target screen is out of sight: the arrow says itself what it points at.
func test_the_cockpits_arrow_is_named_while_the_target_screen_is_out_of_view() -> void:
	for seen: bool in [true, false]:
		var input: HudInput = _hud_input(true)
		input.target = _target(Vector3(500.0, 0.0, 300.0))
		input.selected_id = 7
		input.target_screen_seen = seen
		var frame: HudFrame = HudLayout.compute(input)
		assert_true(frame.edge_arrow_visible)
		var boxes: Array[Dictionary] = (await _painted(frame)).text_boxes
		assert_eq(boxes.any(func(box: Dictionary) -> bool: return str(box["text"]).begins_with("RAIDER 1  583 m")), not seen)


func test_a_light_line_goes_round_a_hits_arc_in_the_chase_view() -> void:
	for view: Vector2 in [VIEW, Vector2(1280.0, 720.0)]:
		var input: HudInput = _hud_input(false, view)
		input.hit_sides = [Vector4(0.0, 0.0, 1.0, 0.8)]
		var parts: Dictionary = {}
		for shape: Dictionary in (await _painted(HudLayout.compute(input))).shapes:
			parts[shape["what"]] = shape
		assert_true(parts.has(&"hit_line"))
		var line: Color = parts[&"hit_line"]["color"]
		assert_gt(_luminance(line) + 0.05, 2.5 * (_luminance(HudMarksPainter.HIT_COLOR) + 0.05), "it stands apart from a red box")
		assert_almost_eq(line.a, 0.8, 0.01, "and fades with the arc")
