extends GutTest
## A ship goes through a jumpgate with its jump axis on the gate's (Q14, `GateFacing`): the nose, or the tail for a hull listed
## under `jump_facing.reverse`, within 5 degrees of the axis at the plane. The run-in holds that axis on the gate's whatever it
## burns (`GateAutopilot.follow_axis`) and runs in no faster than lets it finish turning before the plane.

const AXIS := Vector3(0.0, 0.0, -1.0)  # World: the way the run-in flies in these cases


func after_each() -> void:
	CapitalData.reload()


func _capability(rate: float = 1.0) -> ShipCapability:
	var c := ShipCapability.new()
	c.a_main = 30.0
	c.a_retro = 15.0
	c.a_rcs = Vector2(15.0, 15.0)
	c.rate_max_rad = Vector3(rate, rate, rate)
	return c


func test_the_vorlons_go_through_tail_first_and_every_other_hull_nose_first() -> void:
	for id: StringName in [&"vorlon_destroyer", &"vorlon_heavy_cruiser", &"vorlon_fighter"]:
		assert_true(CapitalData.jump_reverse(id), "%s goes tail first" % id)
	for id: StringName in [&"starfury_aurora", &"ea_omega", &"saturn_8_tanker", &""]:
		assert_false(CapitalData.jump_reverse(id), "%s goes nose first" % id)


func test_the_jump_axis_is_the_nose_or_for_a_reverse_hull_the_tail() -> void:
	var ship := Node3D.new()
	add_child_autofree(ship)
	ship.global_basis = Basis.looking_at(Vector3(1.0, 0.0, 0.0))
	assert_almost_eq(GateFacing.jump_axis(ship), Vector3(1.0, 0.0, 0.0), Vector3.ONE * 1e-5, "a body without a hull: the nose")
	assert_eq(GateFacing.nose_for(AXIS, false), AXIS)
	assert_eq(GateFacing.nose_for(AXIS, true), -AXIS, "tail first: the nose points back along the axis")


func test_turning_takes_longer_the_farther_and_the_slower_the_turn() -> void:
	var quick: ShipCapability = _capability(1.0)
	var slow: ShipCapability = _capability(0.1)
	assert_eq(GateFacing.turn_s(deg_to_rad(2.0), quick), 0.0, "already within the aligned margin")
	assert_gt(GateFacing.turn_s(deg_to_rad(90.0), quick), GateFacing.turn_s(deg_to_rad(20.0), quick))
	assert_gt(GateFacing.turn_s(deg_to_rad(90.0), slow), 9.0 * GateFacing.turn_s(deg_to_rad(90.0), quick) * 0.5)
	assert_gt(GateFacing.turn_s(PI, slow), PI / 0.1, "at least the rate-limited turn")


func test_the_run_in_is_slowed_until_the_turn_is_done() -> void:
	var c: ShipCapability = _capability(0.2)
	assert_eq(GateFacing.run_in_cap_mps(800.0, deg_to_rad(1.0), c), INF, "aligned: no cap")
	var turning: float = GateFacing.run_in_cap_mps(800.0, deg_to_rad(60.0), c)
	assert_lte(turning * GateFacing.turn_s(deg_to_rad(60.0), c), 800.0 - GateFacing.HOLD_SHORT_M + 1e-3,
			"the turn is done before the hold point")
	assert_eq(GateFacing.run_in_cap_mps(GateFacing.HOLD_SHORT_M, deg_to_rad(60.0), c), 0.0, "unaligned at the hold point: it stops")


# The run-in brakes from 300 to 100 m/s along the axis with the nose on it: the nose stays on the axis (retros), never turned
# round onto the velocity error as a flip and burn would.
func test_the_run_in_holds_the_nose_on_the_axis_while_it_brakes() -> void:
	var c: ShipCapability = _capability()
	var basis := Basis.looking_at(AXIS)
	var cmd: FlightCommand = GateAutopilot.follow_axis(Vector3.ZERO, AXIS * 300.0, basis, Vector3(0.0, 0.0, -2000.0), AXIS,
			Vector3.ZERO, 100.0, c)
	assert_almost_eq(cmd.rot, Vector3.ZERO, Vector3.ONE * 1e-4, "no turn: the nose is on the axis")
	assert_gt(cmd.retro_left, 0.0, "it brakes on its retros")
	assert_eq(cmd.main_left, 0.0)


func test_the_run_in_slides_onto_the_axis_on_its_rcs() -> void:
	var c: ShipCapability = _capability()
	var basis := Basis.looking_at(AXIS)
	var cmd: FlightCommand = GateAutopilot.follow_axis(Vector3(200.0, 0.0, 0.0), AXIS * 100.0, basis, Vector3(0.0, 0.0, -2000.0),
			AXIS, Vector3.ZERO, 100.0, c)
	assert_almost_eq(cmd.rot, Vector3.ZERO, Vector3.ONE * 1e-4, "the nose stays on the axis")
	assert_lt(cmd.strafe.x, 0.0, "it strafes back toward the axis")


