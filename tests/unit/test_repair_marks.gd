extends GutTest
## Where a tender's pilot sees the hull bars of the damaged ships (`RepairMarks`), and that nobody else gets any.

const VIEW := Vector2(1920.0, 1080.0)


func _view(repairs: Array[Dictionary]) -> HudInput:
	var input := HudInput.new()
	input.viewport_size = VIEW
	input.projection = Projection.create_perspective(75.0, VIEW.x / VIEW.y, 0.05, 100000.0)
	input.armed = false  # as a tender is
	input.repairs = repairs
	return input


func _ship(at: Vector3, radius_m: float, share: float, open: bool = true, id: int = 7) -> Dictionary:
	return {"at": Transform3D(Basis.IDENTITY, at), "box": AABB(Vector3.ONE * -radius_m, Vector3.ONE * 2.0 * radius_m), "share": share, "healable": 0.0, "word": "", "open": open, "id": id}


func test_a_bar_stands_just_below_its_ship_near_and_far() -> void:
	for range_m: float in [60.0, 1000.0, 10000.0]:
		var f: HudFrame = HudLayout.compute(_view([_ship(Vector3(0.0, 0.0, -range_m), 8.0, 0.4)]))
		assert_eq(f.repair_marks.size(), 1)
		assert_true(f.items.has(HudSurface.REPAIRS))
		var mark: RepairMarks.Mark = f.repair_marks[0]
		assert_almost_eq(mark.rect.get_center().x, 0.5 * VIEW.x, 0.01)
		assert_between(mark.rect.position.y - 0.5 * VIEW.y, RepairMarks.GAP_PX, VIEW.y * RepairMarks.LOWEST)
		assert_between(mark.rect.size.x, RepairMarks.BAR_PX.x, RepairMarks.WIDEST_PX)
		assert_eq([mark.share, mark.color], [0.4, HudLayout.hull_color(0.4)])


func test_a_long_ship_has_its_bar_under_its_flank_not_far_below() -> void:
	var ship: Dictionary = _ship(Vector3(0.0, 0.0, -2000.0), 0.0, 0.4)
	ship["box"] = AABB(Vector3(-500.0, -40.0, -60.0), Vector3(1000.0, 80.0, 120.0))
	var f: HudFrame = HudLayout.compute(_view([ship]))
	var flank: float = (HudLayout.project(_view([]), Vector3(0.0, -40.0, -1940.0))["pos"] as Vector2).y
	assert_almost_eq(f.repair_marks[0].rect.position.y, flank + RepairMarks.GAP_PX, 0.5)
	assert_eq(f.repair_marks[0].rect.size.x, RepairMarks.WIDEST_PX)


func test_what_cannot_be_welded_is_gray_and_what_is_not_in_view_has_none() -> void:
	var f: HudFrame = HudLayout.compute(_view([_ship(Vector3(0.0, 0.0, -500.0), 8.0, 0.4, false),
			_ship(Vector3(0.0, 0.0, 500.0), 8.0, 0.4), _ship(Vector3(5000.0, 0.0, -500.0), 8.0, 0.4)]))
	assert_eq(f.repair_marks.size(), 1)
	assert_eq(f.repair_marks[0].color, RepairMarks.CLOSED_COLOR)


func test_the_selected_ship_keeps_its_one_bar() -> void:
	var input: HudInput = _view([_ship(Vector3(0.0, 0.0, -500.0), 8.0, 0.4)])
	input.selected_id = 7
	assert_eq(HudLayout.compute(input).repair_marks.size(), 1, "no target box, so the bar stays")
	input.target = TargetReadout.new()
	input.target.position = Vector3(0.0, 0.0, -500.0)
	assert_eq(HudLayout.compute(input).repair_marks.size(), 0)


func test_with_none_the_hud_is_as_it_was() -> void:
	var f: HudFrame = HudLayout.compute(_view([]))
	assert_false(f.items.has(HudSurface.REPAIRS))
	assert_false(f.armed)


func test_the_welder_stands_in_the_guns_place() -> void:
	var input: HudInput = _view([])
	input.tool_text = "WELDING  BOW"
	input.charge_fraction = 0.5
	var f: HudFrame = HudLayout.compute(input)
	assert_eq([f.armed, f.charge_text, f.charge_fraction], [true, "WELDING  BOW", 0.5])
	assert_false(f.lamps[&"guns"], "it is no gun")
