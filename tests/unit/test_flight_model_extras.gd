extends FlightModelCase
## FlightModel beyond the §5.2 table: its listed extras, the pure-model simulations of the yaw and attitude shapes, and
## the invariant that turning never pushes the ship.

# --- Extras the first plan listed ----------------------------------------------------------------------------------


func test_pod_torque_has_no_pitch_or_roll_for_random_demands() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0x5a7f
	for trial: int in 60:
		var cmd: FlightCommand = _random_cmd(rng)
		var w := Vector3(rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0))
		var assist_on: bool = trial % 2 == 0
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, w, Vector3.ZERO, assist_on, DT)
		assert_lt(absf(out.pod_torque_b.x), EPS, "no pitch from pods, trial %d" % trial)
		assert_lt(absf(out.pod_torque_b.z), EPS, "no roll from pods, trial %d" % trial)
		assert_eq(out.torque_b.x, out.rcs_torque_b.x, "pitch is RCS only, trial %d" % trial)
		assert_eq(out.torque_b.z, out.rcs_torque_b.z, "roll is RCS only, trial %d" % trial)


func test_trim_lam_equals_the_closed_form_for_rt_at_the_steady_rate() -> void:
	var cmd: FlightCommand = _triggers(0.0, 1.0)
	for _tick: int in 180:
		model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, true, DT)
	var rate := Vector3(0.0, spec.pod_yaw_gain * spec.rate_max_rad().y, 0.0)
	var out: FlightOutput = model.compute(cmd, Vector3.ZERO, rate, Vector3.ZERO, true, DT)
	# tau_des = 0, residual = -tau_pods, overflow = rcs_max - tau_pods, lam = 1 - overflow / tau_pods.
	var lam: float = 1.0 - (rt_torque - spec.rcs_torque_max.y) / rt_torque
	assert_almost_eq(1.0 - out.trim, lam, 1e-5)
	assert_almost_eq(out.group_levels[ThrusterLayout.Group.R_MAIN] * rt_torque, spec.rcs_torque_max.y, SUM_TOL, "trimmed pod torque equals RCS authority")
	assert_almost_eq(out.pod_torque_b.y + out.rcs_torque_b.y, 0.0, SUM_TOL)


# Engines at the stern of a long hull turn it so weakly that shutting a side down buys nothing: they burn on through a turn.
func test_a_turn_leaves_the_engines_burning_where_they_barely_turn_the_ship() -> void:
	var big: ShipSpec = load("res://assets/ships/ea_omega.tres") as ShipSpec
	var engines: Array = []
	for x: float in [49.3, -49.3]:
		engines.append({"name": "engine_%d" % engines.size(), "position": [x, 0.0, 888.0]})
	var hull := FlightModel.new(big, CapitalPropulsion.layout({"engines": engines}))
	var cmd: FlightCommand = _triggers(1.0, 1.0)
	for yaw: float in [1.0, 0.2, -1.0, 0.0]:
		cmd.rot = Vector3(0.0, yaw, 0.0)
		for turning: float in [0.3, 0.0, -0.3]:
			var out: FlightOutput = hull.compute(cmd, Vector3.ZERO, Vector3(0.0, turning, 0.0), Vector3.ZERO, true, DT)
			assert_eq(out.group_levels.slice(0, 2), PackedFloat64Array([1.0, 1.0]), "both sides at full, yaw %.1f at %.1f rad/s" % [yaw, turning])
			assert_eq(out.trim, 0.0)
	assert_gt(_run(_with_yaw(_triggers(1.0, 1.0), 1.0), true).trim, 0.0, "a Starfury's pods still turn it")


static func _with_yaw(cmd: FlightCommand, yaw: float) -> FlightCommand:
	cmd.rot.y = yaw
	return cmd


func test_assist_at_the_target_rate_with_equal_triggers_gives_zero_rcs_torque() -> void:
	var cmd: FlightCommand = _triggers(0.7, 0.7)
	cmd.rot = Vector3(0.3, -0.2, 0.6)
	var probe: FlightOutput = _run(cmd, true)
	var out: FlightOutput = model.compute(cmd, Vector3.ZERO, probe.rate_target_b, Vector3.ZERO, true, DT)
	assert_eq(out.rcs_torque_b, Vector3.ZERO)
	assert_eq(out.torque_b, Vector3.ZERO)
	assert_eq(out.trim, 0.0)
	assert_almost_eq(out.force_b, Vector3(0.0, 0.0, -0.7 * 4.0 * main_t), Vector3.ONE * SUM_TOL)