func test_the_pull_onto_the_axis_is_no_faster_than_the_rcs_can_brake() -> void:
	var fighter: ShipCapability = _capability()
	var tanker: ShipCapability = _capability(0.02)
	tanker.a_rcs = Vector2(0.2, 0.2)
	var lateral := Vector3(664.0, 0.0, 0.0)
	assert_almost_eq(GateFacing.lateral_pull(lateral, fighter).length(), GateAutopilot.MAX_LATERAL_MPS, 1e-3,
			"strong RCS: the proportional pull, capped")
	var slow: float = GateFacing.lateral_pull(lateral, tanker).length()
	assert_almost_eq(slow, sqrt(2.0 * 0.2 * 664.0) * StoppingDistance.PLAN_MARGIN, 1e-3, "weak RCS: what it can brake")
	assert_lte(slow * slow / (2.0 * 0.2), lateral.length(), "it stops before the axis")
	assert_lt(GateFacing.lateral_pull(lateral, tanker).x, 0.0, "toward the axis")


func test_the_run_in_slows_until_the_rcs_can_bring_the_ship_onto_its_lane() -> void:
	var light: ShipCapability = _capability()
	light.a_rcs = Vector2(1.0, 1.0)
	assert_eq(GateFacing.onto_lane_cap_mps(3000.0, GateFacing.ON_LANE_M, light), INF, "on its lane: no cap")
	var far: float = GateFacing.onto_lane_cap_mps(3400.0, 650.0, light)
	assert_almost_eq(far, 3400.0 * StoppingDistance.PLAN_MARGIN / sqrt(2.0 * 600.0), 1e-3, "650 m off on 1 m/s^2 of RCS")
	assert_lt(far, 100.0, "well under the run-in's 250 m/s")
	assert_gt(GateFacing.onto_lane_cap_mps(3400.0, 200.0, light), far, "nearer the lane: faster")
	assert_lt(GateFacing.onto_lane_cap_mps(3400.0, 650.0, _capability(0.02)), INF, "every hull")
	assert_gt(GateFacing.onto_lane_cap_mps(3400.0, 650.0, _capability()), far, "stronger RCS: faster")


func test_the_time_to_the_plane_counts_the_mains_up_to_the_run_in_speed() -> void:
	assert_almost_eq(GateFacing.eta_s(600.0, 120.0, 250.0, 0.0), 5.0, 1e-4, "no mains: at its speed")
	assert_almost_eq(GateFacing.eta_s(600.0, 0.0, 250.0, 30.0), sqrt(2.0 * 600.0 / 30.0), 1e-4, "from rest, on its mains")
	assert_almost_eq(GateFacing.eta_s(1000.0, 250.0, 250.0, 30.0), 4.0, 1e-4, "at the run-in speed already")
	assert_almost_eq(GateFacing.eta_s(2000.0, 0.0, 100.0, 10.0), 10.0 + 1500.0 / 100.0, 1e-4, "up to the run-in speed, then on")
	assert_eq(GateFacing.eta_s(600.0, -5.0, 250.0, 0.0), INF, "opening the range with no mains: never")


func test_a_reverse_hull_runs_in_tail_first() -> void:
	var c: ShipCapability = _capability()
	var tail_first := Basis.looking_at(-AXIS)
	var cmd: FlightCommand = GateAutopilot.follow_axis(Vector3.ZERO, AXIS * 100.0, tail_first, Vector3(0.0, 0.0, -2000.0),
			AXIS, Vector3.ZERO, 200.0, c, true)
	assert_almost_eq(cmd.rot, Vector3.ZERO, Vector3.ONE * 1e-4, "its tail on the axis already: no turn")
	assert_gt(cmd.retro_left, 0.0, "it speeds up along the axis on its retros, tail first")
	var nose_first: FlightCommand = GateAutopilot.follow_axis(Vector3.ZERO, AXIS * 100.0, Basis.looking_at(AXIS),
			Vector3(0.0, 0.0, -2000.0), AXIS, Vector3.ZERO, 200.0, c, true)
	assert_gt(nose_first.rot.length(), 0.5, "nose first, it turns round")


func test_the_final_run_needs_the_jump_axis_within_five_degrees() -> void:
	assert_eq(GateAutopilot.FINAL_RUN_DEG, GateFacing.JUMP_FACING_DEG)
	var departure := Vector3(0.0, 0.0, -2000.0)
	var at := Vector3(0.0, 0.0, -1000.0)
	var v := Vector3(0.0, 0.0, 200.0)
	assert_true(GateAutopilot.on_final_run(at, v, Vector3.BACK.rotated(Vector3.UP, deg_to_rad(4.0)), 0.0, departure, Vector3.BACK))
	assert_false(GateAutopilot.on_final_run(at, v, Vector3.BACK.rotated(Vector3.UP, deg_to_rad(6.0)), 0.0, departure, Vector3.BACK))


## Every hull in the catalog, capitals too, flown from a run-in's start with its jump axis 15, 90 or 180 degrees off the gate's:
## at the run-in's speed cap (`GateFacing.run_in_cap_mps`) and turning at its own rate, it crosses the plane within
## `JUMP_FACING_DEG` and never stalls short of it. One dimension along the axis plus the turn, at the hull's weakest thrust. It
## starts no faster than the cap there (the line-up's job is to bring it in at a speed the run-in can take).
const START_M: float = 600.0
const START_MPS: float = 60.0
const MODEL_STEP_S: float = 0.1
const MODEL_LIMIT_S: float = 3000.0


