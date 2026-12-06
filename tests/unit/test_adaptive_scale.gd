extends GutTest
## M9-T23: the adaptive render scale. Sustained misses drop it, headroom or a quiet spell raises it, one spike or a load does
## nothing, a scene at the edge does not pump, and it stays between the floor and the player's ceiling. Pure: the frame times
## are made up, and `_scene` stands for a GPU whose frame cost goes with the pixels (the square of the scale).

const TARGET_MS: float = 1000.0 / 60.0


func _controller(ceiling: float = 1.0) -> AdaptiveScale:
	var adaptive := AdaptiveScale.new()
	adaptive.configure(TARGET_MS, ceiling)
	_feed(adaptive, 10.0, AdaptiveScale.SETTLE_FRAMES)
	return adaptive


func _feed(adaptive: AdaptiveScale, ms: float, count: int) -> void:
	for i: int in count:
		adaptive.sample(ms)


# Frames of a scene that costs `native_ms` at scale 1; with vsync, a frame never shows faster than the display's interval.
func _scene(adaptive: AdaptiveScale, native_ms: float, count: int, vsync: bool = false) -> void:
	for i: int in count:
		var ms: float = native_ms * adaptive.scale * adaptive.scale
		adaptive.sample(maxf(ms, TARGET_MS) if vsync else ms)


func test_the_target_is_the_display_at_most_60_hz() -> void:
	assert_almost_eq(AdaptiveScale.target_ms_for(60.0), 16.667, 0.001)
	assert_almost_eq(AdaptiveScale.target_ms_for(144.0), 16.667, 0.001, "sharpness wins above 60 Hz")
	assert_almost_eq(AdaptiveScale.target_ms_for(50.0), 20.0, 0.001)
	assert_almost_eq(AdaptiveScale.target_ms_for(-1.0), 16.667, 0.001, "unknown: 60 Hz")
	assert_almost_eq(AdaptiveScale.target_ms_for(60.0, 30), 33.333, 0.001, "an fps cap")


func test_sustained_misses_drop_it_to_what_fits() -> void:
	var adaptive: AdaptiveScale = _controller()
	_scene(adaptive, 23.0, 120)
	assert_lt(adaptive.scale, 1.0)
	assert_gte(adaptive.scale, AdaptiveScale.MIN_SCALE)
	assert_lte(23.0 * adaptive.scale * adaptive.scale, TARGET_MS * AdaptiveScale.MISS_FACTOR, "the frames fit again")
	assert_lte(adaptive.changes, 2, "in one or two steps, not one at a time")


func test_it_never_goes_below_the_floor() -> void:
	var adaptive: AdaptiveScale = _controller()
	_feed(adaptive, 80.0, 2000)
	assert_eq(adaptive.scale, AdaptiveScale.MIN_SCALE)


func test_single_spikes_and_stalls_do_nothing() -> void:
	var adaptive: AdaptiveScale = _controller()
	for i: int in 50:
		_feed(adaptive, 12.0, 9)
		adaptive.sample(40.0)  # one spike in ten frames
	assert_eq(adaptive.scale, 1.0)
	adaptive.sample(900.0)  # a stall: a load, a window drag
	_feed(adaptive, 60.0, AdaptiveScale.SETTLE_FRAMES)  # the frames after it settle
	assert_eq(adaptive.scale, 1.0)
	assert_eq(adaptive.changes, 0)


func test_the_first_frames_are_not_judged() -> void:
	var adaptive := AdaptiveScale.new()
	adaptive.configure(TARGET_MS, 1.0)
	_feed(adaptive, 120.0, AdaptiveScale.SETTLE_FRAMES)  # the loading screen's hand-off, the warm-up's first frames
	assert_eq(adaptive.scale, 1.0)
	assert_eq(adaptive.frames, 0)


func test_headroom_raises_it_back_to_native_without_vsync() -> void:
	var adaptive: AdaptiveScale = _controller()
	_scene(adaptive, 30.0, 200)
	assert_lt(adaptive.scale, 0.8)
	_scene(adaptive, 8.0, 600)  # the heavy shot is over
	assert_eq(adaptive.scale, 1.0)


func test_with_vsync_a_quiet_spell_probes_back_to_native() -> void:
	var adaptive: AdaptiveScale = _controller()
	_scene(adaptive, 30.0, 200, true)
	assert_lt(adaptive.scale, 1.0)
	_scene(adaptive, 12.0, 2000, true)  # held at the display's interval: no headroom to see, only probes
	assert_eq(adaptive.scale, 1.0)


func test_a_scene_at_the_edge_does_not_pump() -> void:
	# 20 ms at native, 16.2 ms at 0.9: every probe up misses.
	for vsync: bool in [false, true]:
		var adaptive: AdaptiveScale = _controller()
		_scene(adaptive, 20.0, 7200, vsync)  # two minutes at 60 Hz
		assert_lte(adaptive.changes, 14, "a few probes, each wait twice the last")
		assert_gte(adaptive.inside_pct(), 95.0)
		assert_almost_eq(adaptive.scale, 0.9, 0.001)


func test_it_stays_under_the_players_preset() -> void:
	var adaptive: AdaptiveScale = _controller(1.0 / 1.5)
	assert_almost_eq(adaptive.scale, 1.0 / 1.5, 0.0001)
	_scene(adaptive, 8.0, 600)
	assert_almost_eq(adaptive.scale, 1.0 / 1.5, 0.0001, "never above the ceiling")
	_feed(adaptive, 80.0, 600)
	assert_eq(adaptive.scale, AdaptiveScale.MIN_SCALE)


func test_off_it_holds_the_ceiling_and_still_counts() -> void:
	var adaptive: AdaptiveScale = _controller()
	adaptive.enabled = false
	_feed(adaptive, 30.0, 10)
	_feed(adaptive, 10.0, 30)
	assert_eq(adaptive.scale, 1.0)
	assert_eq(adaptive.frames, 40, "the settling frames left out")
	assert_almost_eq(adaptive.inside_pct(), 75.0, 0.01)
