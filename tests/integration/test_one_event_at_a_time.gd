extends EncountersCase
## Free flight has one event at a time: raids, patrols, capital encounters and raids on the station wait for each other's end, the
## station's ordinary traffic waits for nobody, and every event ends.

const CAPITAL_POOLS: String = "res://tests/fixtures/encounters/capital.json"
## A long flight, encounter seconds: a few events each won after `WON_S`, and with GUT_FULL=1 an hour with nobody to win them.
const SHORT_S: float = 900.0
const LONG_S: float = 3600.0
const WON_S: float = 4.0
## As fast as the machine flies it.
const LONG_SPEED_UP: float = 16.0


func _events() -> FreeFlightEvents:
	return _director().events


func _due_now() -> void:
	_director().next_due_s = _director().elapsed_s
	_director().rest_until_s = 0.0


func test_nothing_scheduled_starts_during_an_event_but_traffic() -> void:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	assert_true(_director().start(_raid(false, 2)))
	assert_eq(_events().now().kind, FreeFlightEvent.RAID)
	_director().capital.due_in_s = 0.0
	_director().waiting = _raid(false, 2)
	await _fly(3.0)
	assert_eq(_events().begun, 1, "no raid and no capital encounter")
	assert_null(_director().waiting, "it does not stand in line")
	assert_true(_director().capital.is_due())
	assert_gt(_director().next_due_s, _director().elapsed_s)
	var traffic: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + 400, &"traffic")
	assert_true(_director().start_scheduled(traffic), "civilians go on")
	assert_eq(_events().begun, 1, "and are no event")
	var patrol: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + 401, &"patrol")
	patrol.trim(2)
	assert_true(_director().start_scheduled(patrol), "nor does a patrol wait")
	assert_eq(_director().last_event.kind, &"patrol")
	assert_eq(_events().begun, 1, "that passes by")
	assert_eq(_events().now().kind, FreeFlightEvent.RAID)


func test_a_patrol_that_passes_neither_holds_a_raid_back_nor_sets_a_pause() -> void:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	var patrol: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + 401, &"patrol")
	patrol.trim(2)
	_director().next_index = 3
	assert_true(_director().start_scheduled(patrol))
	assert_true(_events().is_free())
	assert_true(_director().may_begin())
	assert_lte(_director().next_due_s - _director().elapsed_s, EncounterPlan.PASSING_GAP_S)
	assert_true(_director().start(_raid(false, 2)))
	assert_eq(_events().begun, 1)


func test_the_pause_begins_when_the_event_is_over_and_what_was_due_comes_one_at_a_time() -> void:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	assert_true(_director().start(_raid(false, 2)))
	_director().capital._built.sort_custom(func(a: Dictionary, _b: Dictionary) -> bool: return CapitalEventData.is_fight(a["event"]))
	assert_true(CapitalEventData.is_fight(_director().capital._built[0]["event"]))
	_director().capital.due_in_s = 0.0
	await _fly(2.0)
	for c: Combatant in _director().alive():
		c.damageable.kill()
	await _fly(EncounterWatch.OUT_S + 5.0, func() -> bool: return _events().is_free())
	assert_true(_events().is_free(), "its raiders are beaten")
	assert_eq(_events().past[-1].how, FreeFlightEvent.WON)
	var pause_s: float = _director().rest_until_s - _director().elapsed_s
	assert_between(pause_s, 0.4 * _director().plan.interval_s, 1.6 * _director().plan.interval_s)
	await _fly(5.0)
	assert_eq(_events().begun, 1, "the capital encounter that was due waits for the pause too")
	_director().rest_until_s = _director().elapsed_s
	_director().next_due_s = _director().elapsed_s
	await _fly(5.0, func() -> bool: return not _events().is_free())
	assert_eq(_events().open.size(), 1)
	assert_eq(_events().now().kind, FreeFlightEvent.CAPITAL, "the one that was due first")


func test_a_capital_encounter_is_over_when_it_is_decided() -> void:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	assert_true(_run("encounters force capital picket_attacked").ok)
	var capital: CapitalEncounters = _director().capital
	assert_eq(_events().now().kind, FreeFlightEvent.CAPITAL)
	assert_eq(_events().now().subject, capital.groups[0].hulls()[0].targetable)
	_due_now()
	await _fly(60.0, func() -> bool: return capital.groups.all(func(g: FleetGroup) -> bool: return g.state == FleetGroup.State.HERE))
	assert_eq(_events().open.size(), 1)
	capital._decided(CapitalEventStory.WON)
	assert_true(_events().is_free())
	assert_eq(_events().past[-1].how, CapitalEventStory.WON)
	assert_ne(capital.phase, CapitalEncounters.Phase.WAITING, "its ships are about for a while yet")