func test_every_hull_in_the_catalog_turns_its_jump_axis_onto_the_gate_before_the_plane() -> void:
	var hulls: int = 0
	for type: StringName in ShipCatalog.types():
		var capability: ShipCapability = _hull_capability(type)
		if capability == null:
			continue
		hulls += 1
		var line: String = String(type)
		for start_deg: float in [15.0, 90.0, 180.0]:
			var run: Vector2 = _model_run_in(capability, deg_to_rad(start_deg))
			line += "  from %.0f: %.2f deg in %.0f s" % [start_deg, run.y, run.x]
			assert_gte(run.y, 0.0, "%s from %.0f degrees: reaches the plane (in %.0f s)" % [type, start_deg, run.x])
			assert_lte(run.y, GateFacing.JUMP_FACING_DEG, "%s from %.0f degrees: %.2f degrees at the plane" % [type, start_deg, run.y])
		gut.p(line)
	assert_eq(hulls, ShipCatalog.types().size(), "every hull's thrust and turn rates read")


func test_a_helm_burns_off_a_drift_its_side_thrusters_cannot() -> void:
	var nova: ShipCapability = _capability(0.35)
	nova.a_main = 2.0
	nova.a_rcs = Vector2(0.1, 0.1)
	var wanted: Vector3 = AXIS * 40.0
	assert_eq(GateFacing.helm_heading(AXIS, wanted, wanted + Vector3(2.0, 0.0, 0.0), nova), AXIS, "its side thrusters have that")
	assert_eq(GateFacing.helm_heading(AXIS, wanted, Vector3.ZERO, nova), AXIS, "speeding up along the axis needs no turn")
	var turned: Vector3 = GateFacing.helm_heading(AXIS, wanted, wanted + Vector3(15.0, 0.0, 0.0), nova)
	assert_almost_eq(turned, Vector3.LEFT, Vector3.ONE * 1e-5, "the bow against the drift")
	assert_eq(GateFacing.helm_heading(AXIS, wanted, wanted + Vector3(15.0, 0.0, 0.0), _capability()), AXIS, "a nimble hull slides")


func test_a_helm_slows_for_the_turn_onto_the_axis() -> void:
	var nova: ShipCapability = _capability(0.35)
	assert_eq(GateFacing.turn_in_mps(500.0, 40.0, null), INF)
	assert_lt(GateFacing.turn_in_mps(700.0, 40.0, nova), GateFacing.turn_in_mps(2000.0, 40.0, nova))
	assert_eq(GateFacing.turn_in_mps(0.0, 40.0, nova), GateFacing.CREEP_MPS, "it never stops short")


# A hull's capability as it flies: a ship's from its spec and thruster layout, a capital's from its flight spec.
func _hull_capability(type: StringName) -> ShipCapability:
	var spec: ShipSpec = ShipCatalog.spec_for(type)
	var file := FileAccess.open(spec.hardpoints_path(), FileAccess.READ) if spec != null else null
	var hardpoints: Variant = JSON.parse_string(file.get_as_text()) if file != null else null
	if not (hardpoints is Dictionary):
		fail_test("%s: no hardpoints (run scripts/gen_assets.sh)" % type)
		return null
	if ShipCatalog.entry_text(type, "role") == "capital":
		var layout: ThrusterLayout = CapitalPropulsion.layout(hardpoints)
		return ShipCapability.from_spec(CapitalPropulsion.flight_spec(spec, CapitalPropulsion.main_count(layout)), layout)
	return ShipCapability.from_spec(spec, ThrusterLayout.from_dict(hardpoints, Vector3.ZERO))


# Flies the run-in's plan in one dimension: [seconds to the plane, degrees off at the plane] (-1 degrees if it never got there).
func _model_run_in(capability: ShipCapability, angle_rad: float) -> Vector2:
	var rate: float = minf(capability.rate_max_rad.x, capability.rate_max_rad.y)
	var weakest: float = minf(minf(capability.a_main, capability.a_retro), minf(capability.a_rcs.x, capability.a_rcs.y))
	var to_plane: float = START_M
	var angle: float = angle_rad
	var speed: float = minf(START_MPS, GateFacing.run_in_cap_mps(to_plane, angle, capability))
	var t: float = 0.0
	while t < MODEL_LIMIT_S:
		var wanted: float = minf(Jumpgate.AI_RUN_IN_MPS, GateFacing.run_in_cap_mps(to_plane, angle, capability))
		speed += clampf((wanted - speed) / PilotSteering.HORIZON_S, -weakest, weakest) * MODEL_STEP_S
		angle = maxf(angle - minf(rate, PilotSteering.K_FACE * angle) * MODEL_STEP_S, 0.0)
		to_plane -= speed * MODEL_STEP_S
		t += MODEL_STEP_S
		if to_plane <= 0.0:
			return Vector2(t, rad_to_deg(angle))
	return Vector2(t, -1.0)
