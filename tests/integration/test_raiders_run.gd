extends EncountersCase
## Raiders fear some hulls (`RaidFear`): none is sent at a player who flies one, and a raid that comes near one on the other side, or
## whose player changes to one, breaks off, runs, and is over as beaten off.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"
const SHIPPED: String = "res://data/encounters/free_flight.json"
const DOCKED: Dictionary = {"then": "depart", "arrival": "docked", "raid_s": 300.0}
const BIG: StringName = &"ea_hyperion"
const FEARED: Array[StringName] = [&"ea_omega", &"ea_warlock"]
const SMALL_SHIP: StringName = &"starfury_aurora"
## How much farther than its guns reach from its bow raiders turn, at least, m.
const MARGIN_M: float = 2000.0

var said: Array[DialogBook.Line] = []
var _ship_backup: Variant = null


func before_each() -> void:
	super()
	_ship_backup = Settings.get_value(FreeFlightShips.SETTING)


func after_each() -> void:
	super()
	Settings.set_value(FreeFlightShips.SETTING, _ship_backup)


func _start(ship: StringName = &"") -> void:
	said.clear()
	main = await _make_main(true, POOLS)
	var shipped: Dictionary = EncounterPools.parse(SHIPPED)
	_director().raids.sizes = shipped["raid_size"]
	_director().fear.hulls = shipped["raiders_fear"]
	_director().carrier_options = DOCKED
	main.services.ensure_pool(ShipPool.DEFAULT_TYPE, 22)
	main.services.ensure_pool(&"starfury_ally", 12)
	DebugConsole.flags.invulnerable = true
	main.services.radio.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: said.append(line))
	if not ship.is_empty():
		await _swap(ship)


func _swap(ship: StringName) -> void:
	assert_eq(main.ship_swap.swap_to(ship), "", "changes to %s" % ship)
	await wait_physics_frames(2)


func _lines(id: StringName) -> PackedStringArray:
	return PackedStringArray(said.filter(func(line: DialogBook.Line) -> bool: return line.id == id).map(
			func(line: DialogBook.Line) -> String: return line.text))


func _place_player(at: Vector3) -> void:
	main.ship.reset_to(Transform3D(Basis.IDENTITY, at))


# A freighter under way at `at`, for a raid to go for.
func _freighter(at: Vector3) -> Combatant:
	var type: StringName = &"saturn_4_transport"
	var brain := BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(type), main.world.to_universe(at), 1)["brain"] as PilotBrain
	var c: Combatant = main.ships.acquire("LUCKY STAR", main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), brain, type)
	c.damageable.invulnerable = true
	_director().ships.own.append({"combatant": c, "brain": brain, "path": null, "index": -7, "kind": &"traffic"})
	return c


# A raid of `count` on a freighter `off` from the player, both far from the station, that comes in farther from him than raiders fear.
func _raid_on_freighter(off: Vector3, count: int = 4) -> EncounterEvent:
	var c: Combatant = _freighter(main.ship.global_position + off)
	var e: EncounterEvent = null
	for i: int in 300:
		e = _director().plan.event(EncounterDirector.FORCED_INDEX + 500 + i, &"raid")
		if e.count() >= count and (off + e.positions[0]).length() > 14000.0:
			break
	e.at_civilian = true
	e.at_station = false
	e.target_pick = 0.0
	e.trim(count)
	assert_true(_director().start(e))
	assert_true(e.at_civilian, "it goes for %s" % c.display_name)
	return e


func _raiders(e: EncounterEvent) -> Array[Combatant]:
	return _director().ships_of(e.index).filter(func(c: Combatant) -> bool: return not c.ship.has_meta(CarrierDock.DOCKED_META))


func _nearest_m(e: EncounterEvent, to: Vector3) -> float:
	return _raiders(e).reduce(func(least: float, c: Combatant) -> float: return minf(least, TierDirector.flying_position(c.ship).distance_to(to)), INF)


func _is_over() -> bool:
	return _director().events.is_free()


func _how() -> StringName:
	return _director().events.past[-1].how if not _director().events.past.is_empty() else &""


# How far from the middle of a ship of `type` its guns reach, its torpedoes left out: they are for capitals.
func _reach_m(type: StringName) -> float:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "REACH", Vector3.ZERO)
	var reach: float = 0.0
	for id: String in CapitalData.hull_entry(String(type))["weapons"]:
		var weapon: Dictionary = CapitalData.weapon_entry(id)
		if str(weapon.get("kind", "")) != "torpedo":
			reach = maxf(reach, float(weapon["range_m"]))
	reach += cap.length_m() * 0.5
	cap.free()
	return reach