func test_assist_never_raises_a_level_above_the_pilot() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xf1a9
	for trial: int in 80:
		var cmd: FlightCommand = _random_cmd(rng)
		cmd.brake = false
		var w := Vector3(rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0), rng.randf_range(-2.0, 2.0))
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, w, Vector3.ZERO, true, DT)
		_assert_levels_within_pilot(out, cmd, "trial %d" % trial)
		assert_between(out.trim, 0.0, 1.0, "trial %d" % trial)
		assert_eq(out.rcs_torque_b.clamp(-spec.rcs_torque_max, spec.rcs_torque_max), out.rcs_torque_b, "RCS within authority, trial %d" % trial)


func test_assist_off_ignores_the_pod_yaw_command() -> void:
	var cmd: FlightCommand = _triggers(0.0, 1.0)
	for _tick: int in 60:
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, false, DT)
		assert_eq(out.pod_yaw_cmd, 0.0)
		assert_eq(out.rate_target_b, Vector3.ZERO)
		assert_eq(out.rcs_torque_b, Vector3.ZERO)
		assert_almost_eq(out.torque_b.y, rt_torque, SUM_TOL)
	assert_eq(model.assist.pod_yaw_smoothed, 0.0, "the smoothing state does not even advance")


func test_brake_with_forward_velocity_uses_retros_only_and_never_exceeds_retro_total() -> void:
	var cmd: FlightCommand = _cmd()
	cmd.brake = true
	var fast: FlightOutput = model.compute(cmd, Vector3(0.0, 0.0, -80.0), Vector3.ZERO, Vector3.ZERO, false, DT)
	assert_eq(fast.group_levels, PackedFloat64Array([0.0, 0.0, 1.0, 1.0]), "retros saturate, mains cold")
	assert_almost_eq(fast.force_b, Vector3(0.0, 0.0, model.retro_total()), Vector3.ONE * SUM_TOL)
	assert_lte(fast.force_b.z, model.retro_total() + SUM_TOL)
	var slow: FlightOutput = model.compute(cmd, Vector3(0.0, 0.0, -1.0), Vector3.ZERO, Vector3.ZERO, true, DT)
	var wanted: float = spec.mass * spec.brake_gain_k * 1.0
	assert_almost_eq(slow.force_b, Vector3(0.0, 0.0, wanted), Vector3.ONE * SUM_TOL, "P brake below saturation")
	assert_almost_eq(slow.group_levels[ThrusterLayout.Group.R_RETRO], wanted / model.retro_total(), EPS)
	assert_eq(slow.group_levels[ThrusterLayout.Group.R_MAIN], 0.0)
	var backwards: FlightOutput = model.compute(cmd, Vector3(0.0, 0.0, 20.0), Vector3.ZERO, Vector3.ZERO, false, DT)
	assert_eq(backwards.group_levels, PackedFloat64Array([1.0, 1.0, 0.0, 0.0]), "moving aft: mains saturate")
	assert_almost_eq(backwards.force_b, Vector3(0.0, 0.0, -model.main_total()), Vector3.ONE * SUM_TOL)


func test_brake_feed_forward_from_the_environment_acceleration() -> void:
	var cmd: FlightCommand = _cmd()
	cmd.brake = true
	for assist_on: bool in [false, true]:
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3(0.0, 0.0, -1.0), assist_on, DT)
		assert_almost_eq(out.force_b, Vector3(0.0, 0.0, spec.mass), Vector3.ONE * SUM_TOL, "+mass N on z " + _mode(assist_on))
		assert_eq(out.pod_torque_b, Vector3.ZERO, _mode(assist_on))
	var sideways: FlightOutput = model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3(1.0, 0.0, 0.0), false, DT)
	assert_almost_eq(sideways.force_b, Vector3(-spec.mass, 0.0, 0.0), Vector3.ONE * SUM_TOL, "RCS holds against a side pull")
	var strong: FlightOutput = model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3(0.0, 20.0, 0.0), false, DT)
	assert_almost_eq(strong.force_b, Vector3(0.0, -spec.rcs_force_max.y, 0.0), Vector3.ONE * SUM_TOL, "clamped to RCS authority")


