extends EncountersCase
## Free-flight encounters, the pace: the cap and the clock, a fight with the civilian, the release check, the console,
## the load time and the three kind switches.


# --- the cap and the clock -------------------------------------------------------------------------------------


func test_an_event_that_would_pass_the_cap_waits_until_there_is_room() -> void:
	Settings.set_value(&"encounter_max_ships", 4)
	main = await _make_main(true)
	var first: EncounterEvent = _raid(false, 3)
	first.trim(3)
	assert_true(_director().start(first))
	_director().events.clear()  # over, but its raiders are about still
	_director().rest_until_s = 0.0
	var second: EncounterEvent = _raid(false, 2)
	second.trim(2)
	_director().waiting = second
	await wait_physics_frames(3)
	assert_eq(_director().alive_count(), 3, "3 + 2 would pass 4: the second waits")
	assert_eq(_director().waiting, second)
	assert_ne(DebugConsole.registry.read("encounters.waiting")["value"], "none", "the provider says so")
	assert_gt(_director()._try_in_s, 0.0, "tried again every second, not every tick")
	_director().release_all()
	await _fly(EncounterDirector.CHECK_S + 0.1)
	assert_null(_director().waiting, "it starts once there is room")
	assert_eq(_director().alive_count(), 2)


func test_a_held_event_whose_kind_is_switched_off_never_starts() -> void:
	# Council round 2 (N3): a raid held back by the cap is dropped when enemy encounters are switched off while it waits.
	var enemy: bool = bool(Settings.get_value(&"encounters_enemy"))
	Settings.set_value(&"encounter_max_ships", 4)
	main = await _make_main(true)
	var first: EncounterEvent = _raid(false, 3)
	first.trim(3)
	assert_true(_director().start(first))
	_director().events.clear()
	_director().rest_until_s = 0.0
	var held: EncounterEvent = _raid(false, 2)
	held.trim(2)
	_director().waiting = held
	await wait_physics_frames(3)
	assert_eq(_director().waiting, held, "held by the cap")
	Settings.set_value(&"encounters_enemy", false)
	_director().release_all()
	await wait_physics_frames(3)
	Settings.set_value(&"encounters_enemy", enemy)
	assert_ne(_director().waiting, held, "dropped, not started")
	for c: Combatant in _director().alive():
		assert_ne(c.faction, Factions.RAIDERS, "no raider came after the switch went off")


func test_an_event_bigger_than_the_cap_is_trimmed_to_it_when_nothing_else_is_in_play() -> void:
	Settings.set_value(&"encounter_max_ships", 4)
	main = await _make_main(true)
	var big: EncounterEvent = _raid(false, 5)
	assert_gt(big.count(), 4)
	assert_true(_director().start(big))
	assert_eq(_director().alive_count(), 4, "trimmed to the cap")


func test_events_come_on_sim_time() -> void:
	Settings.set_value(&"encounter_interval_s", 20.0)
	main = await _make_main(true)
	var plan: EncounterPlan = _director().plan
	assert_eq(plan.interval_s, 20.0, "the setting, read when they turn on")
	_director().elapsed_s = _director().next_due_s - 0.5
	await wait_physics_frames(3)
	assert_eq(_director().events_started, 0, "not yet")
	main.set_paused(true)
	await wait_physics_frames(60)
	assert_eq(_director().events_started, 0, "the pause stops the clock")
	main.set_paused(false)
	await _fly(0.6)
	assert_eq(_director().next_index, 1, "event 0 taken at its time")
	assert_true(_director().events_started == 1 or _director().waiting != null,
			"and started, or waiting for the small pools (a patrol of 4 or 6)")


func test_events_keep_their_pace_another_kind_standing_in_when_one_cannot_start() -> void:
	# Each event its gap after the last one's end (half to one and a half intervals), never held behind a spent pool.
	var stood_in: int = await _pace(PACE)
	assert_gt(stood_in, 0, "a patrol the two allies could not fly gave way to another kind")


func test_free_flight_keeps_the_pace_with_the_station_run_and_does_not_stall_at_the_cap() -> void:
	# The shipped pools: traffic on the station's run, raids for the station, the station's wing beside the patrols. What has flown off, or
	# joined the run, holds no slot under the cap, so nothing waits long once it is due. Each event is dropped a while after it began, as
	# if its raiders were beaten, so that many come.
	DebugConsole.flags.invulnerable = true
	Settings.set_value(&"encounter_interval_s", 20.0)
	main = await _make_main(true, EncounterDirector.pools_file(&"free_flight"))
	var director: EncounterDirector = _director()
	var waited: Array[float] = [0.0, 0.0]  # this wait, the longest
	var last_s: Array[float] = [director.elapsed_s]
	await _fly(240.0, func() -> bool:
		var dt: float = director.elapsed_s - last_s[0]
		last_s[0] = director.elapsed_s
		waited[0] = waited[0] + dt if director.waiting != null else 0.0
		waited[1] = maxf(waited[1], waited[0])
		if not director.events.is_free() and director.events.now().age_s() > 15.0:
			director.events.end(director.events.now(), FreeFlightEvent.WON)
		return false)
	assert_lt(waited[1], 40.0, "no event waits long once due (longest %.1f s)" % waited[1])
	assert_gt(main.traffic.alive_count(), 0, "the run is going")
	assert_gte(director.events.begun, 4, "events keep coming, never held behind the cap")
	assert_gt(main.traffic.encounter_count(), 0, "the run's civilians were about")