func test_the_shipped_hulls_and_how_near_raiders_come() -> void:
	var hulls: Dictionary = EncounterPools.parse(SHIPPED)["raiders_fear"]
	assert_eq(hulls.keys(), FEARED)
	for type: StringName in hulls:
		assert_between(float(hulls[type]) - _reach_m(type), MARGIN_M, 2.0 * MARGIN_M, "%s: they turn in time, and not far too early" % type)


func test_a_row_names_a_capital_or_is_left_out() -> void:
	assert_eq(RaidFear.parse({"ea_nova": 9000}, "a.json"), {&"ea_nova": 9000.0})
	assert_eq(RaidFear.parse({"starfury_aurora": 9000, "ea_omega": 0, "ea_omga": 9000}, "a.json"), {})
	assert_push_warning_count(3)


func test_no_raid_is_sent_at_a_player_who_flies_one() -> void:
	for ship: StringName in FEARED:
		await _start(ship)
		var e: EncounterEvent = _raid(false)
		assert_false(_director().start(e), "%s: nobody comes" % ship)
		assert_eq([_director().events.begun, _director().alive_of(&"raid")], [0, 0])
		var station: EncounterEvent = _raid(false)
		station.at_station = true
		_place_player(main.services.traffic.station().global_position + Vector3(0.0, 0.0, 40000.0))
		await wait_physics_frames(2)
		assert_false(_director().start(station), "one drawn for a station out of sight does not come for him either")
		var forced: ConsoleResult = _run("encounters force raid player")
		assert_false(forced.ok)
		assert_string_contains(forced.error, "Raiders keep away from")
		await _swap(BIG)
		assert_true(_director().start(_raid(false)), "but for another big ship they do")
		main.free()


func test_a_raid_due_for_him_gives_its_turn_away() -> void:
	await _start(FEARED[0])
	_director().waiting = _raid(false)
	_director().rest_until_s = 0.0
	_director().capital.due_in_s = 500.0
	await _fly(4.0)
	assert_null(_director().waiting, "it does not wait for him to change ship")
	assert_eq(_director().alive_of(&"raid"), 0)
	assert_gt(_director().alive_of(&"patrol") + _director().alive_of(&"traffic") + _director().events_started, 0, "another kind came")
	for key: StringName in [&"encounters_allied", &"encounters_civilian"]:
		Settings.set_value(key, false)
	_director().release_all()
	_director().waiting = _raid(false)
	_director().next_due_s = _director().elapsed_s + 1.0
	await _fly(4.0)
	Settings.set_value(&"encounters_allied", true)
	Settings.set_value(&"encounters_civilian", true)
	assert_null(_director().waiting)
	assert_gt(_director().next_in_s(), 20.0, "with no other kind on, the next is drawn a gap later")


func test_the_size_of_a_raid_while_he_flies_one() -> void:
	await _start(FEARED[1])
	var raids: RaidWaves = _director().raids
	for i: int in 30:
		var e: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + i, &"raid")
		var drawn: int = e.count()
		raids.fit(e, null)
		assert_eq(e.count(), drawn, "a lone freighter meets a raid of the normal size")
		raids.fit(e, main.services.traffic.station())
		assert_between(e.count(), 16, 20, "Babylon 5 a large one")


func test_raiders_that_come_near_him_run_and_the_raid_is_beaten_off() -> void:
	for ship: StringName in FEARED:
		await _start(ship)
		_place_player(main.ship.global_position + Vector3(0.0, 30000.0, 0.0))
		await wait_physics_frames(2)
		var fear_m: float = _director().fear.hulls[ship]
		var e: EncounterEvent = _raid_on_freighter(Vector3(0.0, 0.0, -18000.0))
		await _fly(9.0)
		assert_false(_is_over(), "too far off for them to mind")
		assert_eq(_director().fear.running(), 0)
		_place_player(_raiders(e)[0].ship.global_position + Vector3(0.0, 0.0, 0.9 * fear_m))
		await _fly(3.0, _is_over)
		assert_true(_is_over())
		assert_eq(_how(), FreeFlightEvent.WON, "beaten off")
		var before: float = _nearest_m(e, main.ship.global_position)
		await _fly(12.0)
		assert_eq(_lines(FreeFlightCalls.RAID_OVER).size(), 1, "one line")
		assert_string_contains("".join(_lines(FreeFlightCalls.RAID_OVER)), "The raiders are running. Looks like they want no part of you.")
		# Far from him now, they still run: nobody turns back to the freighter.
		_place_player(main.ship.global_position + Vector3(0.0, 0.0, 15000.0))
		await _fly(25.0)
		for c: Combatant in _raiders(e):
			var orders: AiContext = (c.driver.brain as AiPilot).context
			assert_eq(orders.order, AiContext.Order.FORM_HOLD_FIRE, "a raider that runs stays running")
			assert_true(orders.leash_m > 0.0 and orders.leader_link_position != null, "and dodges on his way, not where he is")
		assert_gt(_nearest_m(e, main.ship.global_position), before)
		assert_eq(_lines(FreeFlightCalls.RAID_MORE).size(), 0)
		await _fly(400.0, func() -> bool: return _director().ships_of(e.index).is_empty() and CarrierJumps.attach(main.world).runs().is_empty(), 8.0)
		await _fly(2.0)
		assert_eq(_director().ships_of(e.index).size(), 0, "all gone")
		assert_eq(CarrierJumps.attach(main.world).runs().size(), 0, "and their carrier")
		assert_eq(CarrierJumps.attach(main.world).carriers_departed, 1)
		assert_between(CarrierJumps.attach(main.world).fighters_recovered, 3, 4, "with those aboard whose way home was clear of him")
		assert_eq(_director().fear.running(), 0)
		main.free()


