extends EncountersCase
## Free-flight encounters, the plan: off, on, where raids, patrols and traffic come in, and when ships go back to
## their pools.


# --- off -------------------------------------------------------------------------------------------------------


func test_encounters_off_leave_free_flight_empty_and_build_nothing() -> void:
	main = await _make_main(false, "")
	assert_not_null(_director(), "free flight has a director, from data/encounters/free_flight.json")
	assert_false(_director().on)
	assert_false(_director().pools_built)
	assert_eq(main.ships.pool_size(), 0, "no pool is built")
	assert_eq(DebugConsole.registry.read("raiders.pool_size")["value"], 0, "the smoke line's raiders.pool_size = 0 holds")
	await _fly(5.0)
	assert_eq(main.ships.in_use_count(), 0, "nothing comes")
	assert_eq(_director().elapsed_s, 0.0, "the encounter clock stands still")
	var refused: ConsoleResult = _run("encounters next")
	assert_false(refused.ok, "next is refused while they are off")


func test_other_scenarios_have_no_director() -> void:
	var m := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	m.input_source = FakeInputSource.new()
	m.scenario_path = "res://data/scenarios/dogfight.json"
	m.encounters = true
	add_child_autofree(m)
	await wait_physics_frames(2)
	assert_null(m.encounter_director, "no pools file for the dogfight, no encounters")


# --- on: the pools and the placing -----------------------------------------------------------------------------


func test_on_builds_the_pools_file_and_the_session_seed_drives_the_plan() -> void:
	main = await _make_main(true)
	assert_true(_director().on)
	assert_eq(main.ships.pool_size(ShipPool.DEFAULT_TYPE), 6)
	assert_eq(main.ships.pool_size(ShipPool.ALLY_TYPE), 2)
	assert_eq(main.ships.pool_size(&"saturn_4_transport"), 1)
	assert_eq(main.ships.pool_size(&"brakiri_bokmai"), 1)
	assert_eq(main.ships.pool_size(), 11)
	assert_eq(_director().seed_value, SEED, "the request's seed")
	assert_eq(_director().plan.event(3).describe(), EncounterPlan.new(SEED, _director().plan.interval_s,
			_director().weights).event(3).describe(), "the same plan as a fresh one of that seed")


func test_a_raid_jumps_in_6_to_12_km_out_and_goes_for_the_player() -> void:
	main = await _make_main(true)
	var e: EncounterEvent = _raid(false)
	var opened: int = _director().jumps.opened
	assert_true(_director().start(e))
	var raiders: Array[Combatant] = _director().alive()
	assert_eq(raiders.size(), e.count())
	assert_gt(_director().jumps.opened, opened, "through a jump point")
	for c: Combatant in raiders:
		assert_eq(main.ships.type_of(c), ShipPool.DEFAULT_TYPE)
		assert_between(_range_from_player(c), 6000.0, 12000.0, "%s jumps in 6-12 km out" % c.display_name)
		var pilot := c.driver.brain as AiPilot
		assert_not_null(pilot, "an AI pilot")
		assert_eq(pilot.context.objective_name, "PLAYER", "sent at the player")
	# Out of the point's funnel first (M6-T22), each leaves it the way of its spawn's velocity, slowed down.
	var transits: VortexTransits = VortexTransits.of(main.world)
	for c: Combatant in raiders:
		var ticks: int = 0
		while transits.is_passing(c.ship) and ticks < 12 * 60:
			await get_tree().physics_frame
			ticks += 1
		assert_false(transits.is_passing(c.ship), "%s came out of its funnel" % c.display_name)
		assert_gt(c.ship.linear_velocity.dot((main.ship.global_position - c.ship.global_position).normalized()), 50.0,
				"flying at it")


