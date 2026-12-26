extends EncountersCase
## Every user of a jumpgate goes through its traffic control (docs/research/traffic-control-design.md): a group asks as one
## ticket, a lone ship as a group of one, and each ship flies what the control tells it. One test per user.


func before_each() -> void:
	super.before_each()
	ContactScan.invalidate()


func after_each() -> void:
	super.after_each()
	CapitalHangar.stocked_on_spawn = true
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


func test_a_missions_ships_sent_together_use_the_gate_as_one_group() -> void:
	var gate: Jumpgate = await _launch(false, 2)
	if gate == null:
		return
	assert_true(_run("goto jumpgate").ok, "the player near the gate")
	await wait_physics_frames(2)
	var stage := MissionStage.new()
	stage.setup(main.services, null)
	for ship_name: String in ["VISITOR ONE", "VISITOR TWO"]:
		var parsed: Variant = ScenarioLoader.parse_spawn({"type": "starfury_ally", "name": ship_name, "anchor": "origin",
				"behaviour": {"type": "ai", "profile": "ally_starfury", "orders": "engage"}}, "spawn", &"local")
		assert_true(parsed is Dictionary, str(parsed))
		var entry: Dictionary = parsed
		entry["arrival"] = &"gate"
		assert_eq(stage.spawn_through_gate(entry), ship_name)
	var arrivals: Array[TrafficTicket] = gate.traffic.arrivals()
	assert_eq(arrivals.size(), 1, "spawned in one tick: one arrival")
	assert_eq(arrivals[0].placers.size(), 2 if not arrivals.is_empty() else 0, "both on it")
	var openings: Array[int] = [0]
	var watch: Callable = _opening_counter(gate, JumpVortex.Direction.ARRIVAL, openings)
	await _fly(GUARD_S, func() -> bool: watch.call(); return main.ships.alive(&"starfury_ally").size() == 2)
	assert_eq(main.ships.alive(&"starfury_ally").size(), 2, "both out")
	assert_eq(openings[0], 1, "out of one opening")
	await wait_physics_frames(2)
	assert_true(stage.depart("VISITOR ONE"))
	assert_true(stage.depart("VISITOR TWO"))
	var visitors: Array[Combatant] = main.ships.alive(&"starfury_ally")
	var ticket: TrafficTicket = gate.traffic.ticket_of(visitors[0].ship)
	assert_not_null(ticket, "a mission's departure asks the gate's control")
	if ticket == null:
		return
	assert_eq(ticket.entries.size(), 2, "sent in one tick: one group")
	assert_eq(gate.traffic.ticket_of(visitors[1].ship), ticket)
	openings[0] = 0
	watch = _opening_counter(gate, JumpVortex.Direction.DEPARTURE, openings)
	await _fly(GUARD_S, func() -> bool: watch.call(); return main.ships.alive(&"starfury_ally").is_empty())
	assert_eq(main.ships.alive(&"starfury_ally").size(), 0, "both through and out of play")
	assert_eq(openings[0], 1, "through one opening")
	assert_eq(gate.missed, 0, "never across the plane unswallowed")
	stage.teardown()


func test_the_transit_console_asks_the_control() -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	main.ensure_pool(ShipPool.DEFAULT_TYPE, 2)
	# The console's fighter has no pilot (it coasts in on the axis), so it goes first and the arrival after it.
	var departed: int = gate.departed
	assert_true(_run("transit depart gate fighter").ok)
	var leaving: Array[Dictionary] = gate.traffic.departures()
	assert_eq(leaving.size(), 1, "the console's departure asks the gate's control")
	if leaving.is_empty():
		return
	var ticket: TrafficTicket = gate.traffic.ticket_of(leaving[0]["body"] as Node)
	assert_eq(ticket.label, "transit")
	await _fly(GUARD_S, func() -> bool: return gate.departed > departed)
	assert_eq(gate.departed, departed + 1, "the departure went through")
	assert_true(_run("transit arrive gate fighter").ok)
	var arrivals: Array[TrafficTicket] = gate.traffic.arrivals()
	assert_eq(arrivals.size(), 1, "the console's arrival asks it too")
	assert_eq(arrivals[0].label if not arrivals.is_empty() else "", "transit")
	await _fly(GUARD_S, func() -> bool: return gate.traffic.arrivals().is_empty())
	assert_true(gate.traffic.arrivals().is_empty(), "the arrival came out")
	assert_eq(gate.missed, 0)


func test_a_liner_holds_short_for_an_arrival_then_goes() -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var liners: LinerTraffic = main.traffic.liners
	assert_eq(liners.start(0.0, true), "", "a liner at its spot, its stay over at once")
	var visit: LinerVisit = liners.visits[0]
	await _fly(30.0, func() -> bool: return visit.phase == LinerVisit.OUTBOUND)
	assert_eq(visit.phase, LinerVisit.OUTBOUND, "it leaves for the gate")
	var liner: CapitalShip = visit.ship
	var ticket: TrafficTicket = gate.traffic.ticket_of(liner)
	assert_not_null(ticket, "it asks the gate's control")
	if ticket == null:
		return
	assert_eq(ticket.label, "liner %s" % visit.name)
	# Its way to the gate shortened: 8 km out on the gate's axis, at rest, its bow toward the gate.
	var start: Vector3 = gate.global_transform * Vector3(0.0, 0.0, -8000.0)
	liner.global_transform = Transform3D(Basis.looking_at(gate.global_position - start, gate.global_basis.y), start)
	liner.linear_velocity = main.world.rest_velocity()
	liner.reset_physics_interpolation()
	var rules := gate.traffic.rules as GateTraffic
	await _fly(GUARD_S, func() -> bool: return rules.flies(liner) and rules.line.given)
	assert_true(rules.flies(liner) and rules.line.given, "on its run-in")
	var arrived: Array[bool] = [false]
	gate.traffic.ask_arrival(func() -> void: arrived[0] = true, false, "test")
	await wait_physics_frames(2)
	assert_eq(gate.traffic.instruction_of(liner), TrafficControl.HOLD, "it can still stop: it holds short for the arrival")
	var crossed_first: Array[bool] = [false]
	var left: int = liners.liners_left
	var liner_ref: WeakRef = weakref(liner)  # freed once it is through
	await _fly(GUARD_S * 2.0, func() -> bool:
		var body := liner_ref.get_ref() as CapitalShip
		crossed_first[0] = crossed_first[0] or not arrived[0] and body != null and gate.local_of(body.global_position).z >= 0.0
		return liners.liners_left > left)
	assert_true(arrived[0], "the arrival came out")
	assert_false(crossed_first[0], "never at the plane before the arrival was out")
	assert_eq(liners.liners_left, left + 1, "then it went through")
	assert_eq(gate.missed, 0)