func test_brake_ignores_triggers_bumpers_and_the_left_stick() -> void:
	var cmd: FlightCommand = _triggers(1.0, 0.3)
	cmd.retro_left = 1.0
	cmd.strafe = Vector2(1.0, -1.0)
	cmd.brake = true
	for assist_on: bool in [false, true]:
		var out: FlightOutput = model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, assist_on, DT)
		assert_eq(out.force_b, Vector3.ZERO, "at rest: nothing fires " + _mode(assist_on))
		assert_eq(out.torque_b, Vector3.ZERO, _mode(assist_on))
		assert_eq(out.group_levels, PackedFloat64Array([0.0, 0.0, 0.0, 0.0]), _mode(assist_on))
		assert_eq(out.pod_yaw_cmd, 0.0, _mode(assist_on))
		assert_eq(out.rate_target_b, Vector3.ZERO, _mode(assist_on))


func test_mass_flow_is_total_thrust_over_exhaust_velocity() -> void:
	var cmd: FlightCommand = _triggers(0.5, 0.5)
	cmd.strafe = Vector2(1.0, 0.0)
	var out: FlightOutput = _run(cmd, false)
	assert_almost_eq(out.mass_flow_kg_s, (4.0 * 0.5 * main_t + spec.rcs_force_max.x) / spec.exhaust_velocity, EPS)
	var retro: FlightOutput = _run(_bumpers(1.0, 1.0), true)
	assert_almost_eq(retro.mass_flow_kg_s, 4.0 * retro_t / spec.exhaust_velocity, EPS)
	assert_eq(_run(_cmd(), true).mass_flow_kg_s, 0.0)


func test_nozzle_forces_are_the_physics_behind_the_totals() -> void:
	var cmd: FlightCommand = _triggers(0.3, 0.8)
	cmd.retro_left = 0.5
	cmd.retro_right = 1.0
	cmd.strafe = Vector2(0.2, 0.0)
	var out: FlightOutput = _run(cmd, false)
	assert_eq(out.nozzle_forces.size(), layout.nozzle_count())
	var pilot_levels: PackedFloat64Array = [cmd.main_right, cmd.main_left, cmd.retro_right, cmd.retro_left]
	var force_sum := Vector3.ZERO
	var torque_sum := Vector3.ZERO
	for i: int in out.nozzle_forces.size():
		var entry: Dictionary = out.nozzle_forces[i]
		var group: int = entry["group"]
		assert_eq(entry["name"], layout.nozzle_names[i])
		assert_eq(group, layout.nozzle_groups[i])
		assert_eq(entry["position"], layout.nozzle_positions[i], "forces are applied at the nozzle, not the CoM")
		assert_eq(entry["level"], pilot_levels[group])
		var thrust: float = main_t if ThrusterLayout.is_main_group(group) else retro_t
		var force: Vector3 = entry["force"]
		assert_almost_eq(force, -layout.nozzle_exhausts[i] * (pilot_levels[group] * thrust), Vector3.ONE * SUM_TOL, layout.nozzle_names[i])
		force_sum += force
		torque_sum += layout.nozzle_arms[i].cross(force)
	assert_almost_eq(out.pod_force_b, force_sum, Vector3.ONE * SUM_TOL)
	assert_almost_eq(out.pod_torque_b, torque_sum, Vector3.ONE * SUM_TOL, "Σ r_i × F_i")
	assert_almost_eq(out.force_b, out.pod_force_b + out.rcs_force_b, Vector3.ONE * SUM_TOL)
	assert_almost_eq(out.torque_b, out.pod_torque_b + out.rcs_torque_b, Vector3.ONE * SUM_TOL)


func test_reset_assist_clears_the_pod_yaw_state() -> void:
	var cmd: FlightCommand = _triggers(0.0, 1.0)
	for _tick: int in 60:
		model.compute(cmd, Vector3.ZERO, Vector3.ZERO, Vector3.ZERO, true, DT)
	assert_lt(model.assist.pod_yaw_smoothed, -0.5)
	model.reset_assist()
	assert_eq(model.assist.pod_yaw_smoothed, 0.0)
	var out: FlightOutput = _run(_triggers(0.5, 0.5), true)
	assert_eq(out.pod_yaw_cmd, 0.0)
	assert_eq(out.rate_target_b, Vector3.ZERO)