func test_warships_that_only_pass_are_no_event() -> void:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	assert_true(_run("encounters force capital omega_patrol").ok)
	assert_eq(_director().capital.phase, CapitalEncounters.Phase.PLAYING)
	assert_true(_events().is_free())
	assert_true(_director().may_begin(), "a raid may come")
	_director().capital.clear()
	assert_true(_events().past.is_empty())
	assert_true(_director().is_quiet(), "and no pause follows")


func test_a_capitals_captain_has_a_fight_soon_and_raids_leave_it_room() -> void:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	var capital: CapitalEncounters = _director().capital
	assert_gt(capital.due_in_s, 200.0, "the pace of every other ship")
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await wait_physics_frames(3)
	assert_between(capital.due_in_s, 55.0, 120.0)
	assert_false(capital.leaves_room(), "a raid would hold it up")
	assert_false(_director().may_begin())
	capital.due_in_s = 0.0
	_director().rest_until_s = _director().elapsed_s + 100.0
	await _fly(5.0, func() -> bool: return capital.phase == CapitalEncounters.Phase.PLAYING)
	assert_eq(capital.phase, CapitalEncounters.Phase.PLAYING, "it waits for no pause")
	assert_true(CapitalEventData.is_fight(capital.event), "%s" % capital.event.get("id", ""))
	capital._decided(CapitalEventStory.WON)
	assert_between(capital.due_in_s, 180.0, 300.0, "the wait runs from when it is decided")
	assert_true(capital.leaves_room(), "raids may come between")


# The captain of an Omega, his first fight won.
func _captain() -> CapitalEncounters:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await wait_physics_frames(3)
	_director().next_due_s = INF  # no raids in this test
	return _director().capital


func test_ships_that_pass_do_not_hold_up_a_captains_next_fight() -> void:
	var capital: CapitalEncounters = await _captain()
	capital._wait_for_fight()
	assert_between(capital.due_in_s, 180.0, 300.0)
	assert_true(_run("encounters force capital omega_patrol").ok)
	var due_s: float = capital.due_in_s
	await _fly(20.0, func() -> bool: return capital.groups[0].state == FleetGroup.State.HERE)
	assert_lt(capital.due_in_s, due_s - 5.0, "the clock runs on")
	var passer: FleetGroup = capital.groups[0]
	capital._decided(CapitalEventStory.OVER)
	assert_lt(capital.due_in_s, due_s, "nor does its end set it anew")
	capital.due_in_s = 100.0
	assert_false(_director().may_begin(), "and a raid leaves the fight its room")
	capital.due_in_s = 0.0
	await _fly(3.0, func() -> bool: return not _events().is_free())
	assert_true(CapitalEventData.is_fight(capital.event), "a fight: %s" % capital.event.get("id", "none"))
	assert_false(capital.groups.has(passer))
	assert_eq(capital._leavers.count(), 1, "the patrol goes meanwhile")
	await _fly(90.0, func() -> bool: return passer.leaving)
	assert_true(passer.leaving)
	assert_true(_run("encounters clear").ok)
	assert_eq(capital._leavers.count(), 0)


func test_a_call_for_help_he_does_not_answer_does_not_hold_it_up_either() -> void:
	var capital: CapitalEncounters = await _captain()
	capital._wait_for_fight()
	assert_true(_run("encounters force capital false_distress").ok)
	assert_false(_events().is_free())
	capital.due_in_s = 1.0
	await _fly(5.0, func() -> bool: return capital.event.get("id", &"") != &"false_distress")
	assert_eq(_events().past[-1].how, CapitalEventStory.IGNORED)
	assert_true(CapitalEventData.is_fight(capital.event), "%s" % capital.event.get("id", ""))
	assert_eq(_events().open.size(), 1)


func test_with_the_fights_switched_off_one_passer_comes_and_the_clock_runs_anew() -> void:
	var capital: CapitalEncounters = await _captain()
	var was: Dictionary = {}
	for key: StringName in [&"encounters_enemy", &"encounters_allied"]:
		was[key] = Settings.get_value(key)
		Settings.set_value(key, false)
	capital.due_in_s = 0.0
	await _fly(10.0, func() -> bool: return capital.begun > 0)
	assert_eq(capital.begun, 1)
	assert_false(CapitalEventData.is_fight(capital.event), "%s" % capital.event.get("id", ""))
	assert_between(capital.due_in_s, 175.0, 300.0)
	await _fly(8.0)
	assert_eq(capital.begun, 1, "no other in its place")
	for key: StringName in was:
		Settings.set_value(key, was[key])


