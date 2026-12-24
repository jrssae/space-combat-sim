extends GutTest
## `MotionBlurGate`: the blur strength the effect gets each rendered frame. A rebase moves the camera and every hull by
## kilometers in one tick and a cut puts the camera somewhere else, so the frames that straddle one must not be smeared.


var gate: MotionBlurGate


func before_each() -> void:
	gate = MotionBlurGate.new()


func test_passes_the_strength_through_when_nothing_happened() -> void:
	assert_almost_eq(gate.take(0.5), 0.5, 0.0001)
	assert_almost_eq(gate.take(0.5), 0.5, 0.0001, "and again next frame")


func test_strength_is_clamped_to_the_unit_range() -> void:
	assert_almost_eq(gate.take(3.0), 1.0, 0.0001)
	assert_almost_eq(gate.take(-1.0), 0.0, 0.0001)


func test_a_rebase_blanks_the_next_frames_then_the_blur_returns() -> void:
	gate.note_rebase()
	for i: int in MotionBlurGate.SKIP_FRAMES:
		assert_eq(gate.take(0.5), 0.0, "frame %d after the rebase is not blurred" % i)
	assert_almost_eq(gate.take(0.5), 0.5, 0.0001, "then it is back")


func test_the_skip_is_counted_in_frames_not_taken_as_a_flag() -> void:
	assert_gt(MotionBlurGate.SKIP_FRAMES, 0)
	gate.note_rebase()
	assert_eq(gate.skipping(), MotionBlurGate.SKIP_FRAMES)
	gate.take(0.5)
	assert_eq(gate.skipping(), MotionBlurGate.SKIP_FRAMES - 1)


func test_a_second_rebase_restarts_the_skip() -> void:
	gate.note_rebase()
	gate.take(0.5)
	gate.note_rebase()
	assert_eq(gate.skipping(), MotionBlurGate.SKIP_FRAMES)


func test_a_frame_with_blur_off_still_ages_the_skip() -> void:
	# The skip must run out in rendered frames even while the blur is switched off, or turning it on later
	# would find stale frames still counted.
	gate.note_rebase()
	for i: int in MotionBlurGate.SKIP_FRAMES:
		gate.take(0.0)
	assert_eq(gate.skipping(), 0)


# --- camera cuts ---------------------------------------------------------------------------------------------------


func test_a_cut_blanks_the_same_frames_as_a_rebase() -> void:
	gate.note_cut()
	for i: int in MotionBlurGate.SKIP_FRAMES:
		assert_eq(gate.take(0.5), 0.0, "frame %d after the cut is not blurred" % i)
	assert_almost_eq(gate.take(0.5), 0.5, 0.0001, "then it is back")


func test_the_first_camera_seen_is_no_cut_and_another_one_is() -> void:
	gate.see_view(7, Vector3(5000.0, 0.0, 0.0), 0.016)
	assert_eq(gate.skipping(), 0, "nothing was drawn before it")
	gate.see_view(7, Vector3(5000.0, 0.0, 0.0), 0.016)
	assert_eq(gate.skipping(), 0, "the same camera, still")
	gate.see_view(8, Vector3(5000.0, 0.0, 0.0), 0.016)
	assert_eq(gate.skipping(), MotionBlurGate.SKIP_FRAMES, "another camera, even at the same place")


func test_a_step_no_flight_covers_is_a_cut_at_any_frame_rate() -> void:
	for delta: float in [1.0 / 240.0, 1.0 / 60.0, 0.2]:
		gate = MotionBlurGate.new()
		gate.see_view(7, Vector3.ZERO, delta)
		var fast: Vector3 = Vector3(0.9 * MotionBlurGate.MAX_VIEW_SPEED_MPS * delta, 0.0, 0.0)
		gate.see_view(7, fast, delta)
		assert_eq(gate.skipping(), 0, "the fastest flight keeps its blur (%.3f s a frame)" % delta)
		gate.see_view(7, fast + Vector3(5000.0, 0.0, 0.0), delta)
		assert_eq(gate.skipping(), MotionBlurGate.SKIP_FRAMES, "a jump of 5 km does not (%.3f s a frame)" % delta)