func test_a_raid_comes_in_behind_a_carrier_that_then_jumps_back() -> void:
	# M6-T23: raiders cannot open a jump point; their carrier opens one, they come out with it, and it leaves through its own.
	# M10-T19: the carrier is the raiders' strike carrier; it stands off while the raid lasts, then calls its fighters back,
	# waits, and jumps out (M8-T08: once its drive has recharged).
	main = await _make_main(true)
	var carriers: CarrierJumps = CarrierJumps.attach(main.world)
	assert_eq(carriers.size(), EncounterDirector.CARRIERS, "the strike carriers are built with the pools, not in play (D22)")
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e))
	assert_eq(carriers.runs().size(), 1, "one carrier brings the whole raid")
	var run: CarrierRun = carriers.runs()[0]
	assert_eq(run.carrier.carrier_class(), CarrierPool.STRIKE_CARRIER, "the strike carrier")
	assert_eq(run.arrival.opener, run.carrier, "the carrier opened the point and holds it")
	assert_almost_eq(run.arrival.hold_range_m, run.carrier.jump_hold_range_m() + JumpVortex.flown_on_m(run.carrier), 1e-3,
			"held within its hull's own range from where it slows down")
	assert_gt(run.carrier.jump_hold_range_m(), (run.carrier.jump_anchor["position"] as Vector3).length(),
			"its range reaches the anchor it opens its departure at")
	assert_eq(run.fighters.size(), e.count(), "every raider comes through it")
	assert_eq(run.carrier.faction, Factions.RAIDERS)
	assert_eq(run.carrier.pads.docked_count(), 0, "beside it out of its point, as the raid's data says by default (Q29)")
	await _fly(60.0, func() -> bool: return run.state == CarrierRun.State.STANDOFF)
	assert_eq(run.state, CarrierRun.State.STANDOFF, "its fighters out, it stands off instead of leaving at once (Q30)")
	var departed: int = carriers.carriers_departed
	await _fly(10.0)
	assert_eq(carriers.carriers_departed, departed, "it stays while the raid lasts")
	run.options["wait_s"] = 2.0
	run.carrier.jump_drive.charge()  # as if its recharge had passed (M8-T08): it leaves by its own point, not the gate
	carriers.end_raid(run)
	await _fly(90.0, func() -> bool: return carriers.carriers_departed > departed)
	assert_eq(carriers.carriers_departed, departed + 1, "the raid over, the carrier jumped back through its own point")
	assert_eq(_director().jumps.opened, 2, "its arrival point and its departure point")
	assert_eq(carriers.free_count(), carriers.size(), "and is back in its pool")
	# Each raider docked in time, followed it through its point within the window, or was left behind (Q27, Q11).
	var accounted: Callable = func() -> int: return run.left_behind + run.recovered + run.followed
	await _fly(GateJump.FOLLOW_WINDOW_S + 5.0, func() -> bool: return accounted.call() == e.count())
	assert_eq(accounted.call(), e.count(), "each raider docked, followed it or was left behind")
	await _fly(JumpCapability.OWN_DEPARTURE_HOLD_S + CarrierJumps.DEPARTURE_KEEP_S + 0.5,
			func() -> bool: return _director().jumps.collapses > 0)
	assert_eq(_director().jumps.collapses, 1, "its departure point closed once the short hold for its craft was over")
	assert_eq(_director().jumps.collapse_kills, 0, "with nothing in it")
	for c: Combatant in _director().alive():
		assert_false(c.damageable.hull.destroyed, "%s flies on" % c.display_name)


func test_a_raid_can_come_in_docked_on_its_carrier_and_is_launched_at_its_target() -> void:
	# M10-T19, Q29: by the raid's data its fighters ride in on the carrier's cradles; launched, each pilot flies its raid.
	main = await _make_main(true)
	var carriers: CarrierJumps = CarrierJumps.attach(main.world)
	_director().carrier_options = {"arrival": "docked"}
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e))
	var run: CarrierRun = carriers.runs()[0]
	assert_eq(run.carrier.pads.docked_count(), e.count(), "every raider is on a cradle")
	assert_eq(_director().alive().size(), e.count(), "and still the encounter's own")
	await _fly(60.0, func() -> bool: return run.state == CarrierRun.State.STANDOFF)
	assert_eq(run.state, CarrierRun.State.STANDOFF)
	assert_eq(run.carrier.pads.docked_count(), 0, "all launched")
	await _fly(8.0)
	for c: Combatant in _director().alive():
		assert_true(c.ship.is_visible_in_tree(), "%s is in play" % c.display_name)
		assert_false(c.driver.in_passage, "%s's pilot flies it again" % c.display_name)
		# A raid drawn for the station goes for it, any other for the player.
		var goal: Vector3 = main.ship.global_position
		if (c.driver.brain as AiPilot).context.objective_name == Station.DISPLAY_NAME:
			goal = main.far_props.station.global_position
		assert_gt(c.ship.linear_velocity.dot((goal - c.ship.global_position).normalized()), 50.0,
				"%s is on its way to its target" % c.display_name)
	assert_eq(run.carrier.damageable.hull.fraction(), 1.0, "nobody scraped the carrier")


