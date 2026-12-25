extends GutTest
## AutopilotLook (M10-T110, Q133): while an autopilot flies, the view rests on its destination (chase: the whole orbit; cockpit: the
## head within 135 / 80 degrees) and follows it; the stick or the mouse leaves the view where the pilot puts it; a reset puts it
## back on the destination; the hand-back ends it.

const DT: float = 1.0 / 60.0
const TOL: float = 0.5

var look: CameraLook
var auto: AutopilotLook


func before_each() -> void:
	look = CameraLook.new()
	auto = AutopilotLook.new()


func _run(seconds: float, dir_local: Vector3, stick: Vector2 = Vector2.ZERO, mouse_px: Vector2 = Vector2.ZERO,
		reset: bool = false) -> void:
	for i: int in int(seconds / DT):
		auto.step(look, DT, AutopilotLook.aim_of(dir_local), stick, mouse_px, 0.1, reset and i == 0)


func test_the_aim_turns_the_view_along_the_direction() -> void:
	for dir: Vector3 in [Vector3(0, 0, -1), Vector3(1, 0, 0), Vector3(-1, 0.5, -1), Vector3(0.3, -0.8, 0.4), Vector3(0, 0, 1)]:
		var aim: Vector2 = AutopilotLook.aim_of(dir * 50.0)
		look.yaw_deg = aim.x
		look.pitch_deg = aim.y
		var forward: Vector3 = look.look_basis() * Vector3.FORWARD
		assert_almost_eq(forward.angle_to(dir.normalized()), 0.0, 1e-4, "the view looks along %s" % dir)
	assert_null(AutopilotLook.aim_of(Vector3(0.2, 0.0, 0.0)), "too close to point anywhere")


func test_in_the_chase_view_the_default_view_swings_round_to_a_destination_behind_and_follows_it() -> void:
	look.set_mode(false)
	_run(3.0, Vector3(-100.0, 0.0, 100.0))  # behind and to the left
	assert_almost_eq(look.yaw_deg, -135.0, TOL, "the camera orbits the ship to look past it")
	assert_almost_eq(look.pitch_deg, 0.0, TOL)
	assert_eq(auto.state_name(), "default")
	_run(3.0, Vector3(0.0, 100.0, -100.0))  # the destination moved: ahead and above
	assert_almost_eq(look.yaw_deg, 0.0, TOL, "it follows")
	assert_almost_eq(look.pitch_deg, 45.0, TOL)


func test_the_default_view_turns_smoothly_not_at_once() -> void:
	_run(DT, Vector3(100.0, 0.0, 0.0))
	assert_gt(look.yaw_deg, 0.0)
	assert_lt(look.yaw_deg, 10.0, "a swing, not a cut")


func test_in_the_cockpit_the_head_turns_within_its_limits() -> void:
	look.set_mode(true)
	_run(4.0, Vector3(0.0, 0.0, 100.0))  # dead astern
	assert_almost_eq(absf(look.yaw_deg), 135.0, TOL, "the head turns as far as it goes")
	_run(4.0, Vector3(0.0, 100.0, -1.0))  # straight up
	assert_almost_eq(look.pitch_deg, 80.0, TOL)


func test_a_destination_across_the_tail_is_followed_the_short_way() -> void:
	look.set_mode(false)
	_run(3.0, Vector3(-10.0, 0.0, 100.0))
	assert_lt(look.yaw_deg, -170.0)
	_run(DT, Vector3(10.0, 0.0, 100.0))
	assert_gt(absf(look.yaw_deg), 170.0, "it does not swing back across the nose")
	_run(3.0, Vector3(10.0, 0.0, 100.0))
	assert_gt(look.yaw_deg, 170.0, "it follows past straight behind")


func test_the_stick_leaves_the_view_where_the_pilot_puts_it() -> void:
	look.set_mode(false)
	_run(3.0, Vector3(0.0, 0.0, -100.0))
	_run(0.25, Vector3(0.0, 0.0, -100.0), Vector2(1.0, 0.0))
	assert_eq(auto.state_name(), "free")
	var put: float = look.yaw_deg
	assert_almost_eq(put, 45.0, 1.0, "the stick turns it at the look rate")
	_run(2.0, Vector3(0.0, 0.0, -100.0))
	assert_eq(look.yaw_deg, put, "let go, it stays: no ease back to the destination or the nose")


func test_the_pilot_turns_the_chase_view_all_the_way_round_under_an_autopilot_too() -> void:
	look.set_mode(false)
	_run(1.5, Vector3(0.0, 0.0, -100.0), Vector2(1.0, 0.0))
	assert_almost_eq(look.yaw_deg, -90.0, 3.5, "270 degrees round")


func test_the_mouse_takes_the_view_too() -> void:
	_run(2.0, Vector3(0.0, 0.0, -100.0), Vector2.ZERO, Vector2(100.0, 0.0))
	assert_eq(auto.state_name(), "free")
	assert_gt(look.yaw_deg, 0.0)


func test_a_reset_puts_the_view_back_on_the_destination() -> void:
	look.set_mode(false)
	_run(0.5, Vector3(0.0, 0.0, -100.0), Vector2(0.0, 1.0))
	assert_gt(look.pitch_deg, 30.0)
	_run(3.0, Vector3(100.0, 0.0, 0.0), Vector2.ZERO, Vector2.ZERO, true)
	assert_eq(auto.state_name(), "default")
	assert_almost_eq(look.yaw_deg, 90.0, TOL)
	assert_almost_eq(look.pitch_deg, 0.0, TOL)


func test_no_direction_holds_the_view() -> void:
	_run(1.0, Vector3(100.0, 0.0, 0.0))
	var held: float = look.yaw_deg
	auto.step(look, DT, null, Vector2.ZERO, Vector2.ZERO, 0.1, false)
	assert_eq(look.yaw_deg, held)


func test_the_hand_back_ends_it_and_the_next_autopilot_starts_on_its_destination() -> void:
	_run(0.2, Vector3(0.0, 0.0, -100.0), Vector2(1.0, 0.0))
	auto.end()
	assert_eq(auto.state_name(), "off")
	assert_true(auto.tracking)
