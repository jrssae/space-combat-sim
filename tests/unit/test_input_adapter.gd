extends GutTest
## The input adapter's axes: neutral, triggers, strafe, aim, inversion, the stick split, roll keys, wing orders and edges.

const DT := 1.0 / 60.0

var adapter: InputAdapter
var source: FakeInputSource


func before_each() -> void:
	adapter = InputAdapter.new()
	source = FakeInputSource.new()


func test_neutral_input_is_a_zero_command() -> void:
	var cmd: PilotCommand = adapter.sample(source, DT)
	assert_eq(cmd.flight.main_left, 0.0)
	assert_eq(cmd.flight.main_right, 0.0)
	assert_eq(cmd.flight.strafe, Vector2.ZERO)
	assert_eq(cmd.flight.rot, Vector3.ZERO)
	assert_false(cmd.flight.brake)
	assert_false(cmd.combat.fire)
	assert_almost_eq(source.polled_dt, DT, 1e-12, "source is polled once per sample")


func test_triggers_and_bumpers_map_per_side() -> void:
	source.hold(InputAdapter.MAIN_RIGHT, 0.8)
	source.hold(InputAdapter.MAIN_LEFT, 0.3)
	source.hold(InputAdapter.RETRO_LEFT)
	var flight: FlightCommand = adapter.sample(source, DT).flight
	assert_almost_eq(flight.main_right, 0.8, 1e-9)
	assert_almost_eq(flight.main_left, 0.3, 1e-9)
	assert_eq(flight.retro_left, 1.0)
	assert_eq(flight.retro_right, 0.0)


func test_strafe_radial_deadzone_and_signs() -> void:
	adapter.stick_deadzone = 0.15
	source.hold(InputAdapter.STRAFE_RIGHT, 0.1)
	assert_eq(adapter.sample(source, DT).flight.strafe, Vector2.ZERO, "inside the radial deadzone")
	source.hold(InputAdapter.STRAFE_RIGHT, 0.575)
	assert_almost_eq(adapter.sample(source, DT).flight.strafe.x, 0.5, 1e-6, "rescaled outside it")
	source.release_all()
	source.hold(InputAdapter.STRAFE_UP, 1.0)
	assert_almost_eq(adapter.sample(source, DT).flight.strafe.y, 1.0, 1e-6, "stick up = heave up")
	source.release_all()
	source.hold(InputAdapter.STRAFE_LEFT, 1.0)
	source.hold(InputAdapter.STRAFE_DOWN, 1.0)
	var diag: Vector2 = adapter.sample(source, DT).flight.strafe
	assert_almost_eq(diag.length(), 1.0, 1e-6, "full diagonal is unit length")
	assert_lt(diag.x, 0.0)
	assert_lt(diag.y, 0.0)


func test_aim_expo_and_pilot_signs() -> void:
	adapter.stick_deadzone = 0.0
	source.hold(InputAdapter.YAW_RIGHT, 0.5)  # right stick right
	assert_almost_eq(adapter.sample(source, DT).flight.rot.y, pow(0.5, 1.5), 1e-6, "expo 1.5 on yaw, stick right = yaw right")
	source.release_all()
	source.hold(InputAdapter.YAW_LEFT, 1.0)
	assert_almost_eq(adapter.sample(source, DT).flight.rot.y, -1.0, 1e-6, "stick left = yaw left")
	source.release_all()
	source.hold(InputAdapter.PITCH_UP, 1.0)  # stick back
	assert_almost_eq(adapter.sample(source, DT).flight.rot.x, 1.0, 1e-6, "stick back = nose up")
	source.release_all()
	source.hold(InputAdapter.PITCH_DOWN, 0.5)
	assert_almost_eq(adapter.sample(source, DT).flight.rot.x, -pow(0.5, 1.5), 1e-6)


func test_strafe_is_linear_not_expo() -> void:
	adapter.stick_deadzone = 0.0
	source.hold(InputAdapter.STRAFE_RIGHT, 0.5)
	assert_almost_eq(adapter.sample(source, DT).flight.strafe.x, 0.5, 1e-6)


