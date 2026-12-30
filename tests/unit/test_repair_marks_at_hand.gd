extends GutTest
## The name and hull bar of the ship a tender works at, right below the crosshair, only while the usual ones are out of sight.

const VIEW := Vector2(1920.0, 1080.0)
const ID: int = 7


func _view(at: Vector3, radius_m: float, cockpit: bool, selected: bool) -> HudInput:
	var input := HudInput.new()
	input.viewport_size = VIEW
	input.projection = Projection.create_perspective(75.0, VIEW.x / VIEW.y, 0.05, 100000.0)
	input.armed = false
	input.cockpit = cockpit
	if cockpit:
		input.screen_sizes = {&"octagon": Vector2(512.0, 512.0)}
	input.repairs = [{"at": Transform3D(Basis.IDENTITY, at), "box": AABB(Vector3.ONE * -radius_m, Vector3.ONE * 2.0 * radius_m),
			"share": 0.4, "healable": 0.0, "word": "", "open": true, "id": ID}]
	input.at_hand = {"id": ID, "name": "HYPERION", "share": 0.4, "healable": 0.0, "word": "", "open": true}
	if selected:
		input.selected_id = ID
		input.target = TargetReadout.new()
		input.target.position = at
		input.target.bounding_radius = radius_m
	return input


func test_too_near_it_stands_below_the_crosshair_in_both_views() -> void:
	for cockpit: bool in [false, true]:
		for selected: bool in [false, true]:
			for at: Vector3 in [Vector3(0.0, 0.0, -60.0), Vector3(0.0, 0.0, 60.0), Vector3(900.0, 0.0, -20.0)]:
				var f: HudFrame = HudLayout.compute(_view(at, 50.0, cockpit, selected))
				var where: String = "cockpit %s, selected %s, at %s" % [cockpit, selected, at]
				if selected and f.target_on_screen:  # a box never outgrows the view: the target's own name and bar are in sight
					assert_null(f.at_hand, where)
					assert_true(f.view_area.encloses(f.target_box), where)
					continue
				assert_not_null(f.at_hand, where)
				if f.at_hand == null:
					continue
				assert_eq([f.at_hand.name, f.at_hand.share], ["HYPERION", 0.4], where)
				assert_almost_eq(f.at_hand.rect.get_center().x, f.boresight_pos.x, 0.01, where)
				assert_between(f.at_hand.rect.position.y - f.boresight_pos.y, 30.0, 80.0, where)
				assert_eq(f.repair_marks.size(), 0, "one bar: " + where)
				assert_true(f.items.has(HudSurface.REPAIRS), where)


func test_far_enough_the_usual_one_is_the_only_one() -> void:
	for cockpit: bool in [false, true]:
		var f: HudFrame = HudLayout.compute(_view(Vector3(0.0, 0.0, -400.0), 20.0, cockpit, false))
		assert_null(f.at_hand)
		assert_eq(f.repair_marks.size(), 1)
		f = HudLayout.compute(_view(Vector3(0.0, 0.0, -400.0), 20.0, cockpit, true))
		assert_null(f.at_hand)
		assert_true(f.target_on_screen)
		assert_eq(f.repair_marks.size(), 0)


func test_no_ship_at_hand_no_bar() -> void:
	var input: HudInput = _view(Vector3(0.0, 0.0, -60.0), 50.0, false, false)
	input.at_hand = {}
	var f: HudFrame = HudLayout.compute(input)
	assert_null(f.at_hand)
	assert_eq(f.repair_marks.size(), 1, "the bar stays as it was")
