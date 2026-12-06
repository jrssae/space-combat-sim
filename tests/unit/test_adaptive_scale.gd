extends GutTest
## M9-T23: the adaptive render scale. Sustained misses drop it, headroom or a quiet spell raises it, one spike or a load does
## nothing, a scene at the edge does not pump, and it stays between the floor and the player's ceiling. Where the driver reports
## the GPU's time (Vulkan, D3D12) that time judges, so a vsync-held wall clock's jitter or a CPU-bound frame never drops it
## (Linux/Wayland). Pure: the frame times are made up, and `_scene` stands for a GPU whose frame cost goes with the pixels (the
## square of the scale).

const TARGET_MS: float = 1000.0 / 60.0
## Wall-clock frames under vsync on Wayland (measured on the reference machine, 2026-12-06): no vblank lost, but the timer lands
## a few ms either side of the interval, so 2 frames in 10 read as over the miss line.
const VSYNC_JITTER: Array[float] = [16.7, 16.2, 19.3, 14.0, 16.9, 17.1, 16.3, 18.9, 14.4, 16.6]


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


# The same scene judged by the GPU's time: `gpu_native_ms` at scale 1, the wall clock held by vsync with its jitter, or
# `frame_ms` when the CPU sets the pace.
func _gpu_scene(adaptive: AdaptiveScale, gpu_native_ms: float, count: int, frame_ms: float = 0.0) -> void:
	for i: int in count:
		var gpu_ms: float = gpu_native_ms * adaptive.scale * adaptive.scale
		var wall: float = frame_ms if frame_ms > 0.0 else maxf(VSYNC_JITTER[i % VSYNC_JITTER.size()], gpu_ms)
		adaptive.sample(wall, gpu_ms)


func test_vsync_jitter_with_a_gpu_to_spare_stays_native() -> void:
	var over: int = 0
	for ms: float in VSYNC_JITTER:
		if ms > TARGET_MS * AdaptiveScale.MISS_FACTOR:
			over += 1
	assert_gte(over * 2, AdaptiveScale.DROP_MISSES, "the jitter alone reads as misses by the wall clock")
	var adaptive: AdaptiveScale = _controller()
	_gpu_scene(adaptive, 2.7, 3600)  # the tutorial at 2400x1350: about 2 ms of GPU a frame
	assert_true(adaptive.gpu_timed)
	assert_eq(adaptive.scale, 1.0)
	assert_eq(adaptive.changes, 0)


func test_a_cpu_bound_frame_does_not_drop_it() -> void:
	var adaptive: AdaptiveScale = _controller()
	_gpu_scene(adaptive, 4.0, 1200, 25.0)  # fewer pixels would not help
	assert_eq(adaptive.scale, 1.0)
	assert_lt(adaptive.inside_pct(), 1.0, "the frames still count as missed")


func test_a_gpu_bound_scene_drops_it_and_headroom_brings_it_back() -> void:
	var adaptive: AdaptiveScale = _controller()
	_gpu_scene(adaptive, 23.0, 300)
	assert_lt(adaptive.scale, 1.0)
	assert_lte(23.0 * adaptive.scale * adaptive.scale, TARGET_MS * AdaptiveScale.GPU_MISS_FACTOR, "the GPU fits again")
	assert_lte(adaptive.changes, 2, "in one or two steps, not one at a time")
	_gpu_scene(adaptive, 6.0, 600)  # the heavy shot is over; vsync still holds the wall clock
	assert_eq(adaptive.scale, 1.0, "the GPU's headroom shows through vsync, no probe needed")


func test_a_gpu_scene_at_the_edge_does_not_pump() -> void:
	var adaptive: AdaptiveScale = _controller()
	_gpu_scene(adaptive, 18.0, 7200)  # 14.6 ms at 0.9: probes up miss
	assert_lte(adaptive.changes, 14, "a few probes, each wait twice the last")
	assert_almost_eq(adaptive.scale, 0.9, 0.001)


func test_once_the_gpu_is_timed_a_missing_reading_is_not_a_frame_time() -> void:
	var adaptive: AdaptiveScale = _controller()
	adaptive.sample(16.7, 2.0)
	_feed(adaptive, 30.0, 200)  # no reading this frame (gpu 0): the wall clock's 30 ms is not the GPU's
	assert_true(adaptive.gpu_timed)
	assert_eq(adaptive.scale, 1.0)
