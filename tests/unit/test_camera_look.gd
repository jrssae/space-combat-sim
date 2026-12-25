extends GutTest
## CameraLook: the stick turns the view at a rate and a centred stick holds it, the mouse turns it by its travel, only
## releasing the look button returns it to centre (M3-T15).

const DT: float = 1.0 / 60.0

var look: CameraLook


func before_each() -> void:
	look = CameraLook.new()


func _run(seconds: float, active: bool, stick: Vector2, mouse_px: Vector2 = Vector2.ZERO) -> void:
	for i: int in int(seconds / DT):
		look.step(DT, active, stick, mouse_px, 0.1)


func test_a_full_stick_turns_at_the_look_rate_and_stops_at_the_limits() -> void:
	_run(0.5, true, Vector2(1.0, 0.0))
	assert_almost_eq(look.yaw_deg, 0.5 * CameraLook.STICK_LOOK_RATE_DEG_S, 0.5, "180 deg/s at full deflection")
	assert_eq(look.pitch_deg, 0.0)
	_run(2.0, true, Vector2(1.0, 0.0))
	assert_eq(look.yaw_deg, look.max_yaw_deg, "clamped at the limit")
	_run(2.0, true, Vector2(0.0, -1.0))
	assert_eq(look.pitch_deg, -look.max_pitch_deg)


func test_a_half_stick_turns_at_half_the_rate() -> void:
	_run(0.5, true, Vector2(-0.5, 0.0))
	assert_almost_eq(look.yaw_deg, -0.25 * CameraLook.STICK_LOOK_RATE_DEG_S, 0.5)


func test_a_centred_stick_holds_the_view_while_the_button_is_held() -> void:
	_run(0.25, true, Vector2(1.0, 0.5))
	var yaw: float = look.yaw_deg
	var pitch: float = look.pitch_deg
	assert_gt(yaw, 30.0)
	_run(3.0, true, Vector2.ZERO)
	assert_eq(look.yaw_deg, yaw, "still looking there after 3 s")
	assert_eq(look.pitch_deg, pitch)


func test_releasing_the_button_eases_back_to_centre() -> void:
	_run(0.5, true, Vector2(1.0, 0.5))
	assert_false(look.is_centred())
	_run(0.1, false, Vector2.ZERO)
	assert_false(look.is_centred(), "eases, does not snap")
	_run(2.0, false, Vector2.ZERO)
	assert_true(look.is_centred(), "the view is back on the nose")
	assert_eq(look.look_basis(), Basis.IDENTITY)


func test_the_mouse_turns_by_its_travel_and_holds_where_it_stops() -> void:
	look.step(DT, true, Vector2.ZERO, Vector2(100.0, 50.0), 0.1)
	assert_almost_eq(look.yaw_deg, 10.0, 1e-9)
	assert_almost_eq(look.pitch_deg, 5.0, 1e-9)
	_run(1.0, true, Vector2.ZERO)
	assert_almost_eq(look.yaw_deg, 10.0, 1e-9, "still looking there")


func test_the_mouse_is_clamped() -> void:
	look.step(DT, true, Vector2.ZERO, Vector2(1.0e6, -1.0e6), 0.1)
	assert_eq(look.yaw_deg, look.max_yaw_deg)
	assert_eq(look.pitch_deg, -look.max_pitch_deg)


func test_chase_orbits_further_than_the_cockpit_turns() -> void:
	look.set_mode(true)
	var cockpit_limit: float = look.max_yaw_deg
	look.set_mode(false)
	assert_gt(look.max_yaw_deg, cockpit_limit)


func test_the_chase_view_goes_round_the_ship_without_a_stop_by_stick_and_by_mouse() -> void:
	look.set_mode(false)
	for side: float in [1.0, -1.0] as Array[float]:
		for mouse: bool in [false, true] as Array[bool]:
			look.reset()
			var turned: float = 0.0
			for i: int in 300:  # five seconds: two turns and a half
				var before: float = look.yaw_deg
				var stick := Vector2.ZERO if mouse else Vector2(side, 0.0)
				look.step(DT, true, stick, Vector2(30.0 * side, 0.0) if mouse else Vector2.ZERO, 0.1)
				turned += look.yaw_toward(0.0, look.yaw_deg - before, 1.0)
				assert_between(look.yaw_deg, -180.0, 180.0)
			assert_almost_eq(turned, side * 900.0, 0.5, "mouse %s, side %.0f: never stopped" % [mouse, side])


func test_the_chase_view_reaches_straight_above_and_below_and_does_not_flip() -> void:
	look.set_mode(false)
	for side: float in [1.0, -1.0] as Array[float]:
		_run(3.0, true, Vector2(0.0, side))
		assert_almost_eq(look.pitch_deg, side * 90.0, 1e-6)
		assert_almost_eq((look.look_basis() * Vector3.FORWARD).y, side, 1e-6, "straight along the ship's up")
		assert_gt((look.look_basis() * Vector3.UP).dot(Vector3.BACK * side), 0.99, "still the right way up")


func test_released_from_behind_it_goes_back_the_shorter_way() -> void:
	look.set_mode(false)
	for side: float in [1.0, -1.0] as Array[float]:
		look.reset()
		_run(200.0 / CameraLook.STICK_LOOK_RATE_DEG_S + 0.5 * DT, true, Vector2(side, 0.0))
		assert_almost_eq(look.yaw_deg, -side * 160.0, 4.0, "200 degrees round is 160 the other way")
		var last: float = absf(look.yaw_deg)
		for i: int in 120:
			look.step(DT, false, Vector2.ZERO, Vector2.ZERO, 0.1)
			assert_true(absf(look.yaw_deg) <= last, "always nearer to the nose")
			last = absf(look.yaw_deg)
		assert_true(look.is_centred())


func test_the_cockpit_keeps_its_limits() -> void:
	look.set_mode(true)
	_run(5.0, true, Vector2(1.0, 0.0))
	_run(5.0, true, Vector2(0.0, 1.0))
	assert_eq(Vector2(look.yaw_deg, look.pitch_deg), Vector2(135.0, 80.0))
	assert_almost_eq(look.yaw_toward(135.0, -135.0, 0.5), 0.0, 1e-6, "the head turns back across the nose")


func test_look_right_points_the_camera_right() -> void:
	look.yaw_deg = 90.0
	var forward: Vector3 = look.look_basis() * Vector3.FORWARD
	assert_almost_eq(forward.x, 1.0, 1e-6, "yaw right turns toward +X")
	look.reset()
	look.pitch_deg = 90.0
	forward = look.look_basis() * Vector3.FORWARD
	assert_almost_eq(forward.y, 1.0, 1e-6, "pitch up turns toward +Y")