func test_a_fight_held_back_by_a_raid_leaves_a_moment_after_it() -> void:
	var capital: CapitalEncounters = await _captain()
	assert_true(_director().start(_raid(false, 2)))
	capital.due_in_s = 0.0
	await _fly(3.0)
	assert_eq(capital.phase, CapitalEncounters.Phase.WAITING, "the raid holds it back")
	for c: Combatant in _director().alive():
		c.damageable.kill()
	_events().end(_events().now(), FreeFlightEvent.WON)
	await _fly(CapitalEncounters.AFTER_EVENT_S - 3.0)
	assert_eq(capital.phase, CapitalEncounters.Phase.WAITING, "Control has just said that he is clear")
	await _fly(8.0, func() -> bool: return capital.phase == CapitalEncounters.Phase.PLAYING)
	assert_eq(capital.phase, CapitalEncounters.Phase.PLAYING)


func test_a_raid_is_named_after_what_it_goes_for() -> void:
	main = await _make_main(true)
	DebugConsole.flags.invulnerable = true
	assert_true(_director().start(_raid(true, 2)))
	assert_null(_events().now().subject, "no civilian is in reach")
	assert_string_contains(_events().now().summary(), "at the player")
	_events().clear()
	_director().release_all()
	main.ship.reset_to(Transform3D(Basis.IDENTITY, main.ship.global_position + Vector3(0.0, 60000.0, 0.0)))
	var raid: EncounterEvent = _raid(false, 2)
	raid.at_station = true
	assert_true(_director().start(raid))
	assert_eq(_events().now().kind, FreeFlightEvent.RAID, "Babylon 5 is too far off")
	assert_string_contains(_events().now().summary(), "at the player")


func test_a_fight_is_always_among_the_built_for_a_captain() -> void:
	var capital: CapitalEncounters = await _captain()
	assert_true(capital._built.any(capital._is_built_fight), str(capital.built_ids()))
	for built: Dictionary in capital._built.filter(capital._is_built_fight):
		capital._built.erase(built)
	assert_true(capital._start_any())
	assert_true(CapitalEventData.is_fight(capital.event))
	var fights: int = 0
	for index: int in range(1, 301):
		fights += 1 if CapitalEventData.passes_before(SEED, index, 2.0) else 0
	assert_between(fights, 120, 180, "ships that pass before every second fight")


func test_ships_that_never_come_or_never_leave_do_not_hold_the_next_ones_back() -> void:
	main = await _make_main(true, CAPITAL_POOLS)
	DebugConsole.flags.invulnerable = true
	assert_true(_run("encounters force capital picket_attacked").ok)
	var capital: CapitalEncounters = _director().capital
	capital._phase_s = float(capital.event["stay_s"]) + CapitalEncounters.ARRIVE_MOST_S
	capital._step_play()
	assert_eq(capital.phase, CapitalEncounters.Phase.WAITING, "still in hyperspace long after its time")
	assert_true(_events().is_free())
	assert_true(_run("encounters force capital carrier_ambush").ok)
	await _fly(60.0, func() -> bool: return capital.groups[0].state == FleetGroup.State.HERE)
	capital._turn_to(CapitalEncounters.Phase.LEAVING)
	capital._phase_s = CapitalLeavers.LEAVING_MOST_S
	capital._step_leaving()
	assert_eq(capital.phase, CapitalEncounters.Phase.WAITING, "still here long after the end")


func test_a_raid_on_the_station_is_an_event_and_the_console_says_what_it_forces() -> void:
	main = await _make_main(true, EncounterDirector.pools_file(&"free_flight"))
	DebugConsole.flags.invulnerable = true
	assert_true(_run("traffic raid 3").ok)
	assert_eq(_events().now().kind, FreeFlightEvent.STATION_RAID)
	assert_eq(_events().now().subject, main.services.far_props.station.targetable)
	var said: ConsoleResult = _run("encounters force raid")
	assert_true(said.ok, str(said.error))
	assert_string_contains("\n".join(said.lines), "forced")
	assert_eq(_events().open.size(), 2)
	assert_true(_run("encounters clear").ok)
	assert_true(_events().is_free())


