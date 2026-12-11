extends FlightModelCase
## FlightModel: command to body-frame forces, exactly architecture §5.2. One test per row of the §5.2 "what the
## player must experience" table (assist off and on), the sign conventions (the extras are in `test_flight_model_extras`). Expected
## values are derived from the ShipSpec resource and the hardpoints fixture, never hard-coded.


# --- ShipSpec resource -------------------------------------------------------------------------------------------


func test_ship_spec_resource_matches_the_section_5_1_defaults() -> void:
	var defaults := ShipSpec.new()
	assert_eq(spec.asset_id, "starfury_aurora")
	assert_eq(spec.hardpoints_path(), "res://assets/generated/starfury_aurora/hardpoints.json")
	assert_eq(spec.mass, 48000.0)
	assert_eq(spec.inertia, Vector3(6.0e5, 6.0e5, 5.0e5))
	assert_eq(spec.pod_main_thrust, 3.6e5)
	assert_eq(spec.pod_retro_thrust, 3.6e5, "reverse = forward (M3-T15)")
	assert_eq(spec.rcs_force_max, Vector3(7.2e5, 7.2e5, 0.0), "half the forward thrust, sway and heave (M3-T15)")
	assert_eq(spec.rcs_torque_max, Vector3(9.4e5, 9.4e5, 1.57e6))
	assert_eq(spec.rate_max, Vector3(60.0, 60.0, 90.0))
	assert_eq(spec.assist_gain_k, 6.0)
	assert_eq(spec.pod_yaw_gain, 0.5)
	assert_eq(spec.pod_yaw_deadzone, 0.10)
	assert_eq(spec.pod_yaw_smoothing_s, 0.15)
	assert_eq(spec.brake_gain_k, 2.0)
	assert_eq(spec.exhaust_velocity, 30000.0)
	for property: Dictionary in defaults.get_property_list():
		var usage: int = property["usage"]
		if (usage & PROPERTY_USAGE_SCRIPT_VARIABLE) != 0 and property["name"] != "asset_id" and property["name"] != "weapon":
			assert_eq(spec.get(property["name"]), defaults.get(property["name"]), "resource agrees with the code default for %s" % property["name"])
	assert_eq(spec.hull_max, 300.0)
	assert_eq(spec.engine_glow_color, Color(0.7, 0.9, 1.8, 1.0))
	assert_not_null(spec.weapon, "the Starfury carries its pulse cannon spec")
	assert_almost_eq(spec.rate_max_rad(), Vector3(deg_to_rad(60.0), deg_to_rad(60.0), deg_to_rad(90.0)), Vector3.ONE * EPS)
	assert_almost_eq(model.main_total(), 4.0 * main_t, EPS)
	assert_almost_eq(model.retro_total(), 4.0 * retro_t, EPS)


# --- Sign conventions ---------------------------------------------------------------------------------------------


