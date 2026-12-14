extends GutTest
## Civilians jump briskly (M8-T17, maintainer 2026-11-19): a run civilian leaving through the gate is flown in by the gate once it
## is in front of it, lined up on the axis and run in at the run-in's speed as far as its own mains take it, then swallowed past
## the threshold (where the hull's limits stop). A Skylark took 33 s from 3 km out to gone, slowing for the gate and off the axis.

const GateCrossingMeterRef = preload("res://tests/fixtures/gate_crossing_meter.gd")

var main: Main
var meter: Node = null  # the crossing-angle meter (`tests/fixtures/gate_crossing_meter.gd`)
## How long after the vortex opens the ship may cross, s: the vortex's open time, or for a paced follower the gate's hold.
var open_limit_s: float = VortexTiming.DEFAULT_HOLD_S


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	meter = null
	open_limit_s = VortexTiming.DEFAULT_HOLD_S


func after_each() -> void:
	if meter != null and is_instance_valid(meter):
		var crossings: Array = meter.get("crossings")
		gut.p("at the plane: %s" % [crossings])
		assert_lte(float(meter.call("worst_deg")), GateFacing.JUMP_FACING_DEG,
				"its jump axis within %.0f degrees of the gate's at the plane (Q14): %s" % [GateFacing.JUMP_FACING_DEG, crossings])
		for crossing: Dictionary in crossings:
			assert_lte(float(crossing["open_s"]), open_limit_s, "through within the vortex's open time (a paced follower: the gate's "
					+ "hold): %s" % crossing)
		meter.queue_free()
	CapitalData.reload()
	get_tree().paused = false
	ContactScan.invalidate()


func test_a_skylark_lines_up_on_the_axis_and_runs_in_briskly() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.encounters = false
	main.encounter_pools_path = "res://data/encounters/free_flight.json"
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var gate: Jumpgate = main.gates.gate()
	if main.far_props.station == null or gate == null or not main.traffic.lanes_ready():
		pending("the station or the gate is not built here")
		return
	main.combatant.damageable.invulnerable = true
	meter = GateCrossingMeterRef.attach(self, gate)
	var traffic: StationTraffic = main.traffic
	var length: float = traffic._run_length(traffic.plan.dock_in)
	var ends: float = minf(StationTraffic.RUN_END_M, length * 0.5)
	var skylark: Combatant = traffic._join_outbound(&"skylark_transport", (length - 7000.0 - ends) / maxf(length - 2.0 * ends, 1.0), {})
	assert_not_null(skylark)
	if skylark == null:
		return
	var ship: Ship = skylark.ship
	var accel: float = ShipCapability.from_spec(ship.spec, ship.get_layout()).a_main
	var departed: int = gate.departed
	var t: float = 0.0
	var from_3km: float = -1.0
	var off_axis_at_mouth: float = -1.0
	var fastest_before: float = 0.0
	var was_z: float = gate.local_of(ship.global_position).z
	while t < HANG_GUARD_S and gate.departed == departed:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		var local: Vector3 = gate.local_of(ship.global_position)
		if from_3km < 0.0 and ship.global_position.distance_to(gate.global_position) < 3000.0:
			from_3km = t
		if local.z < 0.0:
			fastest_before = maxf(fastest_before, (ship.linear_velocity - main.world.anchored_velocity()).length())
		if off_axis_at_mouth < 0.0 and was_z < 0.0 and local.z >= 0.0:
			off_axis_at_mouth = Vector2(local.x, local.y).length()
		was_z = local.z
	assert_eq(gate.departed, departed + 1, "it went through")
	assert_gt(from_3km, 0.0)
	gut.p("3 km out to gone in %.1f s, %.0f m off the axis at the mouth, %.0f m/s at most before it (mains %.2f m/s^2)" % [
			t - from_3km, off_axis_at_mouth, fastest_before, accel])
	assert_lt(off_axis_at_mouth, 200.0, "on the axis at the mouth")
	assert_lte(fastest_before, Jumpgate.AI_RUN_IN_MPS + 5.0, "no faster than the run-in before the threshold")


# The gate-flown wingman cases below guard that `_fly_in` asks `GateLineUp.lined_up_on_lane` (the join point's clause) at all:
# with only the run-in's own test there, a slow or angled wingman at the line-up's last join point circled it for the whole
# hold, as a paced follower did on Godot 4.8. The clause's bounds are the unit test's (`test_gate_departure_line_up`).

