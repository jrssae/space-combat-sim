extends GutTest
## Where recalled fighters wait off the bow (`DockingLane.hold_directions`): each at a place of its own with a straight way to the lane past
## nobody else, and none on the line a ship leaves the bay by. And what the sitrep says of a wing.

const FIGHTERS: int = 48

var _tuning := DockingTuning.new()


func before_all() -> void:
	assert_true(_tuning.load_file(DockingDirector.DATA_PATH))


func test_four_wings_have_a_place_each_and_a_free_way_to_the_lane() -> void:
	var places: Array[Vector3] = DockingLane.hold_directions(_tuning.hold_radius_m, _tuning.hold_spacing_m)
	assert_gte(places.size(), FIGHTERS)
	for i: int in places.size():
		var at: Vector3 = places[i] * _tuning.hold_radius_m
		assert_almost_eq(at.length(), _tuning.hold_radius_m, 0.5)
		assert_gt(Vector2(at.y, at.z).length(), 100.0, "place %d is clear of the lane's line" % i)
		for k: int in i:
			var other: Vector3 = places[k] * _tuning.hold_radius_m
			assert_gt(at.distance_to(other), _tuning.hold_spacing_m - 1.0, "places %d and %d" % [i, k])
			assert_gt(other.distance_to(Geometry3D.get_closest_point_to_segment(other, at, Vector3.ZERO)), 100.0,
					"%d flies past %d" % [i, k])


func test_a_fighter_comes_to_its_place_from_outside_past_nobody() -> void:
	var places: Array[Vector3] = DockingLane.hold_directions(_tuning.hold_radius_m, _tuning.hold_spacing_m)
	for i: int in places.size():
		var at: Vector3 = places[i] * _tuning.hold_radius_m
		for turn_deg: int in range(0, 360, 45):
			# It turns in as soon as it is as near as a waypoint asks.
			var aside: Vector3 = places[i].cross(Vector3.FORWARD if absf(places[i].z) < 0.9 else Vector3.UP).normalized().rotated(places[i], deg_to_rad(turn_deg))
			var from: Vector3 = at + places[i] * DockingLane.HOLD_FROM_M + aside * Route.ARRIVAL_M
			for k: int in places.size():
				if k != i:
					var other: Vector3 = places[k] * _tuning.hold_radius_m
					assert_gt(other.distance_to(Geometry3D.get_closest_point_to_segment(other, from, at)), 90.0, "%d flies past %d" % [i, k])


func test_the_sitrep_counts_a_wing_in_few_words() -> void:
	assert_eq(StationCommands.wing_report("alpha", _where(3, 0, 0, 9)), "Alpha: 3 out, 9 ready.")
	assert_eq(StationCommands.wing_report("beta", _where(0, 0, 0, 12)), "Beta: 0 out, 12 ready.")
	assert_eq(StationCommands.wing_report("zeta", _where(1, 4, 2, 5)), "Zeta: 1 out, 4 docking, 2 arming, 5 ready.")


func test_two_wings_fit_the_comms_panel_in_the_smallest_window() -> void:
	var line: String = " ".join([StationCommands.wing_report("alpha", _where(10, 10, 10, 10)), StationCommands.wing_report("delta", _where(10, 10, 10, 10))])
	for cockpit: bool in [false, true]:
		var layout: CommsLayout = CommsLayout.compute(Vector2(960.0, 540.0), cockpit)
		var tall: float = HudPainter.font().get_multiline_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, layout.text_width(), layout.text_px).y
		assert_lte(tall, 3.5 * 1.35 * float(layout.text_px), "three lines at most")


static func _where(out: int, docking: int, arming: int, ready: int) -> Dictionary[String, int]:
	return {"out": out, "docking": docking, "arming": arming, "ready": ready}