func test_axis_sign_maps_pilot_axes_to_body_axes_once() -> void:
	assert_eq(FlightModel.AXIS_SIGN, Vector3(1.0, -1.0, -1.0))
	var pitch_up: FlightOutput = _run(_rot(1.0, 0.0, 0.0), false)
	assert_almost_eq(pitch_up.torque_b, Vector3(spec.rcs_torque_max.x, 0.0, 0.0), Vector3.ONE * SUM_TOL, "pitch up = +x")
	var yaw_right: FlightOutput = _run(_rot(0.0, 1.0, 0.0), false)
	assert_almost_eq(yaw_right.torque_b, Vector3(0.0, -spec.rcs_torque_max.y, 0.0), Vector3.ONE * SUM_TOL, "yaw right = -y")
	var roll_right: FlightOutput = _run(_rot(0.0, 0.0, 1.0), false)
	assert_almost_eq(roll_right.torque_b, Vector3(0.0, 0.0, -spec.rcs_torque_max.z), Vector3.ONE * SUM_TOL, "roll right = -z")
	# Assist on from rest: the rate target carries the same signs and the controller saturates toward it.
	var on_pitch: FlightOutput = _run(_rot(1.0, 0.0, 0.0), true)
	assert_almost_eq(on_pitch.rate_target_b, Vector3(spec.rate_max_rad().x, 0.0, 0.0), Vector3.ONE * EPS)
	assert_almost_eq(on_pitch.torque_b, Vector3(spec.rcs_torque_max.x, 0.0, 0.0), Vector3.ONE * SUM_TOL)
	var on_yaw: FlightOutput = _run(_rot(0.0, 1.0, 0.0), true)
	assert_almost_eq(on_yaw.rate_target_b, Vector3(0.0, -spec.rate_max_rad().y, 0.0), Vector3.ONE * EPS)
	assert_almost_eq(on_yaw.torque_b, Vector3(0.0, -spec.rcs_torque_max.y, 0.0), Vector3.ONE * SUM_TOL)
	var on_roll: FlightOutput = _run(_rot(0.0, 0.0, 1.0), true)
	assert_almost_eq(on_roll.rate_target_b, Vector3(0.0, 0.0, -spec.rate_max_rad().z), Vector3.ONE * EPS)
	assert_almost_eq(on_roll.torque_b, Vector3(0.0, 0.0, -spec.rcs_torque_max.z), Vector3.ONE * SUM_TOL)


# --- §5.2 table, one test per row ---------------------------------------------------------------------------------


func test_rt_plus_lt_equal_fly_straight() -> void:
	var cmd: FlightCommand = _triggers(0.5, 0.5)
	for assist_on: bool in [false, true]:
		var out: FlightOutput = _run(cmd, assist_on)
		assert_almost_eq(out.force_b, Vector3(0.0, 0.0, -0.5 * 4.0 * main_t), Vector3.ONE * SUM_TOL, _mode(assist_on))
		assert_almost_eq(out.force_b.z / spec.mass, -0.5 * 4.0 * main_t / spec.mass, EPS, "AC5a acceleration")
		assert_eq(out.torque_b, Vector3.ZERO, "zero net torque " + _mode(assist_on))
		assert_eq(out.rcs_torque_b, Vector3.ZERO, _mode(assist_on))
		assert_eq(out.trim, 0.0, _mode(assist_on))
		assert_eq(out.group_levels, PackedFloat64Array([0.5, 0.5, 0.0, 0.0]), _mode(assist_on))
		assert_eq(out.pod_yaw_cmd, 0.0, _mode(assist_on))


func test_rt_with_lt_inside_the_deadzone_flies_straight_only_with_assist() -> void:
	var cmd: FlightCommand = _triggers(0.95, 1.0)
	var imbalance: float = 0.05 * rt_torque
	var off: FlightOutput = _run(cmd, false)
	assert_almost_eq(off.torque_b.y, imbalance, SUM_TOL, "assist off: the imbalance yaws the nose left")
	assert_eq(off.rcs_torque_b, Vector3.ZERO)
	var on: FlightOutput = _run(cmd, true)
	assert_almost_eq(on.torque_b.y, 0.0, SUM_TOL, "assist on: RCS cancels the small imbalance")
	assert_almost_eq(on.rcs_torque_b.y, -imbalance, SUM_TOL)
	assert_eq(on.rate_target_b, Vector3.ZERO, "inside the deadzone there is no yaw command")
	assert_eq(on.trim, 0.0, "no trim needed")
	assert_eq(on.group_levels, PackedFloat64Array([1.0, 0.95, 0.0, 0.0]), "levels untouched")