func test_rcs_levels_report_the_fraction_of_authority() -> void:
	var cmd: FlightCommand = _strafe(0.5, -0.25)
	cmd.rot = Vector3(0.5, 0.25, -1.0)
	var out: FlightOutput = _run(cmd, false)
	assert_almost_eq(out.rcs_force_level, Vector3(0.5, -0.25, 0.0), Vector3.ONE * EPS)
	assert_almost_eq(out.rcs_torque_level, Vector3(0.5, -0.25, 1.0), Vector3.ONE * EPS, "rot × AXIS_SIGN")
	assert_false(out.assist_on)
	assert_false(out.braking)


# --- Pure-model simulations of the yaw shapes (Euler, yaw only; Jolt flies them elsewhere) -----------------------


func test_pod_steering_simulation_settles_and_stops() -> void:
	var rate: float = spec.pod_yaw_gain * spec.rate_max_rad().y
	var turn: Dictionary = _simulate_yaw(_triggers(0.0, 1.0), 1.5, 0.0, true)
	assert_almost_eq(turn["w"] as float, rate, 0.05 * rate, "AC5d: RT alone settles at pod_yaw_gain × rate_max.y within 1.5 s")
	assert_gt((turn["last"] as FlightOutput).trim, 0.0, "trimmed at the steady rate")
	assert_eq(turn["violations"], 0, "no nozzle level ever exceeds its trigger")
	var stop: Dictionary = _simulate_yaw(_cmd(), 1.5, turn["w"], true)
	assert_lt(absf(stop["w"] as float), 1.0 * DEG_PER_S, "the turn stops within 1.5 s of release")
	model.reset_assist()
	var mirror: Dictionary = _simulate_yaw(_triggers(1.0, 0.0), 1.5, 0.0, true)
	assert_almost_eq(mirror["w"] as float, -rate, 0.05 * rate, "LT alone mirrors it")
	model.reset_assist()
	var straight: Dictionary = _simulate_yaw(_triggers(0.95, 1.0), 2.0, 0.0, true)
	assert_lt(absf(straight["w"] as float), 1.0 * DEG_PER_S, "inside the deadzone the ship flies straight")
	assert_lt(absf(straight["heading"] as float), 2.0 * DEG_PER_S, "heading change under 2 deg over 2 s")


func test_spin_stops_with_assist_and_persists_without() -> void:
	var spin: float = 60.0 * DEG_PER_S
	var stopped: Dictionary = _simulate_yaw(_cmd(), 1.5, spin, true)
	assert_lt(absf(stopped["w"] as float), 1.0 * DEG_PER_S, "AC5e: assist on, 60 deg/s stops within 1.5 s")
	var raw: Dictionary = _simulate_yaw(_cmd(), 2.0, spin, false)
	assert_almost_eq(raw["w"] as float, spin, 0.005 * spin, "assist off: nothing damps the spin")
	var building: Dictionary = _simulate_yaw(_triggers(0.0, 1.0), 0.5, 0.0, false)
	assert_almost_eq(building["w"] as float, rt_torque / spec.inertia.y * 0.5, 0.02 * absf(building["w"] as float), "AC5b: Σ x_i · T / I_y · 0.5 s")


func test_brake_simulation_stops_a_tumble_in_both_modes() -> void:
	var w0: Vector3 = Vector3(0.6, -0.5, 0.62).normalized() * 60.0 * DEG_PER_S  # 60 deg/s about an oblique axis
	var cmd: FlightCommand = _rot(1.0, 1.0, -1.0)  # full stick and D-pad, ignored
	cmd.brake = true
	for assist_on: bool in [false, true]:
		model.reset_assist()
		var r: Dictionary = _simulate_attitude(cmd, Vector3.ZERO, w0, assist_on, 2.0)
		assert_lt((r["w"] as Vector3).length(), 0.5 * DEG_PER_S, "tumble < 0.5 deg/s within 2 s " + _mode(assist_on))
		assert_gt(r["stopped_at"] as float, 0.0, _mode(assist_on))
		gut.p("brake sim %s: tumble < 0.5 deg/s after %.2f s" % [_mode(assist_on), r["stopped_at"]])


