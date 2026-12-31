extends EncountersCase
## A free flight's start and what a loss does to it: Control welcomes the pilot at the hand-off the first raid counts
## from there, his killer is named, and the pause menu tallies the flight.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"

var said: Array[DialogBook.Line] = []


# From the front end's page: the ship starts by its hull's own launch.
func _start(ship: StringName) -> void:
	said.clear()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = SEED
	main.encounters = true
	main.encounter_pools_path = POOLS
	main.start_by_hull = true
	main.player_ship = ship
	add_child_autofree(main)
	await wait_physics_frames(2)
	main.services.radio.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: said.append(line))


func _text(id: StringName) -> String:
	return "\n".join(said.filter(func(line: DialogBook.Line) -> bool: return line.id == id).map(func(line: DialogBook.Line) -> String: return line.text))


func _welcomed() -> bool:
	return said.filter(func(line: DialogBook.Line) -> bool: return line.id == FreeFlightCalls.WELCOME).size() >= 2


func _status() -> String:
	var input: HudInput = main._build_hud_input()
	main.hud.extra_input.call(input)
	return input.status_line


# `by` lands a bolt on `victim` that finishes it.
func _shoot_down(victim: Combatant, by: Ship, side: StringName) -> void:
	victim.damageable.apply_hit(HitInfo.new(victim.ship.get_instance_id(), by.get_instance_id(), side, 1.0e9, victim.ship.global_position, Vector3.ZERO, 900.0))


func test_a_fighter_pilot_is_welcomed_at_the_hand_off_and_the_raid_counts_from_there() -> void:
	await _start(&"starfury_aurora")
	assert_true(main.services.controls_locked(), "on the rack")
	await _fly(3.0)
	assert_eq(said.size(), 0, "nothing said yet")
	assert_almost_eq(_director().next_in_s(), EncounterPlan.FIRST_S, 0.1, "the clock stands still")
	main.launches.skip()
	await _fly(30.0, _welcomed)
	assert_string_contains(_text(FreeFlightCalls.WELCOME), "You are clear of the station.")
	assert_false(_text(FreeFlightCalls.WELCOME).containsn("waypoint"), "where he goes is his own choice")
	assert_string_contains(_text(FreeFlightCalls.WELCOME), "Alpha Wing is standing by.")
	assert_false(_text(FreeFlightCalls.WELCOME).replace("{action:comms_menu}", "").contains("{"), "every word is filled in")
	assert_true(main.services.target_menu.waypoint.pick.is_empty(), "and none is set for him")
	assert_between(_director().next_in_s(), 25.0, 60.0)
	await _fly(75.0, func() -> bool: return not _director().events.is_free())
	assert_eq(_director().last_event.kind, &"raid", "within the first minute and a bit")


func test_a_big_ship_and_a_freighter_have_words_of_their_own() -> void:
	await _start(&"ea_omega")
	await _fly(30.0, _welcomed)
	assert_string_contains(_text(FreeFlightCalls.WELCOME), "You are clear to maneuver.")
	assert_string_contains(_text(FreeFlightCalls.WELCOME), "Our fighters are standing by.")
	assert_string_starts_with(_text(FreeFlightCalls.WELCOME), "%s, Babylon Control." % (main.ship as FlownCapital).ship_name)
	assert_string_starts_with((main.ship as FlownCapital).ship_name, "EAS ")
	remove_child(main)
	main.free()
	await _start(&"saturn_3_freighter")
	await _fly(60.0, _welcomed)
	assert_string_contains(_text(FreeFlightCalls.WELCOME), "Have a safe flight.")
	assert_string_contains(_text(FreeFlightCalls.WELCOME), "We will send fighters.")