func test_rt_alone_assist_off_yaws_nose_left_and_the_spin_keeps_building() -> void:
	var cmd: FlightCommand = _triggers(0.0, 1.0)
	for tick: int in 30:
		var w := Vector3(0.0, 0.1 * tick, 0.0)  # whatever the spin already is
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, w, Vector3.ZERO, false, DT)
		assert_almost_eq(out.torque_b, Vector3(0.0, rt_torque, 0.0), Vector3.ONE * SUM_TOL, "r x F of the right mains, nothing else")
		assert_almost_eq(out.torque_b.y / spec.inertia.y, rt_torque / spec.inertia.y, EPS, "AC5b yaw acceleration = Σ x_i · T / I_y")
		assert_almost_eq(out.force_b, Vector3(0.0, 0.0, -2.0 * main_t), Vector3.ONE * SUM_TOL)
		assert_eq(out.rcs_torque_b, Vector3.ZERO)
		assert_eq(out.trim, 0.0)
		assert_eq(out.pod_yaw_cmd, 0.0)
		assert_eq(out.group_levels, PackedFloat64Array([1.0, 0.0, 0.0, 0.0]))
	assert_gt(rt_torque, 0.0, "nose left is +y")


func test_rt_alone_assist_on_turns_nose_left_at_a_steady_trimmed_rate() -> void:
	var cmd: FlightCommand = _triggers(0.0, 1.0)
	var first: FlightOutput = _run(cmd, true)
	assert_gte(first.torque_b.y, 0.0, "turn-in starts nose left")
	assert_gt(first.trim, 0.0, "the right side is trimmed from the first tick")
	var out: FlightOutput = _settle(cmd, true)
	var rate: float = spec.pod_yaw_gain * spec.rate_max_rad().y
	assert_almost_eq(out.rate_target_b, Vector3(0.0, rate, 0.0), Vector3.ONE * EPS, "steady 30 deg/s nose left")
	assert_almost_eq(out.pod_yaw_cmd, -spec.pod_yaw_gain, EPS, "pilot terms: yaw left")
	assert_almost_eq(out.torque_b.y, 0.0, SUM_TOL, "holding the rate needs zero net torque")
	assert_almost_eq(out.rcs_torque_b.y, -spec.rcs_torque_max.y, SUM_TOL, "RCS cancels all it can")
	var lam: float = spec.rcs_torque_max.y / rt_torque
	assert_almost_eq(out.trim, 1.0 - lam, 1e-5, "POD TRIM")
	assert_almost_eq(out.group_levels[ThrusterLayout.Group.R_MAIN], lam, 1e-5)
	assert_eq(out.group_levels[ThrusterLayout.Group.L_MAIN], 0.0)
	_assert_levels_almost(out.main_levels, [lam, lam, 0.0, 0.0], 1e-5, "the right side is trimmed")
	assert_eq(out.retro_levels, PackedFloat64Array([0.0, 0.0, 0.0, 0.0]))
	assert_almost_eq(out.force_b, Vector3(0.0, 0.0, -2.0 * main_t * lam), Vector3.ONE * SUM_TOL, "still accelerating at the trimmed level")
	_assert_levels_within_pilot(out, cmd)


func test_lt_alone_mirrors_rt() -> void:
	var cmd: FlightCommand = _triggers(1.0, 0.0)
	var off: FlightOutput = _run(cmd, false)
	assert_almost_eq(off.torque_b, Vector3(0.0, -rt_torque, 0.0), Vector3.ONE * SUM_TOL, "nose right")
	assert_almost_eq(off.force_b, Vector3(0.0, 0.0, -2.0 * main_t), Vector3.ONE * SUM_TOL)
	var on: FlightOutput = _settle(cmd, true)
	var rate: float = spec.pod_yaw_gain * spec.rate_max_rad().y
	assert_almost_eq(on.rate_target_b, Vector3(0.0, -rate, 0.0), Vector3.ONE * EPS)
	assert_almost_eq(on.pod_yaw_cmd, spec.pod_yaw_gain, EPS)
	assert_almost_eq(on.torque_b.y, 0.0, SUM_TOL)
	var lam: float = spec.rcs_torque_max.y / rt_torque
	assert_almost_eq(on.trim, 1.0 - lam, 1e-5)
	_assert_levels_almost(on.main_levels, [0.0, 0.0, lam, lam], 1e-5, "the left side is trimmed")
	_assert_levels_within_pilot(on, cmd)