## A paced wingman is asked to cross the mouth this long after it is sent, and must be through by then plus its swallow and
## this margin.
const PACE_S: float = 6.0
const PACE_MARGIN_S: float = 2.0


func test_a_slow_angled_wingman_at_the_join_point_goes_through_on_time() -> void:
	# 140 m off its lane at the join point, 45 m/s, 16 degrees off the axis toward the lane.
	var angle: float = deg_to_rad(16.0)
	await _wingman_goes_through(Vector3(140.0, 0.0, -GateLineUp.JOIN_LAST_M - 30.0), Vector3(-sin(angle), 0.0, cos(angle)) * 45.0)


func test_a_wingman_drifting_off_its_lane_at_the_join_point_goes_through_on_time() -> void:
	# 100 m off its lane at the join point, drifting farther off at 30 m/s, slow along the axis.
	await _wingman_goes_through(Vector3(100.0, 0.0, -GateLineUp.JOIN_LAST_M + 20.0), Vector3(30.0, 0.0, 30.0))


func test_a_slow_wingman_outside_the_join_window_is_brought_in_on_time() -> void:
	# 650 m out, 120 m off its lane, 55 m/s and paced slower than the line-up speed: only the join clause can latch it, once the
	# line-up has brought it into the window.
	await _wingman_goes_through(Vector3(120.0, 0.0, -650.0), Vector3(0.0, 0.0, 55.0), 12.0)


# Unpaced ships (a civilian's departure) beside the mouth, well off their lane inside the line-up zone, crossing it fast or
# heading away from it: each goes through the mouth, never circling the join point and never across the plane beside the
# mouth, its jump axis on the gate's at the plane. Getting into line has no time limit (Q14): their times are printed only.


func test_unpaced_crossing_toward_the_lane_at_120_mps() -> void:
	await _unpaced_goes_through(Vector3(600.0, 0.0, -600.0), Vector3(-120.0, 0.0, 0.0))


func test_unpaced_heading_away_from_the_lane_at_120_mps() -> void:
	await _unpaced_goes_through(Vector3(600.0, 0.0, -600.0), Vector3(120.0, 0.0, 0.0))


func test_unpaced_crossing_at_200_mps_from_900_m_out() -> void:
	await _unpaced_goes_through(Vector3(800.0, 0.0, -900.0), Vector3(-200.0, 0.0, 0.0))


func test_unpaced_crossing_on_a_diagonal_at_180_mps() -> void:
	await _unpaced_goes_through(Vector3(500.0, 300.0, -400.0), Vector3(-150.0, -100.0, 0.0))


func test_unpaced_crossing_at_250_mps_from_1200_m_out() -> void:
	await _unpaced_goes_through(Vector3(900.0, 0.0, -1200.0), Vector3(-250.0, 0.0, 0.0))


func test_unpaced_crossing_at_200_mps_near_the_join_point() -> void:
	await _unpaced_goes_through(Vector3(400.0, 0.0, -350.0), Vector3(-200.0, 0.0, 0.0))


func test_unpaced_at_rest_700_m_off_its_lane() -> void:
	await _unpaced_goes_through(Vector3(700.0, 0.0, -500.0), Vector3.ZERO)


func test_unpaced_angled_in_from_1000_m_out() -> void:
	await _unpaced_goes_through(Vector3(1000.0, 0.0, -1000.0), Vector3(-100.0, 0.0, 100.0))


# The join clause takes a ship at the window whatever its sideways drift, as long as braking it on its RCS leaves the ship inside
# the mouth (`GateLineUp.brakes_inside_mouth`; the run-in holds its nose on the axis, Q14). This one, 180 m/s outward, would
# need 1 080 m: the line-up brakes it and brings it back first, and it goes through on the axis.
func test_unpaced_latched_at_the_window_edge_drifting_out_fast_goes_through_the_mouth() -> void:
	var local := Vector3(140.0, 0.0, -GateLineUp.JOIN_LAST_M + GateLineUp.JOIN_REACHED_M - 5.0)
	var velocity := Vector3(180.0, 0.0, 60.0)
	assert_true(GateLineUp.lined_up_on_lane(local, velocity, Vector2.ZERO), "at the window")
	await _unpaced_goes_through(local, velocity)


func test_unpaced_crossing_too_fast_for_the_mouth_at_the_join_point_goes_through() -> void:
	# 240 m/s sideways at the join point: braking it would carry the ship past the mouth's side, so the line-up flies it back.
	await _unpaced_goes_through(Vector3(140.0, 0.0, -GateLineUp.JOIN_LAST_M - 40.0), Vector3(-240.0, 0.0, 10.0))