func test_a_patrol_demoted_mid_route_finishes_it_in_the_tier_and_is_released() -> void:
	# In a play-test seed 5's patrols passed the player, left the tier's radius and were never
	# released: a tier row's route mirror never moved, so its end (26 to 30 km out, inside the 40 km release) was never seen.
	# No raids: a patrol that turns to fight one finishes its route minutes later.
	var enemy: bool = bool(Settings.get_value(&"encounters_enemy"))
	Settings.set_value(&"encounters_enemy", false)
	DebugConsole.flags.invulnerable = true
	Settings.set_value(&"encounter_interval_s", 20.0)
	main = await _make_main(true, EncounterDirector.pools_file(&"free_flight"))
	var director: EncounterDirector = _director()
	var seen_near: Dictionary = {}  # a patrol ship flown in Jolt near the player at some point
	var last: Array[Dictionary] = [{}]  # each patrol ship's last look: [tier row, its row's range from the player]
	var released_in_tier: Array[String] = []
	var released: Array[int] = [director.ships.released_count]
	await _fly(360.0, func() -> bool:
		var now: Dictionary = {}
		for entry: Dictionary in director.ships.own:
			if entry["kind"] != &"patrol" or not is_instance_valid(entry["combatant"]):
				continue
			var c: Combatant = entry["combatant"]
			now[c] = [c.ship.is_tier_parked(), TierDirector.flying_position(c.ship).distance_to(main.ship.global_position)]
			if not c.ship.is_tier_parked():
				seen_near[c] = true
		var more_released: bool = director.ships.released_count > released[0]
		released[0] = director.ships.released_count
		for c: Combatant in last[0]:
			var look: Array = last[0][c]
			# Gone back to its pool (not destroyed) from the tier inside the 40 km release: for its route's end.
			if not now.has(c) and more_released and bool(look[0]) and seen_near.has(c) \
					and float(look[1]) < EncounterShips.RELEASE_M:
				released_in_tier.append(c.display_name)
		last[0] = now
		return not released_in_tier.is_empty())
	Settings.set_value(&"encounters_enemy", enemy)
	assert_false(released_in_tier.is_empty(), "a patrol that passed the player, was demoted mid-route, ended its route as a tier row and went back to its pool")


# Flies a fifth of the default interval until 11 events have started (the player shooting down raiders older than 15 s) and
# checks every gap; returns how many events another kind stood in for.
func _pace(pools_path: String) -> int:
	DebugConsole.flags.invulnerable = true
	Settings.set_value(&"encounter_interval_s", 20.0)
	main = await _make_main(true, pools_path)
	var director: EncounterDirector = _director()
	var stood_in: Array[int] = [0]
	var since: Array[float] = [0.0]  # the last raid's end, or the start of what passed after it
	var gaps: Array[float] = []  # from there to the next event
	director.event_started.connect(func(e: EncounterEvent) -> void:
		if e.kind != director.plan.scheduled(e.index).kind:
			stood_in[0] += 1
		if e.kind == &"raid":
			gaps.append(director.elapsed_s - since[0])
			since[0] = director.elapsed_s
		elif director.is_quiet():
			since[0] = director.elapsed_s)
	director.events.ended.connect(func(_event: FreeFlightEvent) -> void: since[0] = director.elapsed_s)
	await _fly(260.0, func() -> bool:
		if not director.events.is_free() and director.events.now().age_s() > 15.0:
			for c: Combatant in director.alive():
				if main.ships.type_of(c) == ShipPool.DEFAULT_TYPE and not c.damageable.hull.destroyed:
					c.damageable.kill()
		return gaps.size() >= 5 and stood_in[0] > 0)
	assert_gte(gaps.size(), 5, "events end and others come")
	var tick: float = 1.0 / 60.0
	for i: int in gaps.size():
		assert_between(gaps[i], 10.0 - tick, 30.0 + EncounterDirector.CHECK_S + 2.0 * tick, "the gap before event %d" % i)
	assert_null(director.waiting, "nothing held")
	return stood_in[0]


# --- the fight --------------------------------------------------------------------------------------------------


