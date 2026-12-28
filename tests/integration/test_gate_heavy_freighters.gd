extends GutTest
## Heavy freighters leave through the gate from far out on the station's run, before the run turns onto the gate's axis: the turn, the
## line-up and an arrival asked for on their way in all find them unable to stop or turn aside within kilometers. Each goes through the
## mouth nose first and none crosses the plane beside it. A slow file.

const SEED: int = 5
## How far from the gate they join the run: past where it turns onto the gate's axis, m.
const JOIN_M: float = 13000.0
## An arrival is asked for with the ship this near the gate, m.
const ASK_M: float = 5000.0
const GUARD_S: float = 420.0

const GateCrossingMeterRef = preload("res://tests/fixtures/gate_crossing_meter.gd")

var main: Main


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func test_a_saturn_8_transport_turns_in_from_the_run_and_goes_through() -> void:
	await _leaves(&"saturn_8_transport", false)


func test_a_saturn_8_tanker_goes_through_though_an_arrival_is_asked_for_on_its_way_in() -> void:
	await _leaves(&"saturn_8_tanker", true)


func _leaves(type: StringName, arrival: bool) -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var meter: Node = GateCrossingMeterRef.attach(self, gate)
	var traffic: StationTraffic = main.traffic
	var length: float = traffic._run_length(traffic.plan.dock_in)
	var c: Combatant = traffic._join_outbound(type,
			(length - JOIN_M - StationTraffic.RUN_END_M) / (length - 2.0 * StationTraffic.RUN_END_M), {})
	assert_not_null(c, "a %s on the run" % type)
	if c == null:
		return
	c.damageable.invulnerable = true
	var asked: bool = not arrival
	var came: Array[bool] = [false]
	var t: float = 0.0
	while t < GUARD_S and gate.departed == 0 and gate.missed == 0:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if not asked and gate.local_of(c.ship.global_position).length() < ASK_M:
			asked = true
			gate.traffic.ask_arrival(func() -> void: came[0] = true)
	gut.p("%s from %.0f m out: %.0f s, at the plane %s" % [type, JOIN_M, t, meter.get("crossings")])
	assert_true(asked, "it came as near as the arrival is asked for")
	assert_eq(gate.missed, 0, "%s never crossed the plane beside the mouth" % type)
	assert_eq(gate.departed, 1, "%s went through within %.0f s" % [type, GUARD_S])
	assert_lte(float(meter.call("worst_deg")), GateFacing.JUMP_FACING_DEG, "nose first")
	var waited: float = 0.0
	while arrival and not came[0] and waited < 60.0:
		await get_tree().physics_frame
		waited += 1.0 / 60.0
	assert_true(came[0] or not arrival, "the arrival came out after it")


func _launch() -> Jumpgate:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = SEED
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
	return gate