func test_invert_y() -> void:
	adapter.invert_y = true
	source.hold(InputAdapter.PITCH_UP, 1.0)
	assert_almost_eq(adapter.sample(source, DT).flight.rot.x, -1.0, 1e-6)


# The stick at `deg` clockwise from straight up, full deflection: (pitch, yaw, roll).
func _split_at(deg: float, length: float = 1.0) -> Vector3:
	var r: float = deg_to_rad(deg)
	return InputAdapter.split_stick(Vector2(sin(r), cos(r)) * length)


func test_the_stick_splits_into_pitch_yaw_and_roll_by_direction() -> void:
	assert_almost_eq(_split_at(0.0), Vector3(1.0, 0.0, 0.0), Vector3.ONE * 1e-6, "straight up: pitch up")
	assert_almost_eq(_split_at(22.0), Vector3(1.0, 0.0, 0.0), Vector3.ONE * 1e-6, "inside the pitch sector")
	assert_almost_eq(_split_at(23.0), Vector3(0.0, 0.0, 1.0), Vector3.ONE * 1e-6, "up-right diagonal: roll right")
	assert_almost_eq(_split_at(45.0), Vector3(0.0, 0.0, 1.0), Vector3.ONE * 1e-6)
	assert_almost_eq(_split_at(67.0), Vector3(0.0, 0.0, 1.0), Vector3.ONE * 1e-6)
	assert_almost_eq(_split_at(68.0), Vector3(0.0, 1.0, 0.0), Vector3.ONE * 1e-6, "inside the yaw sector")
	assert_almost_eq(_split_at(90.0), Vector3(0.0, 1.0, 0.0), Vector3.ONE * 1e-6, "straight right: yaw right")
	assert_almost_eq(_split_at(135.0), Vector3(0.0, 0.0, 1.0), Vector3.ONE * 1e-6, "down-right rolls right too")
	assert_almost_eq(_split_at(180.0), Vector3(-1.0, 0.0, 0.0), Vector3.ONE * 1e-6, "straight down: pitch down")
	assert_almost_eq(_split_at(225.0), Vector3(0.0, 0.0, -1.0), Vector3.ONE * 1e-6, "down-left rolls left")
	assert_almost_eq(_split_at(270.0), Vector3(0.0, -1.0, 0.0), Vector3.ONE * 1e-6, "straight left: yaw left")
	assert_almost_eq(_split_at(315.0), Vector3(0.0, 0.0, -1.0), Vector3.ONE * 1e-6, "up-left rolls left")
	assert_almost_eq(_split_at(45.0, 0.5).z, pow(0.5, 1.5), 1e-6, "one axis, at the deflection after expo")
	assert_eq(InputAdapter.split_stick(Vector2.ZERO), Vector3.ZERO)
	assert_eq(InputAdapter.STICK_SECTOR_HALF_DEG, 22.5)


func test_the_right_stick_drives_one_axis_at_a_time_inside_its_radial_deadzone() -> void:
	adapter.stick_deadzone = 0.15
	source.hold(InputAdapter.YAW_RIGHT, 0.1)
	source.hold(InputAdapter.PITCH_UP, 0.1)
	assert_eq(adapter.sample(source, DT).flight.rot, Vector3.ZERO, "|(0.1, 0.1)| = 0.14 is inside the radial deadzone")
	source.hold(InputAdapter.YAW_RIGHT, 0.575)
	source.release(InputAdapter.PITCH_UP)
	var rot: Vector3 = adapter.sample(source, DT).flight.rot
	assert_almost_eq(rot.y, pow(0.5, 1.5), 1e-6, "rescaled (to 0.5), then expo")
	assert_eq(rot.x, 0.0)
	assert_eq(rot.z, 0.0)
	source.hold(InputAdapter.YAW_LEFT, 1.0)
	source.release(InputAdapter.YAW_RIGHT)
	source.hold(InputAdapter.PITCH_DOWN, 1.0)
	var diag: Vector3 = adapter.sample(source, DT).flight.rot
	assert_almost_eq(diag.z, -1.0, 1e-6, "a full down-left diagonal rolls left at full rate")
	assert_eq(diag.x, 0.0, "and neither pitches")
	assert_eq(diag.y, 0.0, "nor yaws")


