extends GutTest
## M9-T31 (AC24): the load timer behind the `load` provider: how long a load took and the longest gap between frames in it.

var timeline: LoadTimeline


func before_each() -> void:
	timeline = LoadTimeline.new()


func test_a_wait_keeps_its_time_and_its_longest_gap() -> void:
	timeline.frame(100.0)
	timeline.begin(&"play", 100.0)
	timeline.frame(116.0)
	timeline.frame(900.0)
	timeline.frame(916.0)
	var result: Dictionary = timeline.finish(&"play", 916.0)
	assert_almost_eq(float(result["ms"]), 816.0, 0.001)
	assert_almost_eq(float(result["stall_ms"]), 784.0, 0.001)
	assert_almost_eq(timeline.ms(&"play"), 816.0, 0.001)
	assert_false(timeline.is_open(&"play"))


func test_the_start_counts_from_zero_and_only_a_wait_s_own_part_of_a_gap() -> void:
	timeline.begin(&"start", 0.0)
	timeline.frame(1800.0)
	timeline.begin(&"play", 1790.0)
	timeline.frame(1816.0)
	assert_almost_eq(float(timeline.finish(&"start", 1816.0)["stall_ms"]), 1800.0, 0.001, "the gap before the first frame")
	assert_almost_eq(float(timeline.finish(&"play", 1816.0)["stall_ms"]), 16.0, 0.001, "only what came after it began")


func test_gaps_of_two_seconds_are_beach_balls() -> void:
	timeline.frame(1999.0)
	timeline.frame(4000.0)
	timeline.frame(4016.0)
	assert_eq(timeline.beach_balls, 1)
	timeline.begin(&"play", 4016.0)
	timeline.frame(9000.0)
	assert_string_contains(LoadTimeline.describe(&"play", timeline.finish(&"play", 9000.0)), "beach ball")


func test_unknown_waits_read_minus_one_and_finish_empty() -> void:
	assert_eq(timeline.finish(&"nothing", 5.0), {})
	assert_eq(timeline.ms(&"nothing"), -1.0)
	assert_eq(timeline.stall_ms(&"nothing"), -1.0)
	assert_eq(LoadTimeline.describe(&"start", {"ms": 1850.0, "stall_ms": 1780.0}), "start 1.85 s, longest stall 1.78 s")