func test_unpaced_lined_up_near_the_mouth_waits_for_the_vortex() -> void:
	# On its lane 260 m out at 60 m/s: the vortex only starts opening as it is sent, so the run-in holds the ship back until it
	# can take it, rather than running it across the plane before the mouth is open.
	await _unpaced_goes_through(Vector3(0.0, 0.0, -260.0), Vector3(0.0, 0.0, 60.0))


# A formation's outer lane (`GateWingJump.lanes_for` hands them out up to 350 m across and 200 m up): less room to brake
# inside the mouth, so the line-up crosses onto it more slowly (`GateLineUp.mouth_brake_mps`).
const OUTER_LANE := Vector2(350.0, 200.0)


func test_unpaced_crossing_onto_an_outer_lane_at_120_mps() -> void:
	await _unpaced_goes_through(Vector3(-600.0, 0.0, -600.0), Vector3(120.0, 0.0, 0.0), OUTER_LANE)


func test_unpaced_heading_away_from_an_outer_lane_at_120_mps() -> void:
	await _unpaced_goes_through(Vector3(600.0, 0.0, -600.0), Vector3(120.0, 0.0, 0.0), OUTER_LANE)

func test_a_reverse_hull_goes_through_tail_first() -> void:
	# A Starfury listed as a hull that goes through tail first (as the Vorlons do), crossing toward its lane at 120 m/s: it turns
	# its tail onto the gate's axis and crosses the plane with it there.
	(CapitalData.table("jump_facing")["reverse"] as Array).append("starfury_aurora")
	await _unpaced_goes_through(Vector3(600.0, 0.0, -600.0), Vector3(-120.0, 0.0, 0.0))
	var crossings: Array = meter.get("crossings") if meter != null else []
	assert_eq(crossings.size(), 1, "it went through the open mouth once")


func test_a_ship_that_misses_the_mouth_is_flown_round_and_goes_through() -> void:
	# Just short of the plane beside the mouth, between two arms, running in at 150 m/s: it crosses beside the mouth. The gate
	# keeps flying it, round to the front, and takes it in from there (its own route ends past the plane).
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	_place(gate, ship, Vector3(1000.0, 700.0, -20.0), Vector3(0.0, 0.0, 150.0))
	var t: float = await _until_through(gate, ship, Vector2.ZERO, -1.0, HANG_GUARD_S)
	assert_eq(gate.missed, 1, "it crossed beside the mouth once")
	gut.p("missed the mouth, flown round: through in %.1f s" % t)


func test_a_lined_up_ship_holds_short_while_the_vortex_closes() -> void:
	# The vortex is fully open and folding (closed once open, so no departure can extend it again) as a ship comes in on its
	# lane 800 m out at 120 m/s: it cannot take the ship until it has folded and opened again, so the run-in creeps in and
	# holds short of the plane (`GateAutopilot.WAIT_SHORT_M`) instead of crossing it unswallowed.
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	assert_true(gate.open_vortex(JumpVortex.Direction.DEPARTURE))
	var wait: int = 0
	while not gate.vortex.is_open_for(JumpVortex.Direction.DEPARTURE) and wait < 60 * 30:
		await get_tree().physics_frame
		wait += 1
	gate.vortex.close()
	await get_tree().physics_frame
	assert_eq(gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE), INF, "folding: it takes nobody now")
	var openings: int = gate.vortex.openings
	var ship: Ship = _wingman()
	if ship == null:
		return
	_place(gate, ship, Vector3(0.0, 0.0, -800.0), Vector3(0.0, 0.0, 120.0))
	var through: Array[bool] = [false]
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true,
			{"swallow_s": GateJump.SWALLOW_S})
	var t: float = 0.0
	var nearest_m: float = INF  # to the plane, while the vortex could not take it
	while t < HANG_GUARD_S and not through[0]:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		var z: float = gate.local_of(ship.global_position).z
		if t > SETTLE_S and z < 0.0 and gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE) == INF:
			nearest_m = minf(nearest_m, -z)  # in front; once swallowed it is in the funnel
	assert_true(through[0], "through within %.1f s (now at %s)" % [HANG_GUARD_S, gate.local_of(ship.global_position)])
	assert_eq(gate.missed, 0, "never across the plane without being swallowed")
	assert_gt(gate.vortex.openings, openings, "through a new opening, after the old one folded")
	assert_gt(nearest_m, GateAutopilot.WAIT_SHORT_M - HOLD_SHORT_SLACK_M, "held short of the plane while it could not go")
	assert_gt(t, FOLDED_AND_OPEN_S, "no sooner than the vortex folded and opened again")
	gut.p("vortex closed under it: held %.0f m short, through in %.1f s" % [nearest_m, t])


