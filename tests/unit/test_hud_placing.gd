extends GutTest
## Where the HUD's marks and labels find room: `HudPlacing`'s rules, and through `HudLayout` a big target's box and the arrows to things off
## screen, inside the view and off the gauges.

const HudTextCase := preload("res://tests/unit/hud_text_case.gd")
const VIEWS: Array[Vector2] = [Vector2(1920.0, 1080.0), Vector2(1280.0, 720.0), Vector2(960.0, 540.0), Vector2(2560.0, 1080.0)]
const AREA := Rect2(0.0, 0.0, 1000.0, 500.0)


func _hud_input(view: Vector2, cockpit: bool, at: Vector3, radius: float = 0.0, role: Targetable.Role = Targetable.Role.SHIP) -> HudInput:
	var input := HudInput.new()
	input.viewport_size = view
	input.projection = Projection.create_perspective(75.0, view.x / view.y, 0.05, 100000.0)
	input.cockpit = cockpit
	input.screen_sizes = {&"left": Vector2(500.0, 360.0)} if cockpit else {}
	input.status_line = "WAVE 12  TARGET PRACTICE"
	input.roster = [{"callsign": "ALPHA 2", "hull": 1.0, "behaviour": "formation"}]
	input.objectives = [{"id": &"a", "text": "Hold the line", "primary": true}]
	input.target = TargetReadout.new()
	input.target.id = 7
	input.selected_id = 7
	input.target.display_name = "Babylon 5"
	input.target.role = role
	input.target.position = at
	input.target.range_m = at.length()
	input.target.bounding_radius = radius
	input.target.hull_fraction = 0.8
	return input


func test_a_way_stops_at_the_border_and_before_what_is_in_it() -> void:
	var middle: Vector2 = AREA.get_center()
	assert_eq(HudPlacing.edge_point(AREA, middle, Vector2.RIGHT, []), Vector2(1000.0, 250.0))
	assert_eq(HudPlacing.edge_point(AREA, middle, Vector2.UP, []), Vector2(500.0, 0.0))
	assert_almost_eq(HudPlacing.edge_point(AREA, middle, Vector2.RIGHT, [Rect2(800.0, 200.0, 200.0, 100.0)]), Vector2(800.0, 250.0), Vector2(0.1, 0.1))
	assert_eq(HudPlacing.edge_point(AREA, middle, Vector2.LEFT, [Rect2(800.0, 200.0, 200.0, 100.0)]), Vector2(0.0, 250.0), "not in this way")


func test_a_rect_moves_inside_and_off_what_is_taken_by_the_shortest_way() -> void:
	assert_eq(HudPlacing.inside(Rect2(-20.0, 480.0, 100.0, 50.0), AREA), Rect2(0.0, 450.0, 100.0, 50.0))
	assert_eq(HudPlacing.inside(Rect2(300.0, 300.0, 100.0, 50.0), AREA), Rect2(300.0, 300.0, 100.0, 50.0), "stays where it fits")
	var taken: Array[Rect2] = [Rect2(700.0, 300.0, 300.0, 200.0)]
	var moved: Rect2 = HudPlacing.clear(Rect2(680.0, 320.0, 100.0, 100.0), AREA, taken)
	assert_eq(moved, Rect2(600.0, 320.0, 100.0, 100.0), "a little to the left, not over it or far up")


func test_a_label_goes_under_its_mark_else_over_it_else_beside_it() -> void:
	var size := Vector2(200.0, 40.0)
	assert_eq(HudPlacing.beside(Rect2(400.0, 200.0, 50.0, 50.0), size, 10.0, AREA, []), Rect2(400.0, 260.0, 200.0, 40.0))
	assert_eq(HudPlacing.beside(Rect2(400.0, 440.0, 50.0, 50.0), size, 10.0, AREA, []), Rect2(400.0, 390.0, 200.0, 40.0), "no room under it")
	assert_eq(HudPlacing.beside(Rect2(400.0, 10.0, 50.0, 480.0), size, 10.0, AREA, []), Rect2(460.0, 230.0, 200.0, 40.0), "beside a tall one")
	assert_eq(HudPlacing.beside(Rect2(10.0, 200.0, 20.0, 20.0), size, 10.0, AREA, [], true).position.x, 0.0, "centered, but inside")


