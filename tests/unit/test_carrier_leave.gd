extends GutTest
## The rules of a carrier leaving with its fighters (`CarrierLeave`, `SinkingClock`): when it goes, how long it has to live,
## and the places and lanes that keep its fighters apart.


func test_it_goes_when_all_are_close_or_its_time_runs_out() -> void:
	var judge: Callable = CarrierLeave.judge
	assert_eq(judge.call(0, 0, 0.0, INF, 60.0, false, 0.0, 90.0), CarrierLeave.HOME, "nobody is out")
	assert_eq(judge.call(11, 12, 8.0, INF, 60.0, false, 10.0, 90.0), CarrierLeave.WAITS, "one is still coming")
	assert_eq(judge.call(12, 12, 1.0, INF, 60.0, false, 10.0, 90.0), CarrierLeave.FORMED)
	assert_eq(judge.call(11, 12, 8.0, INF, 60.0, false, 90.0, 90.0), CarrierLeave.LATE, "they had their time")


func test_a_ship_about_to_be_lost_goes_at_once() -> void:
	var needs_s: float = 8.0 + 60.0 + CarrierLeave.SPARE_S
	assert_eq(CarrierLeave.judge(0, 12, 8.0, needs_s + 1.0, 60.0, false, 0.0, 90.0), CarrierLeave.WAITS, "time for the last one")
	assert_eq(CarrierLeave.judge(0, 12, 8.0, needs_s - 1.0, 60.0, false, 0.0, 90.0), CarrierLeave.SINKING)


func test_to_a_far_way_out_they_catch_up_under_way() -> void:
	assert_eq(CarrierLeave.judge(0, 12, 20.0, INF, 90.0, true, 0.0, 90.0), CarrierLeave.FORMED)
	assert_eq(CarrierLeave.judge(0, 12, 20.0, INF, 10.0, true, 0.0, 90.0), CarrierLeave.WAITS, "it is there before them")


func test_the_time_to_live_follows_the_first_thing_to_go() -> void:
	var clock := SinkingClock.new()
	assert_eq(clock.left_s(), INF, "nothing known")
	for k: int in 11:
		clock.sample(float(k) * 0.5, PackedFloat32Array([0.2 - 0.001 * k, 0.5 - 0.02 * k]))
	assert_almost_eq(clock.left_s(), 7.5, 0.1, "the second falls faster: 0.3 left at 0.04 a second")


func test_the_rate_is_the_present_one() -> void:
	var clock := SinkingClock.new()
	var left: float = 0.8
	for k: int in 80:
		left -= 0.01 if k < 20 else 0.0
		clock.sample(float(k) * 0.5, PackedFloat32Array([left]))
	assert_eq(clock.left_s(), INF, "the fire stopped long ago")
	assert_lt(clock._at.size(), 30, "it keeps the last seconds only")


func test_the_trail_keeps_them_apart_and_inside_the_mouth() -> void:
	for n: int in [1, 6, 16, 24]:
		var at: PackedVector2Array = CarrierLeave.spots(n, 400.0)
		assert_eq(at.size(), n)
		for i: int in n:
			assert_lte(at[i].length(), 400.0)
			for j: int in i:
				assert_gt(at[i].distance_to(at[j]), 60.0, "%d of them" % n)


func test_each_keeps_its_own_lane_and_the_rest_get_a_free_one() -> void:
	var at := PackedVector2Array([Vector2(0, 0), Vector2(100, 0), Vector2(5, 5), Vector2(2000, 0), Vector2(2010, 0)])
	var lanes: PackedVector2Array = CarrierLeave.lanes(at, 300.0)
	assert_eq(lanes[0], at[0])
	assert_eq(lanes[1], at[1])
	for i: int in at.size():
		assert_lte(lanes[i].length(), 300.0)
		for j: int in i:
			assert_gt(lanes[i].distance_to(lanes[j]), 30.0, "%d and %d" % [i, j])