func test_a_ship_its_own_pilot_takes_across_the_plane_while_held_back_is_brought_round() -> void:
	# An arrival has the gate, so departures wait with their own pilots flying them; this one, just short of the plane beside
	# the mouth (between two arms) at 200 m/s, crosses it before its pilot can stop. Its route ends past the plane: the gate
	# counts the miss and brings it round once the arrival is through.
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	main.ships.combatant_of(ship).damageable.invulnerable = true
	ship.tier_exempt = true  # its own pilot flies it here, far from the player: kept out of the low-attention tier
	gate.traffic.ask_arrival(func() -> void: pass)
	assert_true(gate.arrival_first(), "an arrival has the gate")
	_place(gate, ship, Vector3(1000.0, 700.0, -20.0), Vector3(0.0, 0.0, 200.0))
	var t: float = await _until_through(gate, ship, Vector2.ZERO, -1.0, HANG_GUARD_S)
	assert_eq(gate.missed, 1, "it crossed the plane while held back, once")
	gut.p("crossed while held back, brought round: through in %.1f s" % t)


func test_a_ship_that_can_still_stop_holds_back_for_a_late_arrival() -> void:
	# On the axis 1 500 m out at 120 m/s, flown in by the gate, when an arrival is asked for: a Starfury stops in a few hundred
	# meters, so the arrival goes first and the ship goes through after it.
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	main.ships.combatant_of(ship).damageable.invulnerable = true
	ship.tier_exempt = true  # its own pilot flies it while held back, far from the player: kept out of the low-attention tier
	_place(gate, ship, Vector3(0.0, 0.0, -1500.0), Vector3(0.0, 0.0, 120.0))
	var through: Array[bool] = [false]
	var arrived: Array[bool] = [false]
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true,
			{"swallow_s": GateJump.SWALLOW_S})
	await get_tree().physics_frame
	gate.traffic.ask_arrival(func() -> void: arrived[0] = true)
	assert_true(gate.arrival_first(), "it can still stop short of the plane: the arrival goes first")
	var t: float = 0.0
	var arrived_at: float = -1.0
	while t < HANG_GUARD_S and not through[0]:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if arrived[0] and arrived_at < 0.0:
			arrived_at = t
	assert_true(through[0], "through within %.1f s (now at %s)" % [HANG_GUARD_S, gate.local_of(ship.global_position)])
	assert_gt(gate.held_back, 0, "held back for the arrival")
	assert_between(arrived_at, 0.0, t, "the arrival came out before it went through")
	assert_eq(gate.missed, 0, "never across the plane without being swallowed")
	gut.p("held back for a late arrival: the arrival out at %.1f s, through in %.1f s" % [arrived_at, t])


func test_a_departure_far_off_to_the_side_does_not_hold_an_arrival() -> void:
	# 2 500 m beside the axis, 300 m out at 250 m/s: it cannot stop short of the plane, but it is not headed for the mouth, so
	# an arrival asked for opens at once.
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	main.ships.combatant_of(ship).damageable.invulnerable = true
	_place(gate, ship, Vector3(2500.0, 0.0, -300.0), Vector3(0.0, 0.0, 250.0))
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: pass, {"swallow_s": GateJump.SWALLOW_S})
	await get_tree().physics_frame
	var arrived: Array[bool] = [false]
	gate.traffic.ask_arrival(func() -> void: arrived[0] = true)
	assert_true(gate.arrival_first(), "the arrival goes first")
	var t: float = 0.0
	while t < ARRIVAL_LIMIT_S and not arrived[0]:
		await get_tree().physics_frame
		t += 1.0 / 60.0
	assert_true(arrived[0], "the arrival came out within %.0f s" % ARRIVAL_LIMIT_S)
	gut.p("a departure off to the side: the arrival out in %.1f s" % t)