# A box is at most 320 px (at 1080p) and stands on its target, however big and near that is and whatever gauge lies there, in both views.
func test_a_big_targets_box_is_capped_and_stays_on_it() -> void:
	for view: Vector2 in VIEWS:
		var s: float = view.y / 1080.0
		for cockpit: bool in [false, true]:
			for at: Vector3 in [Vector3(0.0, 0.0, -4700.0), Vector3(3500.0, -900.0, -3200.0), Vector3(-3500.0, 1800.0, -3200.0), Vector3(100.0, 50.0, -300.0)]:
				for role: Targetable.Role in [Targetable.Role.SHIP, Targetable.Role.BEACON]:
					var input: HudInput = _hud_input(view, cockpit, at, 4200.0, role)
					var f: HudFrame = HudLayout.compute(input)
					if not f.target_on_screen:
						continue
					var mark: Rect2 = f.target_box
					if role == Targetable.Role.BEACON:
						mark = mark.grow(mark.size.x * 0.5 * (HudLayout.NAV_GROW - 1.0))
					var what: String = "%s at %s, cockpit %s, role %d" % [at, view, cockpit, role]
					assert_almost_eq(mark.size.x, 320.0 * s, 0.5, what)
					assert_almost_eq(mark.get_center(), HudLayout.project(input, at)["pos"] as Vector2, Vector2(0.5, 0.5), what)


# The point 1 km ahead of the camera that is seen at `px`.
func _seen_at(input: HudInput, px: Vector2) -> Vector3:
	var ndc := Vector2(px.x / input.viewport_size.x * 2.0 - 1.0, 1.0 - px.y / input.viewport_size.y * 2.0)
	return Vector3(ndc.x / input.projection.x.x, ndc.y / input.projection.y.y, -1.0) * 1000.0


# Behind each panel in turn the brackets, the lead and the mark on a picked part stay where the target is; only the label goes, and not far.
func test_behind_every_panel_the_marks_stay_on_the_target_and_the_label_finds_room_near_it() -> void:
	for view: Vector2 in VIEWS:
		for radius: float in [12.0, 60.0, 900.0]:
			var panels: Array[Rect2] = HudLayout.compute(_behind(view, Vector2.ZERO, radius)).plates
			assert_gt(panels.size(), 3, "the own ship, the speed, the radar and the target's wireframe")
			for panel: Rect2 in panels:
				var px: Vector2 = panel.get_center()
				var f: HudFrame = HudLayout.compute(_behind(view, px, radius))
				var what: String = "%.0f m wide behind %s in %s" % [radius, panel, view]
				assert_true(f.target_on_screen and not f.edge_arrow_visible, what)
				assert_almost_eq(f.target_box.get_center(), px, Vector2(0.5, 0.5), what)
				assert_true(f.lead_visible and f.subsystem_marker_visible, what)
				assert_almost_eq(f.lead_pos, px, Vector2(0.5, 0.5), what)
				assert_almost_eq(f.subsystem_marker_pos, px, Vector2(0.5, 0.5), what)
				var label: Rect2 = await _label_of(f)
				assert_true(f.view_area.encloses(label), "whole: " + what)
				for other: Rect2 in f.plates:
					assert_false(label.intersects(other.grow(-1.0)), "its label is on no panel: " + what)
				var gap: Vector2 = (label.position - f.target_box.end).max(f.target_box.position - label.end).max(Vector2.ZERO)
				assert_lt(gap.length(), 460.0 * f.scale, "and near: " + what)


func _behind(view: Vector2, px: Vector2, radius: float) -> HudInput:
	var input: HudInput = _hud_input(view, false, Vector3.FORWARD, radius)
	var at: Vector3 = _seen_at(input, px)
	input.target.position = at
	input.target.range_m = at.length()
	input.target.faction = Factions.RAIDERS
	input.target.subsystem = {"key": "turrets", "label": "TURRETS 3/4", "part": "mount:turret_3", "total": 4, "state": "damaged", "fraction": 0.5, "works": true}
	input.target_wire = PlaceholderTexture2D.new()
	input.armed = true
	input.weapon_speed_mps = 3000.0
	input.weapon_lifetime_s = 10.0
	return input


# Where the name's line is drawn.
func _label_of(f: HudFrame) -> Rect2:
	var canvas := HudTextCase.Canvas.new()
	canvas.frame = f
	canvas.surface = f
	canvas.size = f.viewport_size
	add_child_autofree(canvas)
	canvas.queue_redraw()
	await wait_process_frames(2)
	for box: Dictionary in canvas.painter.text_boxes:
		if str(box["text"]).begins_with("BABYLON 5  "):
			return box["rect"]
	return Rect2()


