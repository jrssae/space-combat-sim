extends GutTest
## The HUD reads over anything: the chase view's gauges on dark plates, a nearly lost hull's blinking, one closing speed without a "-0", names in
## capitals, and a lead mark for enemies alone.

const VIEWS: Array[Vector2] = [Vector2(1920.0, 1080.0), Vector2(1280.0, 720.0), Vector2(960.0, 540.0)]
const READS: float = 4.5


func _hud_input(cockpit: bool = false, view: Vector2 = VIEWS[0]) -> HudInput:
	var input := HudInput.new()
	input.viewport_size = view
	input.projection = Projection.create_perspective(75.0, view.x / view.y, 0.05, 100000.0)
	input.cockpit = cockpit
	input.screen_sizes = {&"left": Vector2(500.0, 360.0), &"right": Vector2(500.0, 360.0), &"octagon": Vector2(560.0, 430.0)} if cockpit else {}
	input.own_wire = PlaceholderTexture2D.new()
	input.target_wire = PlaceholderTexture2D.new()
	input.target = TargetReadout.new()
	input.target.id = 7
	input.selected_id = 7
	input.target.display_name = "Mercy of Ceres"
	input.target.faction = Factions.RAIDERS
	input.target.position = Vector3(0.0, 0.0, -500.0)
	input.target.range_m = 500.0
	input.target.hull_fraction = 0.8
	return input


func _luminance(c: Color) -> float:
	var l: Color = c.srgb_to_linear()
	return 0.2126 * l.r + 0.7152 * l.g + 0.0722 * l.b


# How text of `color` on a plate reads with the brightest thing there is behind it, the gauges as faint as they are by default.
func _contrast(color: Color) -> float:
	var ground: Color = Color.WHITE.blend(HudPainter.PLATE_COLOR)
	var faint: float = float(SettingsSchema.ENTRIES[&"hud_chase_opacity"]["default"])
	var a: float = _luminance(ground.blend(Color(color, faint)))
	var b: float = _luminance(ground)
	return (maxf(a, b) + 0.05) / (minf(a, b) + 0.05)


func test_the_chase_views_gauges_read_over_a_white_hull() -> void:
	for color: Color in [HudLayout.LINE_COLOR, HudLayout.AMBER, Color.WHITE]:
		assert_gt(_contrast(color), READS, "%s on a plate" % color)


func test_every_gauge_of_the_chase_view_stands_on_a_plate_inside_the_window() -> void:
	for view: Vector2 in VIEWS:
		var input: HudInput = _hud_input(false, view)
		input.fuel_unlimited = false
		var f: HudFrame = HudLayout.compute(input)
		assert_has(f.items, HudSurface.PLATES)
		var radar := Rect2(f.radar_centre, Vector2.ZERO).grow(f.radar_radius_px)
		var drift := Rect2(f.drift_centre, Vector2.ZERO).grow(f.drift_radius_px)
		for gauge: Rect2 in [f.hull_rect, f.fuel_rect, f.charge_rect, f.own_silhouette_rect, f.target_silhouette_rect, radar, drift,
				Rect2(f.speed_pos - Vector2(f.speed_text_width, 0.0), Vector2(f.speed_text_width, 0.0))]:
			var covered: float = 0.0  # plates never overlap, and may meet under a gauge
			for plate: Rect2 in f.plates:
				covered += plate.intersection(gauge).get_area()
			assert_almost_eq(covered, gauge.get_area(), 0.1, "%s on plates at %s" % [gauge, view])
		for i: int in f.plates.size():
			assert_true(Rect2(Vector2.ZERO, view).encloses(f.plates[i]))
			for j: int in i:
				assert_false(f.plates[i].grow(-0.01).intersects(f.plates[j]), "two plates over each other would be darker there")
	var plain: HudInput = _hud_input()
	plain.target_wire = null
	assert_eq(HudLayout.compute(plain).plates.size(), 3, "no plate for a target without a wireframe")
	assert_false(HudLayout.compute(_hud_input(true)).items.has(HudSurface.PLATES), "the cockpit has its screens")


func test_only_the_corner_gauges_are_drawn_fainter() -> void:
	for item: StringName in [HudSurface.BORESIGHT, HudSurface.TARGET_MARKS, HudSurface.TARGET_LABEL, HudSurface.WAYPOINT, HudSurface.STATUS, HudSurface.ACK, HudSurface.HIT,
			HudSurface.PLATES, HudSurface.ROSTER, HudSurface.OBJECTIVES]:
		assert_false(HudSurface.GAUGES.has(item), "%s at full strength" % item)
	assert_eq(HudGaugesLayout.CHASE_RADAR_RADIUS_PX, 100.0)
	assert_eq(HudLayout.compute(_hud_input()).radar_radius_px, 100.0)
	assert_eq(HudLayout.compute(_hud_input()).drift_radius_px, 44.0)


