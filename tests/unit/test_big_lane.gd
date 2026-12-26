extends GutTest
## The big ships' lane by a gate: over or under the small ships' lanes, down a shallow slope to the axis, and slow at its end.


func test_it_comes_down_to_the_axis_at_the_join() -> void:
	assert_eq(BigLane.level(-30000.0, BigLane.WARSHIP_M), BigLane.WARSHIP_M)
	assert_eq(BigLane.level(-30000.0, BigLane.LINER_M), BigLane.LINER_M)
	assert_eq(BigLane.level(BigLane.JOIN_Z, BigLane.WARSHIP_M), 0.0)
	var was: float = BigLane.WARSHIP_M
	for k: int in 40:
		var height: float = BigLane.level(-15000.0 + 300.0 * float(k), BigLane.WARSHIP_M)
		assert_lte(height, was)
		assert_lte(was - height, 300.0 * BigLane.SLOPE + 0.01, "a shallow slope")
		was = height


func test_a_ship_steers_ahead_along_it_and_stays_on_its_side() -> void:
	var far: Vector3 = BigLane.way_in(Vector3(0.0, 2400.0, -20000.0), BigLane.WARSHIP_M)
	assert_eq(far, Vector3(0.0, 2400.0, -20000.0 + BigLane.LOOK_AHEAD_M))
	var under: Vector3 = BigLane.way_in(Vector3(0.0, -2000.0, -20000.0), BigLane.WARSHIP_M)
	assert_lt(under.y, 0.0, "one under the small ships' lanes does not climb through them")
	assert_eq(BigLane.way_in(Vector3(0.0, 300.0, -4000.0), BigLane.WARSHIP_M), Vector3(0.0, 0.0, BigLane.JOIN_Z))


func test_it_is_at_the_run_ins_speed_at_the_join() -> void:
	var able := ShipCapability.new()
	able.a_retro = 2.0
	assert_almost_eq(BigLane.speed(60.0, 0.0, able), 60.0, 0.01)
	assert_almost_eq(BigLane.speed(60.0, 30000.0, able), BigLane.FAR_MPS, 0.01)
	assert_almost_eq(BigLane.speed(120.0, 30000.0, able), 120.0, 0.01, "one that cruises faster goes on so")


func test_only_the_first_leg_is_asked_to_be_clear() -> void:
	assert_eq(BigLane.first_leg(Vector3(0.0, 0.0, -40000.0))[1], Vector3(0.0, 0.0, -BigLane.LAST_M))
	assert_eq(BigLane.first_leg(Vector3(0.0, 500.0, -4000.0))[1], Vector3(0.0, 500.0, -4000.0))


func test_a_civilian_stands_aside_beside_the_way_never_behind_or_ahead() -> void:
	var way := Vector3.FORWARD
	for at: Vector3 in [Vector3(100, 0, -3000), Vector3(-50, 20, -1000), Vector3(0, 0, -2000), Vector3(0, 900, -500)]:
		var place: Vector3 = StandAside.place(at, Vector3(0, 0, 40), Vector3.ZERO, way, 1200.0)
		assert_gte(place.slide(way).length(), 1199.0, "clear of the way from %s" % at)
		assert_almost_eq(place.z, at.z, 0.1, "straight out of it")
		if at.slide(way).length() > 60.0:
			assert_gt(place.slide(way).dot(at.slide(way)), 0.0, "on the side it was on")
	var drifts: Vector3 = StandAside.place(Vector3(100, 0, -3000), Vector3(-200, 0, 0), Vector3.ZERO, way, 1200.0)
	assert_lt(drifts.x, 0.0, "one that is crossing goes on across")