func test_a_small_targets_box_stays_on_it() -> void:
	var f: HudFrame = HudLayout.compute(_hud_input(VIEWS[0], false, Vector3(300.0, -200.0, -500.0), 12.0))
	var at: Vector2 = HudLayout.project(_hud_input(VIEWS[0], false, Vector3.FORWARD), Vector3(300.0, -200.0, -500.0))["pos"]
	assert_almost_eq(f.target_box.get_center(), at, Vector2(0.5, 0.5))


# Under the console's edge a target is as good as off the screen: the arrow points down to it.
func test_a_target_behind_the_console_gets_an_arrow() -> void:
	var low := Vector3(0.0, -330.0, -500.0)
	assert_true(HudLayout.compute(_hud_input(VIEWS[0], false, low)).target_on_screen, "in the chase view it is in sight")
	var f: HudFrame = HudLayout.compute(_hud_input(VIEWS[0], true, low))
	assert_false(f.target_on_screen)
	assert_true(f.edge_arrow_visible)
	assert_almost_eq(f.edge_arrow_angle, PI * 0.5, 0.01)
	assert_lt(f.edge_arrow_pos.y, 700.0)


func test_an_arrow_stays_in_the_view_and_clear_of_the_gauges_all_the_way_round() -> void:
	for view: Vector2 in VIEWS:
		var s: float = view.y / 1080.0
		for cockpit: bool in [false, true]:
			for k: int in 48:
				var a: float = TAU * float(k) / 48.0
				var f: HudFrame = HudLayout.compute(_hud_input(view, cockpit, Vector3(cos(a), sin(a), 0.4) * 5000.0))
				var arrow: Rect2 = Rect2(f.edge_arrow_pos, Vector2.ZERO).grow(24.0 * s)
				assert_true(f.edge_arrow_visible and f.view_area.encloses(arrow), "at %.0f degrees in %s, cockpit %s" % [rad_to_deg(a), view, cockpit])
				for rect: Rect2 in f.keep_clear:
					assert_false(rect.intersects(arrow), "clear of %s at %.0f degrees in %s" % [rect, rad_to_deg(a), view])


# A hull 8 km long and 1 km thick, its bow toward the pilot, as `HudInput.target_hull_near` tells of it.
func _long_hull(at: Vector3) -> Callable:
	return func(from: Vector3) -> Vector3: return from.clamp(at - Vector3(500.0, 500.0, 4000.0), at + Vector3(500.0, 500.0, 4000.0))


# Beside a station whose middle is out of the picture: a box on the hull there is in it and no arrow away from it.
func test_a_hull_in_the_picture_has_its_box_though_its_middle_is_out_of_it() -> void:
	for view: Vector2 in VIEWS:
		for cockpit: bool in [false, true]:
			for at: Vector3 in [Vector3(1500.0, 0.0, -300.0), Vector3(1500.0, 0.0, 300.0), Vector3(-1500.0, 200.0, -300.0)]:
				var input: HudInput = _hud_input(view, cockpit, at, 4100.0)
				input.target_hull_near = _long_hull(at)
				var f: HudFrame = HudLayout.compute(input)
				var what: String = "%s at %s, cockpit %s" % [at, view, cockpit]
				assert_true(f.target_on_screen, what)
				assert_false(f.edge_arrow_visible, what)
				assert_true(f.view_area.has_point(f.target_box.get_center()), "in the picture: " + what)
				assert_eq(signf(f.target_box.get_center().x - view.x * 0.5), signf(at.x), "on its side: " + what)


# Its bounding sphere is far wider than the hull: with none of that in sight the arrow stays.
func test_a_long_hull_out_of_the_picture_keeps_its_arrow() -> void:
	for view: Vector2 in VIEWS:
		var at := Vector3(4600.0, 0.0, -900.0)
		var input: HudInput = _hud_input(view, false, at, 4100.0)
		input.target_hull_near = func(from: Vector3) -> Vector3: return from.clamp(at - Vector3(500.0, 500.0, 500.0), at + Vector3(500.0, 500.0, 4000.0))
		var f: HudFrame = HudLayout.compute(input)
		assert_true(f.edge_arrow_visible and not f.target_on_screen, "at %s" % view)
	var small: HudInput = _hud_input(VIEWS[0], false, Vector3(500.0, 0.0, -100.0), 12.0)
	small.target_hull_near = func(_from: Vector3) -> Vector3:
		fail_test("nothing of a fighter there reaches the picture: not asked")
		return Vector3.ZERO
	assert_true(HudLayout.compute(small).edge_arrow_visible)