func test_a_fast_paced_follower_holds_short_while_the_vortex_closes() -> void:
	# A follower paced to cross the mouth 5 s after it is sent, 1 900 m out on its lane at 380 m/s, as the vortex folds under it:
	# the creep slows it from beyond the opening distance (folding, the vortex cannot take it), and it holds short instead of
	# crossing unswallowed. With the creep only inside the opening distance it crossed the plane and came round, 57 s.
	open_limit_s = GateJump.HOLD_MAX_S
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	assert_true(gate.open_vortex(JumpVortex.Direction.DEPARTURE))
	var wait: int = 0
	while not gate.vortex.is_open_for(JumpVortex.Direction.DEPARTURE) and wait < 60 * 30:
		await get_tree().physics_frame
		wait += 1
	gate.vortex.close()
	await get_tree().physics_frame
	var ship: Ship = _wingman()
	if ship == null:
		return
	_place(gate, ship, Vector3(0.0, 0.0, -1900.0), Vector3(0.0, 0.0, 380.0))
	var nearest_m: float = INF
	var through: Array[bool] = [false]
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true,
			{"swallow_s": GateJump.SWALLOW_S, "at_mouth_s": SimClock.now() + 5.0})
	var t: float = 0.0
	while t < HANG_GUARD_S and not through[0]:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		var z: float = gate.local_of(ship.global_position).z
		if z < 0.0 and gate.vortex.open_in_s(JumpVortex.Direction.DEPARTURE) == INF:
			nearest_m = minf(nearest_m, -z)
	assert_true(through[0], "through within %.1f s" % HANG_GUARD_S)
	assert_eq(gate.missed, 0, "never across the plane without being swallowed")
	assert_gt(nearest_m, GateAutopilot.WAIT_SHORT_M - HOLD_SHORT_SLACK_M, "held short of the plane while it could not go")
	gut.p("paced at 380 m/s as the vortex folds: held %.0f m short, through in %.1f s" % [nearest_m, t])


func test_a_ship_that_crosses_on_the_axis_early_comes_round_outside_the_arms() -> void:
	# On the axis 60 m out at 100 m/s as it is sent, before any vortex: it crosses the plane in the middle of the mouth,
	# unswallowed. Coming round it goes out past the arms first, never back through the mouth against the departing lanes.
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	_place(gate, ship, Vector3(0.0, 0.0, -60.0), Vector3(0.0, 0.0, 100.0))
	var through: Array[bool] = [false]
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true,
			{"swallow_s": GateJump.SWALLOW_S})
	var t: float = 0.0
	var back_through: int = 0
	var was: Vector3 = gate.local_of(ship.global_position)
	while t < HANG_GUARD_S and not through[0]:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		var now: Vector3 = gate.local_of(ship.global_position)
		if was.z >= 0.0 and now.z < 0.0 and gate.fit.contains(Vector2(now.x, now.y), 1.0):
			back_through += 1
		was = now
	assert_true(through[0], "through within %.1f s (now at %s)" % [HANG_GUARD_S, gate.local_of(ship.global_position)])
	assert_eq(gate.missed, 1, "it crossed the plane early, once")
	assert_eq(back_through, 0, "never back through the mouth from behind")
	gut.p("crossed early on the axis, round outside the arms: through in %.1f s" % t)


func test_a_flown_ship_carried_out_of_the_zone_is_still_flown_in() -> void:
	# Sent 3 km out in front heading away at 250 m/s: the gate takes it in the zone, and it carries on past the zone's edge
	# while it turns and brakes. Out there the gate goes on flying it, back in and through.
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	_place(gate, ship, Vector3(0.0, 0.0, -3000.0), Vector3(0.0, 0.0, -250.0))
	var through: Array[bool] = [false]
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true,
			{"swallow_s": GateJump.SWALLOW_S})
	var t: float = 0.0
	var farthest: float = 0.0
	while t < HANG_GUARD_S and not through[0]:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		farthest = maxf(farthest, gate.local_of(ship.global_position).length())
	assert_gt(farthest, Jumpgate.LINE_UP_ZONE_M, "it left the zone (%.0f m out at most)" % farthest)
	assert_true(through[0], "through within %.1f s (now at %s)" % [HANG_GUARD_S, gate.local_of(ship.global_position)])
	assert_eq(gate.missed, 0, "never across the plane without being swallowed")
	gut.p("carried %.0f m out of the zone, flown back: through in %.1f s" % [farthest, t])


## An arrival a departure does not hold comes out within this, s (the gate's activation and the vortex opening).
const ARRIVAL_LIMIT_S: float = 20.0
## A guard against a ship that never gets in line, s: not a design bound (getting into position has no time limit, Q14).
const HANG_GUARD_S: float = 600.0
## A ship held short while the vortex folds stops no nearer the plane than `GateAutopilot.WAIT_SHORT_M` less this, m.
const HOLD_SHORT_SLACK_M: float = 50.0
## A probe's first samples are left out this long, s (the ship placed, the frame settling).
const SETTLE_S: float = 0.1
## A fold and a new opening take at least this long, s.
const FOLDED_AND_OPEN_S: float = 7.0