func test_he_is_thanked_for_a_raid_that_ran_from_him() -> void:
	await _start(FEARED[0])
	_place_player(main.ship.global_position + Vector3(0.0, 30000.0, 0.0))
	await wait_physics_frames(2)
	var settled: Array[StringName] = []
	var objectives := _director().events.get_node("FreeFlightObjectives") as FreeFlightObjectives
	objectives.settled.connect(func(_o: EventObjective, state: StringName) -> void: settled.append(state))
	var e: EncounterEvent = _raid_on_freighter(Vector3(0.0, 0.0, -18000.0))
	await _fly(9.0)  # they have had time to see what waits for them
	assert_eq(objectives.targets().size(), 1)
	assert_false(_is_over())
	_place_player(_raiders(e)[0].ship.global_position + Vector3(0.0, 0.0, 9500.0))
	await _fly(3.0, _is_over)
	assert_eq(settled, [ObjectiveBook.DONE], "farther off than the ship he helps by being near, but it was he")


func test_a_raid_that_comes_in_beside_him_is_called_first_and_then_runs() -> void:
	await _start(FEARED[0])
	_place_player(main.ship.global_position + Vector3(0.0, 30000.0, 0.0))
	await wait_physics_frames(2)
	var settled: Array[StringName] = []
	var objectives := _director().events.get_node("FreeFlightObjectives") as FreeFlightObjectives
	objectives.settled.connect(func(_o: EventObjective, state: StringName) -> void: settled.append(state))
	var e: EncounterEvent = _raid_on_freighter(Vector3(0.0, 0.0, -18000.0))
	_place_player(main.world.universe_to_local(e.entry) + Vector3(0.0, 0.0, 6000.0))
	await _fly(12.0, _is_over)
	assert_eq(_how(), FreeFlightEvent.WON)
	assert_eq(_lines(FreeFlightCalls.RAID_CALL).size(), 1, "Control has called it")
	assert_eq(settled, [ObjectiveBook.DONE])


func test_they_run_from_one_the_game_flies_too() -> void:
	await _start()
	_place_player(main.ship.global_position + Vector3(0.0, 30000.0, 0.0))
	await wait_physics_frames(2)
	var e: EncounterEvent = _raid_on_freighter(Vector3(0.0, 0.0, -9000.0))
	var at: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, -9000.0)
	await _fly(9.0)
	var cap: CapitalShip = CapitalShip.create(FEARED[0], Factions.RAIDERS, "AGAMEMNON", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(at + Vector3(0.0, 4000.0, 0.0)))
	await _fly(3.0)
	assert_false(_is_over(), "one of their own side is nothing to fear")
	cap.damage.is_disabled = true
	cap.set_faction(Factions.EARTH_ALLIANCE)
	await _fly(3.0)
	assert_false(_is_over(), "nor is a wreck")
	cap.damage.is_disabled = false
	await _fly(3.0, _is_over)
	assert_eq(_how(), FreeFlightEvent.WON)
	assert_gt(_director().fear.running(), 0)
	await _fly(12.0)
	assert_eq("".join(_lines(FreeFlightCalls.RAID_OVER)).count("The raiders are running from the AGAMEMNON"), 1, "".join(_lines(FreeFlightCalls.RAID_OVER)))


func test_a_captain_who_changes_to_one_makes_them_run_and_no_more_come() -> void:
	await _start(BIG)
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e))
	await _fly(9.0)
	assert_false(_is_over())
	await _swap(FEARED[0])
	await _fly(3.0, _is_over)
	assert_eq(_how(), FreeFlightEvent.WON)
	assert_eq([e.waves_later, e.sent_later], [0, 0], "no second wave")
	await _swap(BIG)
	await _fly(10.0)
	assert_eq(_lines(FreeFlightCalls.RAID_MORE).size(), 0, "nor when he changes back")
	assert_eq(_director().events.begun, 1)