func test_rb_plus_lb_decelerate_straight() -> void:
	var cmd: FlightCommand = _bumpers(1.0, 1.0)
	for assist_on: bool in [false, true]:
		var out: FlightOutput = _run(cmd, assist_on)
		assert_almost_eq(out.force_b, Vector3(0.0, 0.0, 4.0 * retro_t), Vector3.ONE * SUM_TOL, "AC5c: aft " + _mode(assist_on))
		assert_eq(out.torque_b, Vector3.ZERO, _mode(assist_on))
		assert_eq(out.trim, 0.0, _mode(assist_on))
		assert_eq(out.retro_levels, PackedFloat64Array([1.0, 1.0, 1.0, 1.0]), _mode(assist_on))


func test_rb_alone_decelerates_and_yaws_nose_right() -> void:
	var cmd: FlightCommand = _bumpers(0.0, 1.0)
	assert_lt(rb_torque, 0.0, "right retros push the nose right (-y)")
	var off: FlightOutput = _run(cmd, false)
	assert_almost_eq(off.torque_b, Vector3(0.0, rb_torque, 0.0), Vector3.ONE * SUM_TOL)
	assert_almost_eq(off.force_b, Vector3(0.0, 0.0, 2.0 * retro_t), Vector3.ONE * SUM_TOL)
	var first: FlightOutput = _run(cmd, true)
	assert_lt(first.rate_target_b.y, 0.0, "assist: RB commands yaw right")
	assert_lt(first.torque_b.y, 0.0)
	var on: FlightOutput = _settle(cmd, true)
	var rate: float = spec.pod_yaw_gain * spec.rate_max_rad().y
	assert_almost_eq(on.rate_target_b, Vector3(0.0, -rate, 0.0), Vector3.ONE * EPS, "steady 30 deg/s nose right")
	assert_almost_eq(on.torque_b.y, 0.0, SUM_TOL)
	var lam: float = spec.rcs_torque_max.y / absf(rb_torque)
	assert_almost_eq(on.trim, 1.0 - lam, 1e-5, "the right retros are trimmed")
	_assert_levels_almost(on.retro_levels, [lam, lam, 0.0, 0.0], 1e-5, "the right retros are trimmed")
	assert_gt(on.force_b.z, 0.0, "still decelerating")
	_assert_levels_within_pilot(on, cmd)


func test_dpad_right_plus_lt_adds_and_caps_at_rate_max() -> void:
	var cmd: FlightCommand = _triggers(1.0, 0.0)
	cmd.rot = Vector3(0.0, 1.0, 0.0)
	var off: FlightOutput = _run(cmd, false)
	assert_almost_eq(off.torque_b.y, -spec.rcs_torque_max.y - rt_torque, SUM_TOL, "raw torque plus pod yaw")
	var first: FlightOutput = _run(cmd, true)
	assert_lt(first.torque_b.y, -spec.rcs_torque_max.y, "left-pod torque speeds the turn-in beyond RCS alone")
	assert_eq(first.trim, 0.0, "nothing to trim while the pods help")
	var on: FlightOutput = _settle(cmd, true)
	assert_almost_eq(on.rate_target_b, Vector3(0.0, -spec.rate_max_rad().y, 0.0), Vector3.ONE * EPS, "capped at rate_max")
	assert_almost_eq(on.torque_b.y, 0.0, SUM_TOL)
	assert_gt(on.trim, 0.0)
	_assert_levels_within_pilot(on, cmd)