func test_raiders_sent_at_a_civilian_attack_it_and_a_patrol_engages_them() -> void:
	DebugConsole.flags.invulnerable = true
	main = await _make_main(true)
	var director: EncounterDirector = _director()
	# A Saturn 8 km out, drifting across; the player stays beyond the raiders' sensors.
	var traffic: EncounterEvent = director.take_forced(&"traffic")
	traffic.trim(1)
	traffic.types[0] = &"saturn_4_transport"
	traffic.positions[0] = Vector3(0.0, 0.0, -8000.0)
	traffic.velocities[0] = Vector3(20.0, 0.0, 0.0)
	traffic.routes[0] = PackedVector3Array([Vector3(20000.0, 0.0, -8000.0)])
	traffic.cruise_mps = 20.0
	assert_true(director.start(traffic))
	var saturn: Combatant = director.alive()[0]
	var raid: EncounterEvent = _raid(true, 2)
	raid.trim(2)
	for k: int in 2:  # beyond the Saturn, away from the player
		raid.positions[k] = Vector3(-60.0 + 120.0 * k, 0.0, -6500.0)
		raid.velocities[k] = Vector3(0.0, 0.0, 120.0)
	assert_true(director.start(raid))
	var raiders: Array[Combatant] = director.alive().filter(func(c: Combatant) -> bool:
		return main.ships.type_of(c) == ShipPool.DEFAULT_TYPE)
	assert_eq(raiders.size(), 2)
	for r: Combatant in raiders:
		assert_eq((r.driver.brain as AiPilot).context.objective_name, saturn.display_name, "sent at the civilian")
		assert_between(r.ship.global_position.distance_to(saturn.ship.global_position), 6000.0, 12000.0,
				"jumped in 6-12 km from it")
	# A patrol on a route over the Saturn.
	var patrol: EncounterEvent = director.take_forced(&"patrol")
	patrol.trim(2)
	for k: int in 2:
		patrol.positions[k] = Vector3(-2500.0, 0.0, -8000.0 + 150.0 * k)
		patrol.velocities[k] = Vector3(150.0, 0.0, 0.0)
		patrol.routes[k] = PackedVector3Array([Vector3(0.0, 0.0, -8000.0), Vector3(20000.0, 0.0, -8000.0)])
	patrol.cruise_mps = 150.0
	assert_true(director.start(patrol))
	var allies: Array[Combatant] = director.alive().filter(func(c: Combatant) -> bool:
		return main.ships.type_of(c) == ShipPool.ALLY_TYPE)
	var saturn_id: int = saturn.targetable.get_instance_id()
	var raider_ids: Array[int] = []
	for r: Combatant in raiders:
		raider_ids.append(r.targetable.get_instance_id())
	var seen: Dictionary = {"raider_on_saturn": false, "ally_on_raider": false}
	await _fly(120.0, func() -> bool:
		for r: Combatant in raiders:
			var pilot := r.driver.brain as AiPilot if r.driver != null else null
			if pilot != null and pilot.current != null and pilot.current.id == &"attack" and pilot.wanted_target_id == saturn_id:
				seen["raider_on_saturn"] = true
		for a: Combatant in allies:
			var pilot := a.driver.brain as AiPilot if a.driver != null else null
			if pilot != null and pilot.current != null and pilot.current.id == &"attack" \
					and raider_ids.has(pilot.wanted_target_id):
				seen["ally_on_raider"] = true
		return bool(seen["raider_on_saturn"]) and bool(seen["ally_on_raider"]))
	gut.p("fight: %s; Saturn hull %.0f %%" % [seen, 100.0 * saturn.damageable.hull.fraction()])
	assert_true(bool(seen["raider_on_saturn"]), "a raider attacks the civilian")
	assert_true(bool(seen["ally_on_raider"]), "the patrol engages the raiders")


# --- cost -------------------------------------------------------------------------------------------------------


func test_the_release_check_looks_only_at_the_directors_own_ships() -> void:
	main = await _make_main(true)
	assert_true(_director().start(_raid(false, 2)))
	var own: int = _director().alive_count()
	_director().ships.check_releases()
	assert_eq(_director().ships.check_work, own)
	# Ships in play that are not the encounters' cost the check nothing.
	var others: int = main.ships.free_count(ShipPool.DEFAULT_TYPE)
	for i: int in others:
		main.ships.acquire("OTHER %d" % (i + 1), main.world.to_universe(Vector3(0.0, 2000.0, -3000.0 - 100.0 * i)))
	assert_gt(main.ships.in_use_count(), own)
	_director().ships.check_releases()
	assert_eq(_director().ships.check_work, own, "the same work with %d more ships in play" % others)
	gut.p("release check: %d units for %d own ships, %d ships in play" % [_director().ships.check_work, own,
			main.ships.in_use_count()])


# --- console ----------------------------------------------------------------------------------------------------