func test_raiders_out_of_the_gate_go_back_through_it() -> void:
	await _start()
	_director().gate_shares = {EncounterPlan.GATE_ARRIVE: {&"raid": 1.0}}
	_director().plan.gate_shares = _director().gate_shares
	var gate: Jumpgate = main.services.gates.gate()
	_place_player(gate.global_position + gate.global_basis.z * 24000.0)
	await wait_physics_frames(2)
	var e: EncounterEvent = _raid(false, 4)
	e.trim(4)
	assert_true(_director().start(e))
	assert_true(e.by_gate)
	await _fly(60.0, func() -> bool: return _director().ships.in_transit == 0)
	await _fly(4.0)
	await _swap(FEARED[0])
	await _fly(3.0, _is_over)
	assert_eq(gate.departing(), 4, "they ask to leave by it")
	await _fly(200.0, func() -> bool: return _director().ships_of(e.index).is_empty(), 8.0)
	assert_eq(_director().ships_of(e.index).size(), 0, "gone through it")
	assert_lt(SimClock.now() - _director().events.past[-1].ended_s, 150.0)


func test_with_the_gate_under_his_guns_they_run_the_other_way() -> void:
	await _start()
	_director().gate_shares = {EncounterPlan.GATE_ARRIVE: {&"raid": 1.0}}
	_director().plan.gate_shares = _director().gate_shares
	var gate: Jumpgate = main.services.gates.gate()
	_place_player(gate.global_position + Vector3(0.0, 5000.0, 0.0))
	await wait_physics_frames(2)
	var e: EncounterEvent = _raid(false, 4)
	e.trim(4)
	assert_true(_director().start(e))
	await _fly(60.0, func() -> bool: return _director().ships.in_transit == 0)
	await _fly(2.0)
	await _swap(FEARED[0])
	await _fly(3.0, _is_over)
	assert_eq(gate.departing(), 0)
	var from: float = _nearest_m(e, main.ship.global_position)
	await _fly(20.0)
	assert_gt(_nearest_m(e, main.ship.global_position), from + 2000.0, "straight away from him")
	await _fly(150.0, func() -> bool: return _director().ships_of(e.index).is_empty(), 8.0)
	assert_eq(_director().ships_of(e.index).size(), 0, "out of sight and gone")


func test_only_as_many_go_home_as_their_carrier_has_racks_for() -> void:
	await _start(FEARED[0])
	_place_player(main.ship.global_position + Vector3(0.0, 30000.0, 0.0))
	await wait_physics_frames(2)
	var e: EncounterEvent = _raid_on_freighter(Vector3(0.0, 0.0, -18000.0))
	await _fly(9.0)
	assert_eq(_raiders(e).size(), 4, "all launched")
	var racks: CarrierCradles = e.carrier_run.carrier.pads.cradles
	for i: int in range(2, racks.count()):
		racks.states[i] = CarrierCradles.State.LOST
	var fear: RaidFear = _director().fear
	fear.hulls = {}  # nobody to keep clear of on the way home
	fear.rout(e)
	await _fly(4.0)
	var ways: Array = fear.ways(e)
	assert_eq(ways.count(RaidFear.HOME), 2, "one for each free rack: %s" % [ways])
	assert_eq(ways.count(RaidFear.AWAY), 2, "the others get away by themselves")
	# One that followed the carrier out and came too late has his orders wiped: he is told again.
	var late: Combatant = _raiders(e).filter(func(c: Combatant) -> bool: return not e.carrier_run.carrier.pads.is_handling(c.ship))[-1]
	var orders: AiContext = (late.driver.brain as AiPilot).context
	orders.carrier_wing = true
	orders.route = null
	fear.step()
	assert_null(orders.route, "he is the carrier's while he follows her")
	orders.clear_wing()
	fear.step()
	assert_not_null(orders.route, "off again")
	assert_eq(orders.order, AiContext.Order.FORM_HOLD_FIRE)
	assert_gt(orders.leash_m, 0.0)
	main.free()


func test_with_no_such_row_nobody_runs() -> void:
	await _start(FEARED[0])
	_director().fear.hulls = {}
	assert_true(_director().start(_raid(false)), "raiders come for him")
	await _fly(12.0)
	assert_false(_is_over())
	assert_eq(_director().fear.running(), 0)
	assert_null(main.world.get_node_or_null("RaidFear"), "and outside free flight there is nobody who tells them to")