func test_patrols_and_traffic_cruise_in_from_26_to_30_km_on_their_routes() -> void:
	main = await _make_main(true)
	assert_true(_director().start(_director().take_forced(&"patrol")))
	assert_true(_director().start(_director().take_forced(&"traffic")))
	var kinds: Dictionary = {}
	for c: Combatant in _director().alive():
		var type: StringName = main.ships.type_of(c)
		kinds[ShipCatalog.is_civilian(type)] = true
		assert_between(_range_from_player(c), 26000.0, 30000.0, "%s starts past the radar" % c.display_name)
		var path: BehaviourFollowPath = _director().ships.path_of(c)
		assert_not_null(path, "%s flies a route" % c.display_name)
		assert_gt(c.ship.linear_velocity.length(), 100.0, "%s is already cruising" % c.display_name)
		if ShipCatalog.is_civilian(type):
			assert_eq(c.targetable.broadcast_range_m, EncounterDirector.TRANSPONDER_M, "a civilian's transponder")
		else:
			assert_eq(c.faction, Factions.EARTH_ALLIANCE, "an allied patrol")
	assert_eq(kinds.size(), 2, "a patrol and traffic")


func test_a_bokmai_flies_with_the_pods_its_draw_gives() -> void:
	main = await _make_main(true)
	var e: EncounterEvent = _director().take_forced(&"traffic")
	e.trim(1)
	e.types[0] = &"brakiri_bokmai"
	e.cargo_pods[0] = 1
	assert_true(_director().start(e))
	var bokmai: Combatant = _director().alive()[0]
	assert_eq(main.ships.type_of(bokmai), &"brakiri_bokmai")
	assert_eq(bokmai.cargo_pods.count, 1, "one pod, as drawn")


func test_traffic_takes_another_civilian_hull_when_its_pool_is_spent() -> void:
	main = await _make_main(true)
	var e: EncounterEvent = _director().take_forced(&"traffic")
	e.trim(1)
	e.types[0] = &"narn_transport"  # not in the small pools file
	assert_true(_director().start(e))
	assert_true(ShipCatalog.is_civilian(main.ships.type_of(_director().alive()[0])), "a civilian hull with a free ship")


# --- releases --------------------------------------------------------------------------------------------------


func test_ships_go_back_to_their_pools_40_km_out_or_at_their_routes_end() -> void:
	main = await _make_main(true)
	assert_true(_director().start(_director().take_forced(&"patrol")))
	var ships: Array[Combatant] = _director().alive()
	assert_eq(ships.size(), 2)
	var far: Combatant = ships[0]
	var done: Combatant = ships[1]
	far.ship.reset_to(Transform3D(far.ship.global_basis, main.ship.global_position + Vector3(41000.0, 0.0, 0.0)))
	_director().ships.path_of(done).phase = BehaviourFollowPath.Phase.DONE
	_director().ships.check_releases()
	assert_eq(_director().alive_count(), 0, "both released")
	assert_eq(_director().ships.released_count, 2)
	assert_eq(main.ships.in_use_count(), 0, "back in the pool")
	assert_eq(main.ships.free_count(ShipPool.ALLY_TYPE), 2)
	assert_eq(main.audio.engine_voices_of(far.ship), 0, "no engine voice left on a parked ship")
	assert_eq(main.audio.engine_voices_of(done.ship), 0)


func test_a_ship_still_near_and_on_its_route_stays() -> void:
	main = await _make_main(true)
	assert_true(_director().start(_raid(false)))
	var n: int = _director().alive_count()
	await _fly(2.5)
	assert_eq(_director().alive_count(), n, "raiders 6-12 km out stay")
	assert_gt(_director().ships.checks, 1, "checked meanwhile")


func test_a_destroyed_ship_leaves_the_encounters_at_once() -> void:
	main = await _make_main(true)
	assert_true(_director().start(_raid(false)))
	var n: int = _director().alive_count()
	var victim: Combatant = _director().alive()[0]
	victim.damageable.kill()
	await wait_physics_frames(2)
	assert_eq(_director().alive_count(), n - 1, "counted out of the cap the moment it dies")