func test_a_station_raid_comes_out_of_the_gate_as_one_group() -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var traffic: StationTraffic = main.traffic
	var before: int = traffic.alive_of(&"raid")
	assert_eq(traffic.raid(3, false), "", "a raid of three sent at the station")
	var tickets: Array[TrafficTicket] = gate.traffic.arrivals()
	assert_eq(tickets.size(), 1, "one arrival for the whole raid")
	if tickets.is_empty():
		return
	assert_eq(tickets[0].placers.size(), 3, "every raider on the one ticket")
	var openings: Array[int] = [0]
	var watch: Callable = _opening_counter(gate, JumpVortex.Direction.ARRIVAL, openings)
	await _fly(GUARD_S, func() -> bool: watch.call(); return traffic.alive_of(&"raid") == before + 3)
	assert_eq(traffic.alive_of(&"raid"), before + 3, "all three out")
	assert_eq(openings[0], 1, "out of one opening")


func test_a_departure_the_low_attention_tier_parked_still_goes_through() -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var tier: TierDirector = TierDirector.current()
	if tier == null or TierDirector.radius_m() <= 0.0:
		pending("the low-attention tier is off here")
		return
	assert_true(_run("spawn ally ai 3000").ok)
	var ship: Ship = main.ships.alive(ShipPool.ALLY_TYPE)[0].ship
	var heading: Vector3 = gate.global_basis * Vector3.BACK
	ship.reset_to(Transform3D(Basis.looking_at(heading, gate.global_basis.y), gate.global_transform * Vector3(0.0, 0.0, -2500.0)))
	ship.linear_velocity = main.world.rest_velocity() + heading * 100.0
	var parked: bool = false
	for i: int in 120:  # its pilot is hosted by the native brains a few ticks after it spawns
		await get_tree().physics_frame
		parked = tier.demote_body(ship.get_instance_id())
		if parked:
			break
	assert_true(parked, "the tier parks it (exempt %s)" % ship.tier_exempt)
	if not parked:
		return
	assert_true(ship.is_tier_parked(), "parked by the tier")
	var through: Array[bool] = [false]
	gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true, {}, "parked")
	assert_false(ship.is_tier_parked(), "asked through, it is back in full play")
	assert_true(ship.tier_exempt, "and kept out of the tier while it asks")
	await _fly(GUARD_S, func() -> bool: return through[0])
	assert_true(through[0], "through the gate, its call run")
	assert_eq(gate.missed, 0)


func test_a_capital_withdrawing_through_the_gate_is_flown_in_under_the_controls_grant() -> void:
	CapitalHangar.stocked_on_spawn = false  # no craft to wait for before it withdraws
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	assert_true(_run("goto jumpgate").ok)
	await wait_physics_frames(2)
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "Omega A", rest)
	assert_not_null(cap, "the Omega is generated (scripts/gen_assets.sh)")
	if cap == null:
		return
	var at: Vector3 = gate.global_transform * Vector3(1500.0, 0.0, -5000.0)
	main.world.spawn(cap, main.world.to_universe(at), Basis.looking_at((gate.global_position - at).normalized(), gate.global_basis.y))
	await wait_physics_frames(2)
	cap.jump_drive.fire(SimClock.now())  # its drive just emptied: no point of its own
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var gone: Array[bool] = [false]
	brains.withdrew.connect(func(ship: CapitalShip, _via: StringName) -> void: gone[0] = gone[0] or ship == cap)
	await _fly(20.0, func() -> bool: return not brains.withdrawing_via(cap).is_empty())
	assert_eq(brains.withdrawing_via(cap), CapitalWithdraw.VIA_GATE, "its drive empty: it makes for the gate")
	var ticket: TrafficTicket = gate.traffic.ticket_of(cap)
	assert_not_null(ticket, "it asks the gate's control")
	if ticket == null:
		return
	assert_true(ticket.entries[0].has("cruise_mps"), "flown in on its helm by the control")
	var meter: Node = (preload("res://tests/fixtures/gate_crossing_meter.gd") as GDScript).call("attach", self, gate)
	meter.call("watch", cap)
	await _fly(GUARD_S * 3.0, func() -> bool: return gone[0])
	assert_true(gone[0], "through the gate and out of play")
	assert_eq((meter.get("crossings") as Array).size(), 1, "into the open mouth once")
	assert_lte(float(meter.call("worst_deg")), GateFacing.JUMP_FACING_DEG, "its bow on the gate's axis at the plane (Q14)")
	assert_eq(gate.missed, 0)
	meter.queue_free()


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