func test_right_stick_back_pitches_up_and_dpad_right_yaws_right() -> void:
	for assist_on: bool in [false, true]:
		var up: FlightOutput = _run(_rot(1.0, 0.0, 0.0), assist_on)
		assert_almost_eq(up.torque_b, Vector3(spec.rcs_torque_max.x, 0.0, 0.0), Vector3.ONE * SUM_TOL, "nose up " + _mode(assist_on))
		var down: FlightOutput = _run(_rot(-0.5, 0.0, 0.0), assist_on)
		assert_lt(down.torque_b.x, 0.0, "nose down " + _mode(assist_on))
		var right: FlightOutput = _run(_rot(0.0, 1.0, 0.0), assist_on)
		assert_almost_eq(right.torque_b, Vector3(0.0, -spec.rcs_torque_max.y, 0.0), Vector3.ONE * SUM_TOL, "nose right " + _mode(assist_on))
		assert_eq(right.force_b, Vector3.ZERO, "no translation " + _mode(assist_on))
	# Assist on: a rate, so it stops when centred and the rate is reached.
	var reached: FlightOutput = model.compute(_rot(1.0, 0.0, 0.0), Vector3.ZERO, Vector3(spec.rate_max_rad().x, 0.0, 0.0), Vector3.ZERO, true, DT)
	assert_eq(reached.torque_b, Vector3.ZERO, "at the commanded rate the controller is quiet")
	var half: FlightOutput = model.compute(_rot(0.5, 0.0, 0.0), Vector3.ZERO, Vector3(0.5 * spec.rate_max_rad().x, 0.0, 0.0), Vector3.ZERO, true, DT)
	assert_almost_eq(half.torque_b, Vector3.ZERO, Vector3.ONE * SUM_TOL, "half deflection = half rate")


func test_right_stick_right_rolls_right() -> void:
	for assist_on: bool in [false, true]:
		var out: FlightOutput = _run(_rot(0.0, 0.0, 1.0), assist_on)
		assert_almost_eq(out.torque_b, Vector3(0.0, 0.0, -spec.rcs_torque_max.z), Vector3.ONE * SUM_TOL, "roll right = -z " + _mode(assist_on))
		var left: FlightOutput = _run(_rot(0.0, 0.0, -1.0), assist_on)
		assert_almost_eq(left.torque_b, Vector3(0.0, 0.0, spec.rcs_torque_max.z), Vector3.ONE * SUM_TOL, "roll left = +z " + _mode(assist_on))
	var on: FlightOutput = _run(_rot(0.0, 0.0, 1.0), true)
	assert_almost_eq(on.rate_target_b, Vector3(0.0, 0.0, -spec.rate_max_rad().z), Vector3.ONE * EPS)


func test_left_stick_translates_without_turning() -> void:
	for assist_on: bool in [false, true]:
		var right: FlightOutput = _run(_strafe(1.0, 0.0), assist_on)
		assert_almost_eq(right.force_b, Vector3(spec.rcs_force_max.x, 0.0, 0.0), Vector3.ONE * SUM_TOL, "sway right = +x " + _mode(assist_on))
		assert_eq(right.torque_b, Vector3.ZERO, "nose does not turn " + _mode(assist_on))
		var up: FlightOutput = _run(_strafe(0.0, 1.0), assist_on)
		assert_almost_eq(up.force_b, Vector3(0.0, spec.rcs_force_max.y, 0.0), Vector3.ONE * SUM_TOL, "heave up = +y " + _mode(assist_on))
		assert_eq(up.torque_b, Vector3.ZERO, _mode(assist_on))
		var diagonal: FlightOutput = _run(_strafe(0.5, -0.5), assist_on)
		assert_almost_eq(diagonal.force_b, Vector3(0.5 * spec.rcs_force_max.x, -0.5 * spec.rcs_force_max.y, 0.0), Vector3.ONE * SUM_TOL, _mode(assist_on))
		assert_eq(diagonal.pod_force_b, Vector3.ZERO, "pods stay cold " + _mode(assist_on))
		assert_eq(diagonal.rcs_force_b.z, 0.0, "no axial RCS " + _mode(assist_on))