# Flies a wingman unpaced (as the gate flies a civilian) from `local` at `local_velocity` (gate-local, measured from `lane`)
# and checks it is through (within the hang guard) and never crossed the plane unswallowed.
func _unpaced_goes_through(local: Vector3, local_velocity: Vector3, lane: Vector2 = Vector2.ZERO) -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	_place(gate, ship, Vector3(lane.x + local.x, lane.y + local.y, local.z), local_velocity)
	var t: float = await _until_through(gate, ship, lane, -1.0, HANG_GUARD_S)
	assert_eq(gate.missed, 0, "never across the plane without being swallowed")
	gut.p("unpaced, lane %s, from %s at %s: through in %.1f s" % [lane, local, local_velocity, t])


# Flies a wingman from `local` (gate-local, measured from its lane) at `local_velocity` (gate-local), paced to cross the
# mouth `pace_s` after it is sent, and checks it is through on time.
func _wingman_goes_through(local: Vector3, local_velocity: Vector3, pace_s: float = PACE_S) -> void:
	open_limit_s = GateJump.HOLD_MAX_S
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var ship: Ship = _wingman()
	if ship == null:
		return
	var lane := Vector2(-70.0, 0.0)
	var at := Vector3(lane.x + local.x, lane.y + local.y, local.z)
	assert_false(GateAutopilot.lined_up(at, local_velocity, Vector3(lane.x, lane.y, at.z + 1.0), Vector3.BACK),
			"the run-in's own test would never pass here")
	_place(gate, ship, at, local_velocity)
	var limit: float = pace_s + GateJump.SWALLOW_S + PACE_MARGIN_S
	assert_lte(limit, GateJump.HOLD_MAX_S, "on time is within the wingmen's hold")
	var t: float = await _until_through(gate, ship, lane, SimClock.now() + pace_s, limit)
	assert_eq(gate.missed, 0, "never across the plane without being swallowed")
	gut.p("paced, from %s at %s: through in %.1f s" % [local, local_velocity, t])


func _launch() -> Jumpgate:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.ally_pool_size = 1
	main.encounters = false
	main.encounter_pools_path = "res://data/encounters/free_flight.json"
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var gate: Jumpgate = main.gates.gate()
	if main.far_props.station == null or gate == null or not main.traffic.lanes_ready():
		pending("the station or the gate is not built here")
		return null
	main.combatant.damageable.invulnerable = true
	meter = GateCrossingMeterRef.attach(self, gate)
	return gate


# An allied Starfury from the pool, flown by its AI pilot until the gate takes it.
func _wingman() -> Ship:
	assert_true(DebugConsole.registry.execute("spawn ally ai 3000")[0].ok)
	var allies: Array[Combatant] = main.ships.alive(ShipPool.ALLY_TYPE)
	assert_eq(allies.size(), 1, "one allied Starfury, as a wingman")
	return allies[0].ship if not allies.is_empty() else null


func _place(gate: Jumpgate, ship: Ship, local: Vector3, local_velocity: Vector3) -> void:
	var heading: Vector3 = gate.global_basis * (local_velocity if not local_velocity.is_zero_approx() else Vector3.BACK)
	ship.reset_to(Transform3D(Basis.looking_at(heading.normalized(), gate.global_basis.y), gate.global_transform * local))
	ship.linear_velocity = main.world.rest_velocity() + gate.global_basis * local_velocity
	ship.angular_velocity = Vector3.ZERO


# Sends `ship` through the gate on `lane` (paced to `at_mouth_s`, or unpaced at -1) and waits up to `limit_s` for it to be
# through; returns the time taken.
func _until_through(gate: Jumpgate, ship: Ship, lane: Vector2, at_mouth_s: float, limit_s: float) -> float:
	var through: Array[bool] = [false]
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true,
			{"swallow_s": GateJump.SWALLOW_S, "at_mouth_s": at_mouth_s, "lane": lane})
	var t: float = 0.0
	while t < limit_s and not through[0]:
		await get_tree().physics_frame
		t += 1.0 / 60.0
	assert_true(through[0], "through within %.1f s (%.1f s; now at %s)" % [limit_s, t, gate.local_of(ship.global_position)])
	return t
