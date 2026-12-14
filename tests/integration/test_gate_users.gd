extends EncountersCase
## Every user of a jumpgate goes through its traffic control (docs/research/traffic-control-design.md): a group asks as one
## ticket, a lone ship as a group of one, and each ship flies what the control tells it. One test per user.


func before_each() -> void:
	super.before_each()
	ContactScan.invalidate()


func after_each() -> void:
	super.after_each()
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


func test_an_encounter_uses_the_gate_as_one_group_each_way() -> void:
	var gate: Jumpgate = await _launch(true)
	if gate == null:
		return
	var director: EncounterDirector = main.encounter_director
	director.disable()  # only the events the test starts
	assert_true(_run("goto jumpgate").ok, "the player within the gate's reach")
	await wait_physics_frames(2)
	# Out of the gate: the event's ships ask as one arrival and all come out of one opening.
	director.gate_shares = {EncounterPlan.GATE_ARRIVE: {&"patrol": 1.0}}
	director.plan.gate_shares = director.gate_shares
	var before: int = director.alive_count()
	var arriving: EncounterEvent = director.take_forced(&"patrol")
	arriving.trim(mini(arriving.count(), main.ships.free_count(ShipPool.ALLY_TYPE)))
	assert_true(director.start(arriving), "a patrol through the gate")
	var tickets: Array[TrafficTicket] = gate.traffic.arrivals()
	assert_eq(tickets.size(), 1, "one arrival for the whole event")
	if tickets.is_empty():
		return
	assert_eq(tickets[0].placers.size(), arriving.count(), "every ship of it on the one ticket")
	var openings: Array[int] = [0]
	var watch: Callable = _opening_counter(gate, JumpVortex.Direction.ARRIVAL, openings)
	await _fly(GUARD_S, func() -> bool: watch.call(); return director.alive_count() == before + arriving.count())
	assert_eq(director.alive_count(), before + arriving.count(), "all of it out within %.0f s" % GUARD_S)
	assert_eq(openings[0], 1, "out of one opening")
	# Through it: the event's ships ask as one group and go through one opening (held for the group).
	director.release_all()  # its ships back to their pools, for the next event
	director.gate_shares = {EncounterPlan.GATE_DEPART: {&"patrol": 1.0}}
	director.plan.gate_shares = director.gate_shares
	before = director.alive_count()
	await wait_physics_frames(2)
	var leaving: EncounterEvent = director.take_forced(&"patrol")
	leaving.trim(mini(leaving.count(), main.ships.free_count(ShipPool.ALLY_TYPE)))
	assert_gt(leaving.count(), 1, "a group")
	assert_true(director.start(leaving), "a patrol leaving through the gate")
	var ships: Array[Combatant] = director.alive().slice(before)
	var ticket: TrafficTicket = gate.traffic.ticket_of(ships[0].ship)
	assert_not_null(ticket, "a departing encounter asks the gate's control")
	if ticket == null:
		return
	assert_eq(ticket.entries.size(), leaving.count(), "the whole event on one ticket")
	for c: Combatant in ships:
		assert_eq(gate.traffic.ticket_of(c.ship), ticket, "%s in the event's group" % c.display_name)
		assert_true(c.ship.tier_exempt, "%s kept in full play while it asks" % c.display_name)
	openings[0] = 0
	watch = _opening_counter(gate, JumpVortex.Direction.DEPARTURE, openings)
	await _fly(GUARD_S * 2.0, func() -> bool: watch.call(); return director.alive_count() == before)
	assert_eq(director.alive_count(), before, "the group through the gate and back to its pools")
	assert_eq(openings[0], 1, "through one opening")
	assert_eq(gate.missed, 0, "never across the plane unswallowed")


## A guard against a ship that never gets through, s (not a design bound).
const GUARD_S: float = 240.0


# A call that counts the openings of `gate`'s vortex in `direction`, each time it is called (once a tick).
func _opening_counter(gate: Jumpgate, direction: JumpVortex.Direction, openings: Array[int]) -> Callable:
	var was: Array[bool] = [false]
	return func() -> void:
		var open: bool = gate.vortex.is_active() and gate.vortex.direction == direction
		if open and not was[0]:
			openings[0] += 1
		was[0] = open


func _launch(encounters_on: bool = false, allies: int = 1) -> Jumpgate:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.ally_pool_size = allies
	main.encounters = encounters_on
	main.encounter_pools_path = SMALL if encounters_on else "res://data/encounters/free_flight.json"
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