func test_release_everything_keeps_velocity_and_only_assist_stops_the_spin() -> void:
	var w := Vector3(0.3, 1.0, -0.2)
	var off: FlightOutput = model.compute(_cmd(), Vector3(10.0, -5.0, -80.0), w, Vector3.ZERO, false, DT)
	assert_eq(off.force_b, Vector3.ZERO, "velocity unchanged")
	assert_eq(off.torque_b, Vector3.ZERO, "spin unchanged")
	assert_eq(off.mass_flow_kg_s, 0.0)
	var on: FlightOutput = model.compute(_cmd(), Vector3(10.0, -5.0, -80.0), w, Vector3.ZERO, true, DT)
	assert_eq(on.force_b, Vector3.ZERO, "velocity unchanged")
	var expected: Vector3 = (-(spec.inertia * (spec.assist_gain_k * w))).clamp(-spec.rcs_torque_max, spec.rcs_torque_max)
	assert_almost_eq(on.torque_b, expected, Vector3.ONE * SUM_TOL, "rate controller nulls the spin within RCS authority")
	assert_lt(on.torque_b.x, 0.0)
	assert_lt(on.torque_b.y, 0.0)
	assert_gt(on.torque_b.z, 0.0)
	# AC5e: a 60 deg/s yaw spin is countered with everything RCS has.
	var spin: FlightOutput = model.compute(_cmd(), Vector3.ZERO, Vector3(0.0, 60.0 * DEG_PER_S, 0.0), Vector3.ZERO, true, DT)
	assert_almost_eq(spin.torque_b, Vector3(0.0, -spec.rcs_torque_max.y, 0.0), Vector3.ONE * SUM_TOL)


func test_x_held_brakes_to_an_all_stop_in_both_modes() -> void:
	var v := Vector3(10.0, -5.0, -80.0)
	var w := Vector3(0.3, 1.0, -0.2)
	var cmd: FlightCommand = _cmd()
	cmd.brake = true
	var a_des: Vector3 = -spec.brake_gain_k * v
	var expected_rcs: Vector3 = (spec.mass * Vector3(a_des.x, a_des.y, 0.0)).clamp(-spec.rcs_force_max, spec.rcs_force_max)
	var expected_torque: Vector3 = (-(spec.inertia * (spec.assist_gain_k * w))).clamp(-spec.rcs_torque_max, spec.rcs_torque_max)
	var stick: FlightCommand = _rot(1.0, -1.0, 0.5)
	stick.brake = true
	for assist_on: bool in [false, true]:
		var out: FlightOutput = model.compute(cmd, v, w, Vector3.ZERO, assist_on, DT)
		assert_true(out.braking, _mode(assist_on))
		assert_eq(out.main_levels[0], out.main_levels[2], "mains symmetric across sides " + _mode(assist_on))
		assert_eq(out.retro_levels[0], out.retro_levels[2], "retros symmetric across sides " + _mode(assist_on))
		assert_eq(out.group_levels[ThrusterLayout.Group.R_RETRO], out.group_levels[ThrusterLayout.Group.L_RETRO], _mode(assist_on))
		assert_eq(out.pod_torque_b, Vector3.ZERO, "symmetric sides => zero pod torque " + _mode(assist_on))
		assert_almost_eq(out.rcs_force_b, expected_rcs, Vector3.ONE * SUM_TOL, "RCS sway/heave against v " + _mode(assist_on))
		assert_lt(out.force_b.x, 0.0, _mode(assist_on))
		assert_gt(out.force_b.y, 0.0, _mode(assist_on))
		assert_gt(out.force_b.z, 0.0, "retros against forward velocity " + _mode(assist_on))
		assert_eq(out.group_levels[ThrusterLayout.Group.R_MAIN], 0.0, "mains cold while moving forward " + _mode(assist_on))
		assert_eq(out.pod_yaw_cmd, 0.0, "no pod yaw while braking " + _mode(assist_on))
		# Rotation: all stop as well, in both modes.
		assert_eq(out.rate_target_b, Vector3.ZERO, "rate target zero " + _mode(assist_on))
		assert_almost_eq(out.torque_b, expected_torque, Vector3.ONE * SUM_TOL, "the spin is nulled within RCS authority " + _mode(assist_on))
		assert_eq(out.trim, 0.0, _mode(assist_on))
		assert_false(out.facing, "no target, no facing " + _mode(assist_on))
		# Sticks and D-pad are ignored while braking: same torque, same symmetric levels, nothing trimmed.
		var with_stick: FlightOutput = model.compute(stick, v, w, Vector3.ZERO, assist_on, DT)
		assert_eq(with_stick.torque_b, out.torque_b, "rotation demand ignored " + _mode(assist_on))
		assert_eq(with_stick.group_levels, out.group_levels, "no trim " + _mode(assist_on))
		assert_eq(with_stick.rate_target_b, Vector3.ZERO, _mode(assist_on))
		var still: FlightOutput = model.compute(stick, v, Vector3.ZERO, Vector3.ZERO, assist_on, DT)
		assert_eq(still.rcs_torque_b, Vector3.ZERO, "not rotating: RCS torque stays quiet " + _mode(assist_on))
	# AC5e-style: a 60 deg/s spin under the brake gets everything RCS has, assist off too.
	var spin: FlightOutput = model.compute(cmd, Vector3.ZERO, Vector3(0.0, 60.0 * DEG_PER_S, 0.0), Vector3.ZERO, false, DT)
	assert_almost_eq(spin.torque_b, Vector3(0.0, -spec.rcs_torque_max.y, 0.0), Vector3.ONE * SUM_TOL)