func test_brake_simulation_faces_a_target_critically_damped() -> void:
	var cmd: FlightCommand = _cmd()
	cmd.brake = true
	# World directions to face from an identity start, plus a start spin: right, high and behind, low left.
	var cases: Array[Dictionary] = [
		{"name": "90 deg right", "dir": Vector3(1.0, 0.0, 0.0), "w0": Vector3.ZERO, "within": 3.5},
		{"name": "150 deg off, up and behind", "dir": Vector3(0.3, 0.4, 0.866), "w0": Vector3.ZERO, "within": 5.0},
		{"name": "low left, spinning away and rolling", "dir": Vector3(-0.5, -0.3, -0.81), "w0": Vector3(0.0, -0.6, 0.4), "within": 4.0},
	]
	for assist_on: bool in [false, true]:
		for c: Dictionary in cases:
			model.reset_assist()
			var r: Dictionary = _simulate_attitude(cmd, c["dir"], c["w0"], assist_on, 7.0)
			var label: String = "%s %s" % [c["name"], _mode(assist_on)]
			gut.p("face sim %s: within 2 deg after %.2f s, overshoot %.4f deg, final %.4f deg, |w| %.4f deg/s"
					% [label, r["aligned_at"], rad_to_deg(r["rebound"]), rad_to_deg(r["error"]),
					(r["w"] as Vector3).length() / DEG_PER_S])
			assert_gt(r["aligned_at"] as float, 0.0, label)
			assert_lt(r["aligned_at"] as float, c["within"] as float, "nose within 2 deg in time: " + label)
			assert_lt(r["worst_after"] as float, 2.0 * DEG_PER_S, "and it stays within 2 deg: " + label)
			assert_lt(r["rebound"] as float, 0.05 * DEG_PER_S, "critically damped, no overshoot: " + label)
			assert_lt(r["error"] as float, 0.05 * DEG_PER_S, "settles on the target: " + label)
			assert_lt((r["w"] as Vector3).length(), 0.05 * DEG_PER_S, "and stops there: " + label)
			assert_lt(absf((r["w"] as Vector3).z), 0.05 * DEG_PER_S, "no roll left over: " + label)


# --- Newtonian invariant: turning never pushes the ship ------------------------------------------------------------------


# With no throttle, no retro and no strafe demanded, every way of turning (sticks, D-pad, assist, auto-track onto a target,
# facing a target) produces torque only: the translational force is exactly zero, so the velocity cannot change. Only the
# nozzles firing (or the brake, which is nozzles firing) can change it.
func test_turning_alone_never_produces_a_net_force() -> void:
	var turns: Array[FlightCommand] = []
	var sticks := _cmd()
	sticks.rot = Vector3(1.0, -1.0, 0.7)
	turns.append(sticks)
	var tracking := _cmd()
	tracking.autotrack = true
	tracking.track_dir_b = Vector3(0.6, -0.3, 0.7)  # a target behind and to one side: the longest turn
	tracking.track_rate_b = Vector3(0.1, -0.2, 0.0)
	turns.append(tracking)
	var tracking_and_sticks := _cmd()
	tracking_and_sticks.autotrack = true
	tracking_and_sticks.track_dir_b = Vector3(-0.2, 0.9, 0.4)
	tracking_and_sticks.rot = Vector3(0.0, 0.0, 1.0)
	turns.append(tracking_and_sticks)
	var velocity_b := Vector3(40.0, -10.0, -900.0)  # a ship in fast motion: nothing in the model may react to it
	for assist_on: bool in [true, false]:
		for cmd: FlightCommand in turns:
			var out: FlightOutput = model.compute(cmd, velocity_b, Vector3.ZERO, Vector3.ZERO, assist_on, DT)
			assert_almost_eq(out.pod_force_b.length(), 0.0, SUM_TOL, "no pod thrust (assist %s)" % assist_on)
			assert_eq(out.rcs_force_b, Vector3.ZERO, "no RCS translation (assist %s)" % assist_on)
			assert_almost_eq(out.force_b.length(), 0.0, SUM_TOL, "so no net force (assist %s)" % assist_on)
