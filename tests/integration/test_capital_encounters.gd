extends EncountersCase
## Free flight's capital encounters in the real scene: built ahead, one at a time, each side where it should be, gone afterward without
## a trace, and the smaller encounters' schedule as it is without them.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"


func _capital() -> CapitalEncounters:
	return _director().capital


func _start(on: bool = true) -> void:
	main = await _make_main(on, POOLS)
	DebugConsole.flags.invulnerable = true


func _is_here() -> bool:
	return _capital().groups.all(func(g: FleetGroup) -> bool: return g.state == FleetGroup.State.HERE)


func test_the_next_events_are_built_and_nobody_sees_them() -> void:
	await _start()
	assert_eq(_capital().built_ids().size(), CapitalEncounters.BUILT_AHEAD)
	assert_eq(_capital().phase, CapitalEncounters.Phase.WAITING)
	assert_between(_capital().due_in_s, 200.0, 361.0)
	assert_eq(CapitalFlight.attach(main.world).ships().filter(FleetGroup.is_in_play).size(), 0)
	for group: FleetGroup in main.services.fleets.groups:
		assert_true(group.is_parked())
		assert_eq(group.live_craft().size(), 0)


func test_the_smaller_encounters_come_as_without_them() -> void:
	await _start()
	var with_them: EncounterPlan = _director().plan
	var without := EncounterPlan.new(with_them.seed_value, with_them.interval_s, with_them.weights)
	without.civilian_types = with_them.civilian_types
	for i: int in 20:
		assert_eq(with_them.event(i).summary(), without.event(i).summary())
		assert_eq(with_them.gap_of(i), without.gap_of(i))
	var before: Array = [_director().next_index, _director().next_due_s]
	assert_true(_run("encounters force capital carrier_ambush").ok)
	assert_eq([_director().next_index, _director().next_due_s], before, "one of these moves none of those")


func test_one_at_a_time_far_from_the_station_and_gone_afterward() -> void:
	await _start()
	var said: ConsoleResult = _run("encounters force capital picket_attacked")
	assert_true(said.ok, "\n".join(said.lines))
	assert_false(_run("encounters force capital carrier_ambush").ok, "one at a time")
	assert_eq(_capital().groups.size(), 2)
	assert_string_contains(_capital().last_line, "kilometers from you")
	var station: Vector3 = main.services.far_props.station.global_position
	var raiders: FleetGroup = _capital().groups[1]
	assert_eq(raiders.faction, Factions.RAIDERS)
	assert_gt(raiders.local_of(main.world, Vector3.ZERO).distance_to(station), CapitalEventPlaces.HOSTILE_CLEAR_M)
	assert_eq(raiders.live_capitals().size(), 0, "still in hyperspace")
	await _fly(60.0, _is_here)
	assert_true(_is_here())
	assert_eq(raiders.live_capitals().size(), 2)
	assert_eq(_capital().groups[0].live_capitals().size(), 1)
	var ships: Array[CapitalShip] = raiders.hulls() + _capital().groups[0].hulls()
	var fields: int = MineField.fields.size()
	assert_true(_run("encounters clear").ok)
	await wait_physics_frames(3)
	for ship: CapitalShip in ships:
		assert_false(ship.visible, "out of play")
	assert_eq(_capital().phase, CapitalEncounters.Phase.WAITING)
	assert_between(_capital().due_in_s, 400.0, 800.0)
	assert_eq(_capital().built_ids().size(), CapitalEncounters.BUILT_AHEAD, "another is built in its place")
	assert_eq(MineField.fields.size(), fields)
	assert_eq(main.services.ships.alive(&"raider_fighter").size(), _director().alive_of(&"raid"), "their fighters are back in the pool")
	await _fly(FleetRelease.FREE_AFTER_S + 2.0)
	for ship: Variant in ships:
		assert_false(is_instance_valid(ship), "freed")


func test_a_convoy_comes_through_the_gate() -> void:
	await _start()
	assert_string_contains(_run("encounters force capital nova_convoy").text(), "within 25 km", "the gate is out of sight")
	var gate: Transform3D = main.services.gates.gate().arrival_transform()
	main.ship.global_position = gate.origin - gate.basis.z * CapitalEventPlaces.GATE_OUT_M + gate.basis.y * 12000.0
	var said: ConsoleResult = _run("encounters force capital nova_convoy")
	assert_true(said.ok, said.text())
	var convoy: FleetGroup = _capital().groups[0]
	assert_eq(convoy.arrive, FleetData.GATE)
	await _fly(150.0, func() -> bool: return convoy.live_capitals().size() == 1 and convoy.live_craft().size() == 3)
	assert_eq(convoy.live_capitals().size(), 1, "the dreadnought is through")
	assert_eq(convoy.live_craft().size(), 3, "and the freighters")
	assert_eq(convoy.points_opened, 0)