func test_brake_with_a_target_turns_the_nose_onto_it_without_roll() -> void:
	var cmd: FlightCommand = _cmd()
	cmd.brake = true
	for assist_on: bool in [false, true]:
		cmd.face_dir_b = Vector3(800.0, 0.0, 0.0)  # 90 deg right of the nose
		var right: FlightOutput = _run(cmd, assist_on)
		assert_true(right.facing, _mode(assist_on))
		assert_almost_eq(right.face_error_rad, PI / 2.0, EPS, _mode(assist_on))
		assert_almost_eq(right.rate_target_b, model.assist.face_rate_target(cmd.face_dir_b), Vector3.ONE * EPS, _mode(assist_on))
		assert_almost_eq(right.rate_target_b, Vector3(0.0, -spec.rate_max_rad().y, 0.0), Vector3.ONE * EPS, "yaw right (-y) at rate_max " + _mode(assist_on))
		assert_almost_eq(right.torque_b, Vector3(0.0, -spec.rcs_torque_max.y, 0.0), Vector3.ONE * SUM_TOL, "full RCS yaw right from rest " + _mode(assist_on))
		assert_eq(right.force_b, Vector3.ZERO, "at rest the brake has nothing to null " + _mode(assist_on))
		cmd.face_dir_b = Vector3(0.0, 30.0, -30.0)  # 45 deg above the nose
		var up: FlightOutput = _run(cmd, assist_on)
		assert_gt(up.rate_target_b.x, 0.0, "pitch up (+x) " + _mode(assist_on))
		assert_almost_eq(up.rate_target_b.y, 0.0, EPS, _mode(assist_on))
		assert_gt(up.torque_b.x, 0.0, _mode(assist_on))
		# Facing has no roll requirement: the roll target is zero, so a roll rate is nulled on the way.
		var rolling: FlightOutput = model.compute(cmd, Vector3.ZERO, Vector3(0.0, 0.0, 0.5), Vector3.ZERO, assist_on, DT)
		assert_eq(rolling.rate_target_b.z, 0.0, _mode(assist_on))
		assert_lt(rolling.torque_b.z, 0.0, "roll rate nulled " + _mode(assist_on))
		cmd.face_dir_b = Vector3(0.0, 0.0, -1.0)
		var on_target: FlightOutput = _run(cmd, assist_on)
		assert_eq(on_target.torque_b, Vector3.ZERO, "on target and still: quiet " + _mode(assist_on))
		assert_eq(on_target.face_error_rad, 0.0, _mode(assist_on))
	# Without the brake the direction is ignored: the pilot flies.
	var free: FlightCommand = _cmd()
	free.face_dir_b = Vector3(1.0, 0.0, 0.0)
	for assist_on: bool in [false, true]:
		var out: FlightOutput = _run(free, assist_on)
		assert_false(out.facing, _mode(assist_on))
		assert_eq(out.rate_target_b, Vector3.ZERO, _mode(assist_on))
		assert_eq(out.torque_b, Vector3.ZERO, _mode(assist_on))
