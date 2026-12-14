extends GutTest
## Every user of a jumpgate goes through its traffic control (docs/research/traffic-control-design.md): a group asks as one
## ticket, a lone ship as a group of one, and each ship flies what the control tells it. One test per user.

var main: Main


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func test_station_traffic_asks_the_control_and_waits_for_an_arrival() -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var traffic: StationTraffic = main.traffic
	var length: float = traffic._run_length(traffic.plan.dock_in)
	var ends: float = minf(StationTraffic.RUN_END_M, length * 0.5)
	var leaving: Combatant = traffic._join_outbound(&"skylark_transport", (length - 7000.0 - ends) / maxf(length - 2.0 * ends, 1.0), {})
	assert_not_null(leaving)
	if leaving == null:
		return
	var ticket: TrafficTicket = gate.traffic.ticket_of(leaving.ship)
	assert_not_null(ticket, "a civilian leaving asks the gate's control")
	if ticket == null:
		return
	assert_eq(ticket.kind, TrafficTicket.DEPART)
	assert_eq(ticket.entries.size(), 1, "a group of one")
	assert_eq(ticket.label, leaving.display_name)
	var undocked: int = traffic.undocked_count
	var asked: int = gate.traffic.arrivals().size()
	assert_eq(traffic.dock(), "", "a civilian comes in through the gate")
	assert_eq(gate.traffic.arrivals().size(), asked + 1, "its arrival asks the same control")
	var arrival: TrafficTicket = gate.traffic.arrivals().back()
	await get_tree().physics_frame
	assert_eq(gate.traffic.instruction_of(leaving.ship), TrafficControl.HOLD, "the departure holds while the arrival has the gate")
	var arrived_s: float = -1.0
	var t: float = 0.0
	while t < GUARD_S and traffic.undocked_count == undocked:
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if arrived_s < 0.0 and arrival.placers.is_empty():
			arrived_s = t
	assert_eq(traffic.undocked_count, undocked + 1, "through the gate and back to its pool within %.0f s" % GUARD_S)
	assert_between(arrived_s, 0.0, t, "the arrival came out first")
	assert_eq(gate.missed, 0, "never across the plane unswallowed")
	gut.p("traffic: the arrival out at %.1f s, the departure through at %.1f s" % [arrived_s, t])


## A guard against a ship that never gets through, s (not a design bound).
const GUARD_S: float = 240.0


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
	main.traffic.auto = false  # only the ships a test sends
	return gate