func test_the_roll_keys_add_to_the_sticks_roll() -> void:
	adapter.stick_deadzone = 0.0
	source.hold(InputAdapter.ROLL_LEFT)  # unbound by default since M10-T104; a profile may bind it
	assert_eq(adapter.sample(source, DT).flight.rot, Vector3(0.0, 0.0, -1.0), "full roll from the first tick")
	source.release_all()
	source.hold(InputAdapter.ROLL_RIGHT)
	source.hold(InputAdapter.YAW_RIGHT, 0.5)
	source.hold(InputAdapter.PITCH_UP, 0.5)  # up-right diagonal: roll right too
	assert_eq(adapter.sample(source, DT).flight.rot.z, 1.0, "clamped at full")
	source.release(InputAdapter.ROLL_RIGHT)
	source.hold(InputAdapter.ROLL_LEFT)
	assert_almost_eq(adapter.sample(source, DT).flight.rot.z, pow(sqrt(0.5), 1.5) - 1.0, 1e-6, "the key against the stick")


func test_the_banked_roll_keys_roll_and_pitch_together() -> void:
	# M10-T104 (Q125): Q/E roll left/right while climbing, Z/C while diving; full roll, BANK_PITCH of pitch.
	var cases: Dictionary = {
		InputAdapter.ROLL_LEFT_CLIMB: Vector3(InputAdapter.BANK_PITCH, 0.0, -1.0),
		InputAdapter.ROLL_RIGHT_CLIMB: Vector3(InputAdapter.BANK_PITCH, 0.0, 1.0),
		InputAdapter.ROLL_LEFT_DIVE: Vector3(-InputAdapter.BANK_PITCH, 0.0, -1.0),
		InputAdapter.ROLL_RIGHT_DIVE: Vector3(-InputAdapter.BANK_PITCH, 0.0, 1.0),
	}
	for action: StringName in cases:
		source.release_all()
		source.hold(action)
		assert_eq(adapter.sample(source, DT).flight.rot, cases[action], String(action))
	assert_gt(InputAdapter.BANK_PITCH, 0.0)
	assert_lt(InputAdapter.BANK_PITCH, 1.0, "less pitch than roll: a bank, not a loop")


func test_the_banked_roll_keys_combine_and_clamp() -> void:
	source.hold(InputAdapter.ROLL_LEFT_CLIMB)
	source.hold(InputAdapter.ROLL_RIGHT_CLIMB)
	assert_eq(adapter.sample(source, DT).flight.rot, Vector3(InputAdapter.BANK_PITCH, 0.0, 0.0), "Q and E: the rolls cancel, one climb")
	source.release_all()
	source.hold(InputAdapter.ROLL_LEFT_CLIMB)
	source.hold(InputAdapter.ROLL_LEFT_DIVE)
	assert_eq(adapter.sample(source, DT).flight.rot, Vector3(0.0, 0.0, -1.0), "Q and Z: the pitches cancel, roll clamped at full")
	source.release_all()
	adapter.invert_y = true
	source.hold(InputAdapter.ROLL_RIGHT_CLIMB)
	assert_eq(adapter.sample(source, DT).flight.rot.x, InputAdapter.BANK_PITCH, "invert_y leaves the keys alone: E climbs")


func test_invert_y_flips_only_the_sticks_pitch() -> void:
	adapter.invert_y = true
	adapter.stick_deadzone = 0.0
	source.hold(InputAdapter.YAW_RIGHT, 1.0)
	source.hold(InputAdapter.PITCH_UP, 1.0)  # up-right diagonal
	assert_almost_eq(adapter.sample(source, DT).flight.rot.z, 1.0, 1e-6, "the diagonal still rolls right")


func test_wing_orders_are_one_tick_edges_in_the_ui_command() -> void:
	# Keys 1-4 (M3-T07): orders reach the WingDirector as UiCommand edges, never through Input.
	source.hold(InputAdapter.WING_FORM, 1.0, true)
	var first: PilotCommand = adapter.sample(source, DT)
	assert_true(first.ui.wing_form)
	assert_false(first.ui.wing_attack or first.ui.wing_engage or first.ui.wing_cover)
	assert_true(first.ui.to_dict()["wing_form"])
	assert_false(adapter.sample(source, DT).ui.wing_form, "held is not a second order")
	source.keyboard_mouse_enabled = false
	source.release_all()
	adapter.sample(source, DT)
	source.hold(InputAdapter.WING_COVER, 1.0, true)
	assert_false(adapter.sample(source, DT).ui.wing_cover, "the console has the keyboard")