func test_a_nearly_lost_hull_blinks_twice_a_second_and_a_sound_one_does_not() -> void:
	for cockpit: bool in [false, true]:
		var input: HudInput = _hud_input(cockpit)
		for share: float in [0.25, 0.2]:
			input.hull_fraction = share
			var changes: int = 0
			var was: bool = true
			for k: int in 100:
				input.now_s = 7.0 + float(k) * 0.01
				var lit: bool = HudLayout.compute(input).hull_lit
				changes += 1 if lit != was else 0
				was = lit
			assert_eq(changes, 3, "on, off, on, off in one second")
		input.hull_fraction = 0.26
		for k: int in 10:
			input.now_s = float(k) * 0.07
			assert_true(HudLayout.compute(input).hull_lit)


func test_a_closing_speed_that_rounds_to_zero_has_no_sign() -> void:
	assert_eq(HudReadouts.closing_text(-0.3), "0 m/s")
	assert_eq(HudReadouts.closing_text(0.2), "0 m/s")
	assert_eq(HudReadouts.closing_text(-0.6), "-1 m/s")
	assert_eq(HudReadouts.closing_text(450.2), "+450 m/s")
	var input: HudInput = _hud_input()
	input.target.closing_mps = -0.2
	input.has_reference = true
	input.reference_position = Vector3(0.0, 0.0, 1000.0)
	input.own_velocity = Vector3(0.0, 0.0, -0.1)
	var f: HudFrame = HudLayout.compute(input)
	assert_eq(HudReadouts.target_range_line(f), "500 m  0 m/s")
	assert_eq(HudReadouts.reference_text(f), "REF 1.00 km  0 m/s")


func test_the_closing_speed_stands_once_with_an_approach_cue() -> void:
	var input: HudInput = _hud_input()
	input.target.role = Targetable.Role.BEACON
	input.target.closing_mps = 100.0
	input.approach_cue = ApproachCue.read(Vector3(0.0, 0.0, -5000.0), Vector3(0.0, 0.0, -100.0), 1000.0, 30.0)
	var f: HudFrame = HudLayout.compute(input)
	assert_eq(HudReadouts.target_range_line(f), "500 m", "the cue under it says how fast")
	assert_string_contains(f.cue_text, "+100 m/s")
	input.approach_cue = ApproachCue.read(Vector3(0.0, 0.0, -5000.0), Vector3.ZERO, 1000.0, 30.0)
	f = HudLayout.compute(input)
	assert_eq(f.cue_text, "0 m/s  STOPPED")
	assert_ne(f.cue_color, HudLayout.AMBER, "nothing to correct")


func test_a_targets_name_is_in_capitals() -> void:
	assert_eq(HudLayout.compute(_hud_input()).target_name, "MERCY OF CERES")


func test_only_a_ship_one_may_shoot_at_has_a_lead_mark() -> void:
	var input: HudInput = _hud_input()
	assert_true(HudLayout.compute(input).lead_visible)
	input.target.faction = Factions.EARTH_ALLIANCE
	assert_false(HudLayout.compute(input).lead_visible, "a friend")
	input.marks_target = true
	input.target_in_reach = true
	assert_false(HudLayout.compute(input).lead_visible, "nor the beam's mark")
	input.target.faction = Factions.RAIDERS
	assert_true(HudLayout.compute(input).lead_visible)


func test_the_loudest_line_wins() -> void:
	assert_eq(HudFeed.first_said(["", "MINEFIELD 900 m", "WILCO"]), "MINEFIELD 900 m")
	assert_eq(HudFeed.first_said(["", ""]), "")


func test_the_cockpits_divider_is_clear_of_the_picked_part() -> void:
	var right: HudSurface = HudLayout.compute(_hud_input(true)).screens[&"right"]
	var baseline: float = right.target_bar_rect.end.y + HudPainter.PANEL_PART_PX * right.scale
	assert_lt(baseline + 4.0 * right.scale, right.divider_y)


func test_an_edge_arrow_points_one_way_only() -> void:
	var points: PackedVector2Array = HudMarksPainter.arrow_points(Vector2.ZERO, 0.0, 24.0)
	var back: float = points[0].distance_to(points[2])
	assert_gt(points[0].distance_to(points[1]), back * 1.2, "its back is the short side")
	assert_gt(points[1].x, points[3].x)
	assert_gt(points[3].x, points[0].x + 2.0, "and notched")