func test_fighters_may_follow_a_carrier_whose_encounter_is_over() -> void:
	await _start()
	assert_true(_run("encounters force capital renegade_hunter").ok)
	await _fly(60.0, _is_here)
	var ship: CapitalShip = _capital().groups[0].hulls()[0]
	assert_gt(ship.hangar.launch_wing(0), 0)
	await _fly(120.0, func() -> bool: return ship.hangar.craft_out().size() >= 2)
	assert_false(ship.hangar.craft_out().is_empty(), "its fighters are out")
	FleetSpawner.attach(main.services).leave(_capital().groups[0])
	await _fly(240.0, func() -> bool: return not ship.visible)
	assert_false(ship.visible, "through its point")
	_run("encounters clear")
	await _fly(FleetRelease.FREE_AFTER_S - 5.0)
	assert_true(is_instance_valid(ship), "kept while its fighters may be on their way")
	await _fly(10.0)
	assert_false(is_instance_valid(ship))


func test_a_passing_ship_steams_by_and_leaves() -> void:
	await _start()
	assert_true(_run("encounters force capital minbari_passage").ok)
	await _fly(200.0, func() -> bool: return _is_here() and _capital().groups[0].closing == null)
	await _fly(30.0)
	var ship: CapitalShip = _capital().groups[0].capitals[0]
	assert_almost_eq((TierDirector.flying_velocity(ship) - main.world.rest_velocity()).length(), CapitalEventActs.PASS_MPS, 15.0)
	_capital()._phase_s = float(_capital().event["stay_s"])
	await _fly(2.0)
	assert_eq(_capital().phase, CapitalEncounters.Phase.LEAVING)
	await _fly(280.0, func() -> bool: return _capital().phase == CapitalEncounters.Phase.WAITING)
	assert_eq(_capital().phase, CapitalEncounters.Phase.WAITING, "it is gone")
	assert_eq(_capital().begun, 1)


func test_a_trap_is_mined_and_the_mines_go_with_it() -> void:
	await _start()
	assert_true(_run("encounters force capital brothers_in_arms").ok)
	await _fly(60.0, _is_here)
	var trap: FleetGroup = _capital().groups[1]
	assert_eq(trap.minefields.size(), 1)
	assert_gt(trap.minefields[0].alive_count(), 30)
	assert_eq(trap.minefields[0].faction_of(0), &"renegades")
	assert_eq(_capital().groups[0].minefields.size(), 0)
	_run("encounters clear")
	await wait_physics_frames(3)
	assert_eq(MineField.fields.filter(func(f: MineField) -> bool: return f.placed).size(), 0)


func test_a_shadow_vessel_fades_in() -> void:
	await _start()
	assert_true(_run("encounters force capital black_ship").ok)
	var vessel: FleetGroup = _capital().groups[1]
	assert_eq(vessel.arrive, FleetSpawner.FADE)
	await _fly(30.0, func() -> bool: return vessel.state == FleetGroup.State.HERE)
	assert_gte(PhaseTransit.attach(main.world).stage_of(vessel.capitals[0]), 0, "still faint")
	await _fly(40.0, func() -> bool: return PhaseTransit.of(main.world).stage_of(vessel.capitals[0]) < 0)
	assert_eq(PhaseTransit.of(main.world).stage_of(vessel.capitals[0]), -1, "whole")
	assert_eq(vessel.points_opened, 0)
	var hangar: CapitalHangar = vessel.capitals[0].hangar
	assert_eq(hangar.fighters_aboard() + hangar.queued_count() + hangar.out_count(), 6, "with its six fighters")


func test_a_switch_that_is_off_keeps_its_events_away() -> void:
	await _start()
	var was: bool = Settings.get_value(&"encounters_enemy")
	Settings.set_value(&"encounters_enemy", false)
	for each: Dictionary in _capital()._open_events():
		assert_ne(each["switch"], &"raid")
	Settings.set_value(&"encounters_enemy", was)


func test_built_events_switched_off_make_way_for_those_still_on() -> void:
	await _start()
	var capital: CapitalEncounters = _capital()
	var was: bool = Settings.get_value(&"encounters_enemy")
	for built: Dictionary in capital._built:
		built["event"] = (built["event"] as Dictionary).merged({"switch": &"raid"}, true)
	Settings.set_value(&"encounters_enemy", false)
	assert_false(capital._open_events().is_empty(), "other kinds are still on")
	capital._start_any()
	assert_true(capital._built.any(func(b: Dictionary) -> bool: return b["event"]["switch"] != &"raid"), "one of those is built")
	Settings.set_value(&"encounters_enemy", was)


func test_an_event_comes_when_it_is_due() -> void:
	await _start()
	_capital().due_in_s = 1.0
	await _fly(6.0, func() -> bool: return _capital().phase == CapitalEncounters.Phase.PLAYING)
	assert_eq(_capital().phase, CapitalEncounters.Phase.PLAYING)
	assert_true(_capital().ids().has(String(_capital().last_id)))