func test_edges_fire_for_one_tick() -> void:
	source.hold(InputAdapter.TOGGLE_ASSIST)
	source.hold(InputAdapter.TOGGLE_CAMERA)
	source.hold(InputAdapter.TARGET_AHEAD)
	var first: PilotCommand = adapter.sample(source, DT)
	assert_true(first.flight.toggle_assist)
	assert_true(first.ui.toggle_camera)
	assert_true(first.combat.target_ahead, "R3 / G: target ahead on the press")
	var second: PilotCommand = adapter.sample(source, DT)
	assert_false(second.flight.toggle_assist, "held is not a second edge")
	assert_false(second.ui.toggle_camera)
	assert_false(second.combat.target_ahead)
	source.release_all()
	adapter.sample(source, DT)
	source.hold(InputAdapter.TOGGLE_ASSIST)
	assert_true(adapter.sample(source, DT).flight.toggle_assist, "press again, edge again")


func test_every_edge_maps_to_its_field() -> void:
	var fields: Dictionary = {
		InputAdapter.FIRE: func(c: PilotCommand) -> bool: return c.combat.fire_pressed,
		InputAdapter.WEAPON_NEXT: func(c: PilotCommand) -> bool: return c.combat.weapon_next,
		InputAdapter.TARGET_AHEAD: func(c: PilotCommand) -> bool: return c.combat.target_ahead,
		InputAdapter.TOGGLE_ASSIST: func(c: PilotCommand) -> bool: return c.flight.toggle_assist,
		InputAdapter.TOGGLE_CAMERA: func(c: PilotCommand) -> bool: return c.ui.toggle_camera,
		InputAdapter.RESET_SHIP: func(c: PilotCommand) -> bool: return c.ui.reset,
		InputAdapter.PAUSE: func(c: PilotCommand) -> bool: return c.ui.pause,
		InputAdapter.TOGGLE_OVERLAY: func(c: PilotCommand) -> bool: return c.ui.toggle_overlay,
		InputAdapter.TARGET_PREV: func(c: PilotCommand) -> bool: return c.combat.target_prev,
		InputAdapter.SCREENSHOT: func(c: PilotCommand) -> bool: return c.ui.screenshot,
		InputAdapter.AUTOTRACK: func(c: PilotCommand) -> bool: return c.flight.autotrack,
		InputAdapter.WING_ATTACK: func(c: PilotCommand) -> bool: return c.ui.wing_attack,
		InputAdapter.WING_FORM: func(c: PilotCommand) -> bool: return c.ui.wing_form,
		InputAdapter.WING_ENGAGE: func(c: PilotCommand) -> bool: return c.ui.wing_engage,
		InputAdapter.WING_COVER: func(c: PilotCommand) -> bool: return c.ui.wing_cover,
		InputAdapter.TOGGLE_RUNNING_LIGHTS: func(c: PilotCommand) -> bool: return c.ui.toggle_running_lights,
		InputAdapter.COMMS_MENU: func(c: PilotCommand) -> bool: return c.ui.comms_open,
		InputAdapter.WING_DOCK: func(c: PilotCommand) -> bool: return c.ui.wing_dock,
		InputAdapter.WING_FORM_HOLD: func(c: PilotCommand) -> bool: return c.ui.wing_form_hold,
		InputAdapter.WING_HOLD: func(c: PilotCommand) -> bool: return c.ui.wing_hold,
		InputAdapter.SUBSYSTEM_NEXT: func(c: PilotCommand) -> bool: return c.combat.subsystem_next,
	}
	assert_eq(fields.size(), InputAdapter.EDGE_ACTIONS.size(), "every edge action is covered")
	for action: StringName in fields.keys():
		adapter.reset()
		source.release_all()
		source.hold(action)
		var cmd: PilotCommand = adapter.sample(source, DT)
		assert_true((fields[action] as Callable).call(cmd), String(action))