func test_raiders_shot_down_on_their_way_do_not_keep_it_open() -> void:
	main = await _make_main(true)
	DebugConsole.flags.invulnerable = true
	var about: Array[Combatant] = []
	var raid: EncounterEvent = _raid(false, 2)
	assert_true(_director().start(raid))
	about.append_array(_director().ships_of(raid.index))
	var far_off := func() -> Vector3: return main.ship.global_position + Vector3(90000.0, 0.0, 0.0)
	var watch := EncounterWatch.new(main.services, func() -> Array[Combatant]: return about, far_off)
	assert_eq(watch.step(), &"")
	about.clear()
	assert_eq(watch.step(), &"")
	await _fly(EncounterWatch.OUT_S + 0.5)
	assert_eq(watch.step(), FreeFlightEvent.WON)


func test_a_raid_is_over_with_the_civilian_it_was_after() -> void:
	main = await _make_main(true)
	DebugConsole.flags.invulnerable = true
	var traffic: EncounterEvent = _director().take_forced(&"traffic")
	traffic.trim(1)
	traffic.positions[0] = Vector3(0.0, 0.0, -8000.0)
	assert_true(_director().start(traffic))
	var civilian: Combatant = _director().alive()[0]
	var raid: EncounterEvent = _raid(true, 2)
	raid.trim(2)
	assert_true(_director().start(raid))
	assert_eq(_events().now().subject, civilian.targetable)
	var goals := func() -> Array: return _director().ships_of(raid.index).map(
			func(c: Combatant) -> String: return (c.driver.brain as AiPilot).context.objective_name)
	assert_eq(goals.call(), [civilian.display_name, civilian.display_name], "both raiders are sent at it")
	civilian.damageable.kill()
	await _fly(3.0, func() -> bool: return _events().is_free())
	assert_true(_events().is_free())
	assert_eq(_events().past[-1].how, FreeFlightEvent.LOST)
	assert_eq(goals.call(), ["", ""], "and stay with it no longer")


func test_a_long_free_flight_never_has_two_events_and_never_stops_having_them() -> void:
	await _fly_long(5)


func test_another_long_free_flight() -> void:
	if not FullTests.enabled():
		pass_test("one seed is enough for the gate")
		return
	await _fly_long(6)


# Free flight with the shipped pools for `LONG_S` (or `SHORT_S`) of encounter time. The pauses between events are skipped: both clocks
# jump to the next thing due.
func _fly_long(seed_value: int) -> void:
	var full: bool = FullTests.enabled()
	main = await _make_main(true, EncounterDirector.pools_file(&"free_flight"), seed_value)
	DebugConsole.flags.invulnerable = true
	var director: EncounterDirector = _director()
	var most: Array[int] = [0]
	var free: Array[float] = [0.0, 0.0]  # when the last one ended, and the longest time without any
	var kinds: Dictionary[StringName, int] = {}
	_events().began.connect(func(event: FreeFlightEvent) -> void:
		most[0] = maxi(most[0], _events().open.size())
		kinds[event.kind] = kinds.get(event.kind, 0) + 1
		free[1] = maxf(free[1], director.elapsed_s - free[0]))
	_events().ended.connect(func(event: FreeFlightEvent) -> void:
		free[0] = director.elapsed_s
		gut.p("%6.0f s: %s" % [director.elapsed_s, event.summary()]))
	await _fly(INF, func() -> bool:
		if _events().is_free():
			var skip_s: float = director.next_due_s - director.elapsed_s - 1.0
			if director.waiting == null and skip_s > 0.0:
				director.elapsed_s += skip_s
				director.capital.due_in_s = maxf(director.capital.due_in_s - skip_s, 0.0)
		elif not full and _events().now().age_s() > WON_S:
			if _events().now().kind == FreeFlightEvent.CAPITAL:
				director.capital.clear()
			else:
				_events().end(_events().now(), FreeFlightEvent.WON)
		return director.elapsed_s >= (LONG_S if full else SHORT_S), LONG_SPEED_UP)
	assert_eq(most[0], 1, "never two at once")
	assert_gte(_events().begun, 7 if full else 5, "they keep coming: %s" % kinds)
	assert_gt(director.capital.begun, 0, "the big ones too")
	assert_true(not full or kinds.has(FreeFlightEvent.CAPITAL), "some of them with a fight")
	assert_true(kinds.has(FreeFlightEvent.RAID) or kinds.has(FreeFlightEvent.STATION_RAID))
	assert_lt(free[1], director.plan.interval_s * 8.0, "no long silence")