func test_a_lost_pilot_reads_who_did_it_and_hears_of_the_next_ship_and_the_raid_is_lost() -> void:
	main = await _make_main(true, POOLS)
	main.services.radio.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: said.append(line))
	said.clear()
	assert_true(_director().start(_raid(false, 2)))
	var raider: Combatant = null
	await _fly(20.0, func() -> bool: return not _director().alive().is_empty() and not said.is_empty())
	raider = _director().alive()[0]
	_shoot_down(main.combatant, raider.ship, raider.faction)
	await wait_physics_frames(3)
	assert_eq(_status(), "DESTROYED BY %s" % raider.display_name.to_upper())
	assert_false(_director().events.is_free(), "the raiders wait for the next one")
	await _fly(20.0, func() -> bool: return not _text(FreeFlightCalls.LOSS).is_empty())
	assert_string_contains(_text(FreeFlightCalls.LOSS), "is down. A replacement is launching.")
	assert_eq(_text(FreeFlightCalls.RAID_OVER), "", "nobody says that he is clear")
	assert_has(Array(main.pause_menu.tally_source.call()), "Ships lost: 1")


func test_with_no_raid_to_come_control_promises_no_call_and_warns_of_none() -> void:
	for ship: StringName in [&"saturn_3_freighter", &"starfury_aurora"]:
		await _start(ship)
		if ship == &"starfury_aurora":
			_director().disable()
			main.launches.skip()
		else:
			Settings.set_value(&"encounters_enemy", false)
		await _fly(60.0, _welcomed)
		Settings.set_value(&"encounters_enemy", true)
		var said_all: String = _text(FreeFlightCalls.WELCOME)
		assert_string_contains(said_all, "{action:comms_menu}")
		assert_false(said_all.containsn("raider"), said_all)
		assert_false(said_all.contains("We will"), said_all)
		remove_child(main)
		main.free()


func test_a_lost_capital_is_called_by_its_name() -> void:
	await _start(&"ea_omega")
	await _fly(5.0)
	var ship_name: String = (main.ship as FlownCapital).ship_name
	main.combatant.damageable.kill()
	await _fly(30.0, func() -> bool: return not _text(FreeFlightCalls.LOSS).is_empty())
	assert_string_contains(_text(FreeFlightCalls.LOSS), "We have lost the %s." % ship_name)


func test_a_new_capital_stands_clear_of_the_last_ones_fire() -> void:
	await _start(&"ea_omega")
	await _fly(5.0)
	main.combatant.damageable.kill()
	await _fly(60.0, func() -> bool: return main.player_alive)
	assert_true(main.player_alive)
	await wait_physics_frames(2)
	var reach_m: float = (main.ship as FlownCapital).bounding_radius()
	var fires: ExplosionPool = ExplosionPool.of(main.services.effects)
	for slot: int in fires.live_slots():
		assert_gt(fires._global(fires._positions[slot]).distance_to(main.ship.global_position), reach_m, "no explosion at the new ship")
	await _fly(5.0)
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "nothing hurt it")


func test_the_tally_counts_his_kills_and_shows_in_the_pause_menu() -> void:
	main = await _make_main(true, POOLS)
	DebugConsole.flags.invulnerable = true
	assert_true(_director().start(_raid(false, 2)))
	await _fly(20.0, func() -> bool: return _director().alive().size() >= 2)
	var raiders: Array[Combatant] = _director().alive()
	_shoot_down(raiders[0], main.ship, main.combatant.faction)
	raiders[1].damageable.kill()
	await wait_physics_frames(3)
	assert_eq(Array(main.pause_menu.tally_source.call()), ["Kills: 1", "Ships saved: 0", "Objectives: 0 done, 0 failed", "Ships lost: 0"],
			"only what he destroyed himself")
	assert_eq(int(DebugConsole.registry.read("free_tally.kills")["value"]), 1)


func test_a_raid_on_the_station_is_five_to_eight_strong() -> void:
	var plan := EncounterPlan.new()
	plan.seed_value = SEED
	plan.station_raid_share = 1.0
	var most: int = 0
	for i: int in 200:
		var e: EncounterEvent = plan.event(i, &"raid")
		assert_between(e.count(), 5, 8)
		assert_between(plan.raid_count(i), 2, 6, "on a ship")
		most = maxi(most, e.count())
	assert_eq(most, 8)
	main = await _make_main(true, POOLS)
	_director().plan.station_raid_share = 1.0
	var raid: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + 3, &"raid")
	main.ship.global_position += Vector3(0.0, 60000.0, 0.0)
	await wait_physics_frames(2)
	assert_true(_director().start(raid))
	assert_eq(raid.count(), _director().plan.raid_count(raid.index), "it finds the station too far off and goes for a ship")