func test_the_console_turns_them_on_forces_one_and_clears() -> void:
	main = await _make_main(false)
	var registry: ConsoleRegistry = DebugConsole.registry
	assert_false(_run("encounters force raid").ok, "refused while off")
	var on: ConsoleResult = _run("encounters on")
	assert_true(on.ok, str(on.error))
	assert_true(_director().pools_built, "on builds the pools")
	assert_eq(main.ships.pool_size(), 11)
	var forced: ConsoleResult = _run("encounters force traffic")
	assert_true(forced.ok, str(forced.error))
	assert_gt(int(registry.read("encounters.traffic")["value"]), 0)
	assert_eq(int(registry.read("encounters.next_index")["value"]), 0, "a forced event leaves the schedule alone")
	var next: ConsoleResult = _run("encounters next")
	assert_true(next.ok, str(next.error))
	assert_eq(int(registry.read("encounters.next_index")["value"]), 1, "the next one now (or waiting, if it does not fit)")
	assert_true(_director().events_started == 2 or _director().waiting != null)
	assert_true(_run("encounters status").ok)
	assert_true(_run("encounters clear").ok)
	assert_eq(int(registry.read("encounters.alive")["value"]), 0)
	assert_true(_run("encounters off").ok)
	assert_false(_director().on)


# --- load time --------------------------------------------------------------------------------------------------


func test_the_free_flight_load_time_with_encounters_on_is_recorded() -> void:
	var off_ms: int = await _load_ms(false)
	var on_ms: int = await _load_ms(true)
	gut.p("free flight load: encounters off %d ms, on %d ms (the pools: %d ms)" % [off_ms, on_ms, _director().build_ms])
	var pooled: int = 0
	for built: int in _director().capital.pool_before.values():
		pooled += built
	assert_eq(pooled, 87, "beside the craft of the capital encounters, the shipped pools: 20 raiders and 12 Starfuries on top of the station's raid and wing "
			+ "(12 of each), five of each hull that fits the docking tunnel and two of every other civilian hull (M7-T56), "
			+ "the Centauri shuttle and the Flyer among them (M10 Q97)")
	assert_gt(_director().build_ms, 0)


func _load_ms(encounters_on: bool) -> int:
	if main != null and is_instance_valid(main):
		remove_child(main)
		main.free()
	var m := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	m.input_source = FakeInputSource.new()
	m.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	m.encounters = encounters_on
	var t0: int = Time.get_ticks_msec()
	add_child_autofree(m)
	var ms: int = Time.get_ticks_msec() - t0
	main = m
	await wait_physics_frames(2)
	return ms


# --- the three switches --------------------------------------------------------------------------------------------


func _switch(civilian: bool, allied: bool, enemy: bool) -> void:
	Settings.set_value(&"encounters_civilian", civilian)
	Settings.set_value(&"encounters_allied", allied)
	Settings.set_value(&"encounters_enemy", enemy)


func test_the_director_never_starts_a_switched_off_kind() -> void:
	var backup: Array = [Settings.get_value(&"encounters_civilian"), Settings.get_value(&"encounters_allied"),
			Settings.get_value(&"encounters_enemy")]
	main = await _make_main(true)
	var started: Dictionary = {}
	for combo: Array in [[true, false, false], [false, true, false], [false, false, true], [true, true, false],
			[false, true, true], [true, false, true]]:
		_switch(combo[0], combo[1], combo[2])
		_director().sync_switches()
		_run("encounters clear")
		for i: int in 12:
			var e: EncounterEvent = _director().take_next()
			assert_true(_director().kind_on(e.kind), "%s is drawn with switches %s" % [e.kind, combo])
			if _director().start_scheduled(e):
				assert_true(_director().kind_on(_director().last_event.kind),
						"%s started with switches %s" % [_director().last_event.kind, combo])
			_run("encounters clear")
	_switch(false, false, false)
	assert_false(_run("encounters force raid").ok, "a switched-off kind cannot be forced")
	assert_false(_run("encounters next").ok, "all off: nothing comes")
	var before: int = _director().events_started
	await _fly(30.0)
	assert_eq(_director().events_started, before, "an empty sky stays empty")
	_switch(backup[0], backup[1], backup[2])


func test_the_console_flips_one_switch_at_a_time() -> void:
	var backup: bool = bool(Settings.get_value(&"encounters_enemy"))
	main = await _make_main(true)
	assert_true(_run("encounters off raid").ok)
	assert_false(bool(Settings.get_value(&"encounters_enemy")))
	assert_true(bool(Settings.get_value(&"encounters_allied")))
	assert_true(_director().on, "the director itself stays on")
	assert_true(_run("encounters on raid").ok)
	assert_true(bool(Settings.get_value(&"encounters_enemy")))
	Settings.set_value(&"encounters_enemy", backup)
