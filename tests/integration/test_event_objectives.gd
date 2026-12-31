extends EncountersCase
## Free flight's events as objectives: each kind from the radio call that brings it to its end, in the target menu, the HUD's list and
## the pause menu alike, and none for ships that only pass or for a side that is the player's enemy.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"


func _events() -> FreeFlightEvents:
	return _director().events


func _objectives() -> FreeFlightObjectives:
	return _events().get_node("FreeFlightObjectives") as FreeFlightObjectives


func _start(pools_path: String = POOLS) -> void:
	main = await _make_main(true, pools_path)
	DebugConsole.flags.invulnerable = true


func _texts() -> PackedStringArray:
	var out := PackedStringArray()
	for objective: Dictionary in main.services.objectives.active():
		out.append(str(objective["text"]))
	return out


func _has_one() -> bool:
	return not main.services.objectives.active().is_empty()


# What the HUD draws now: its objective lines and its status line.
func _frame() -> HudFrame:
	var input: HudInput = main._build_hud_input()
	main.hud.extra_input.call(input)
	main.hud.final_input.call(input)
	return HudLayout.compute(input)


func _status() -> String:
	var input: HudInput = main._build_hud_input()
	main.hud.extra_input.call(input)
	return input.status_line


func _capital(id: String, done: Callable = _has_one, seconds: float = 60.0) -> CapitalEncounters:
	var said: ConsoleResult = _run("encounters force capital %s" % id)
	assert_true(said.ok, "%s: %s" % [id, said.text()])
	await _fly(seconds, done)
	return _director().capital


# A civilian of the encounters' own, 8 km off.
func _civilian() -> Combatant:
	var e: EncounterEvent = _director().take_forced(&"traffic")
	e.trim(1)
	e.positions[0] = Vector3(0.0, 0.0, -8000.0)
	e.velocities[0] = Vector3(20.0, 0.0, 0.0)
	assert_true(_director().start(e))
	return _director().alive()[-1]


# The player flies `off` beside `ship`.
func _beside(ship: Node3D, off: Vector3 = Vector3(0.0, 2500.0, 0.0)) -> void:
	main.ship.global_position = TierDirector.flying_position(ship) + off
	main.ship.linear_velocity = main.world.rest_velocity()


func _calls_out(c: Combatant) -> void:
	assert_true(main.services.standing._call("under_fire", c.targetable))
	main.services.standing.maydays.called(StandingMaydays.Civilian.new(c.targetable, 1, 1.0, true), SimClock.now())


func test_a_cruiser_that_asks_for_support_is_an_objective_everywhere_until_it_has_won() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("picket_attacked")
	var cruiser: CapitalShip = capital.groups[0].live_capitals()[0]
	var wanted: String = "SUPPORT %s" % cruiser.targetable.display_name.to_upper()
	assert_eq(_texts(), PackedStringArray([wanted]))
	assert_eq(_frame().objective_lines.size(), 1, "the HUD's list")
	assert_eq(_frame().objective_lines[0]["text"], wanted)
	assert_eq(ObjectivesModel.content(main.objectives(), {})["lines"][0]["text"], wanted, "the pause menu's page")
	assert_eq(main.target_menu.open(), "")
	assert_eq(main.target_menu.menu.count(TargetCategories.Category.OBJECTIVES), 1, "the target menu")
	main.target_menu.close()
	var entry: Dictionary = main.services.objectives.targets()[0]
	assert_eq(int(entry["target_id"]), cruiser.targetable.get_instance_id())
	assert_almost_eq(entry["position"] as Vector3, TierDirector.flying_position(cruiser), Vector3.ONE)
	main.target_menu.waypoint.set_pick(String(entry["label"]), int(entry["target_id"]))
	var thanks: Array[String] = _thanks()
	_beside(cruiser)
	await _fly(1.5)
	capital._decided(CapitalEventStory.WON)
	assert_eq(_texts().size(), 0)
	assert_eq(_status(), "OBJECTIVE COMPLETE: %s" % wanted)
	assert_true(main.target_menu.waypoint.pick.is_empty(), "its waypoint goes with it")
	await _fly(7.0)
	assert_ne(_status(), "OBJECTIVE COMPLETE: %s" % wanted)
	await _fly(20.0, func() -> bool: return not thanks.is_empty())
	assert_eq(thanks.size(), 1, "she thanks him")
	assert_string_contains(str(thanks), cruiser.targetable.display_name)


# The thanks on the radio from now on.
func _thanks() -> Array[String]:
	var out: Array[String] = []
	main.services.radio.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void:
		if line.id == &"standing_thanks":
			out.append(line.text))
	return out


func test_he_is_there_as_near_as_a_capital_encounter_counts_him_near() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("picket_attacked")
	_beside(capital.groups[0].live_capitals()[0], Vector3(0.0, CapitalEventData.NEAR_M - 400.0, 0.0))
	await _fly(1.5)
	capital._decided(CapitalEventStory.WON)
	assert_string_starts_with(_status(), "OBJECTIVE COMPLETE: ")


func test_a_fight_won_without_him_is_not_his_and_near_its_enemy_he_is_in_it() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("picket_attacked")
	assert_true(_has_one())
	var thanks: Array[String] = _thanks()
	capital._decided(CapitalEventStory.WON)
	assert_false(_has_one())
	await _fly(12.0)
	assert_false(_status().begins_with("OBJECTIVE"), _status())
	assert_eq(thanks.size(), 0)
	capital.clear()
	await _capital("picket_attacked", func() -> bool:
		return _has_one() and _director().capital.groups[1].state == FleetGroup.State.HERE)
	_beside(capital.groups[1].live_capitals()[0], Vector3(0.0, 3000.0, 0.0))
	await _fly(1.5)
	capital._decided(CapitalEventStory.WON)
	assert_string_starts_with(_status(), "OBJECTIVE COMPLETE: ")


func test_an_end_the_encounter_speaks_of_itself_brings_no_thanks_on_top() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("limping_in")
	_beside(capital.groups[0].live_capitals()[0])
	await _fly(2.0)
	var thanks: Array[String] = _thanks()
	capital._decided(CapitalEventStory.WON)
	assert_string_starts_with(_status(), "OBJECTIVE COMPLETE: ")
	await _fly(20.0)
	assert_eq(thanks, [] as Array[String])


func test_a_ship_he_brought_home_counts_as_saved_once_it_has_docked() -> void:
	await _start()
	var civilian: Combatant = _civilian()
	_calls_out(civilian)
	await _fly(20.0, _has_one)
	_beside(civilian.ship, Vector3(0.0, 800.0, 0.0))
	await _fly(1.5)
	main.services.ships.release(civilian)  # as the bay does with a ship inside
	await _fly(3.0, func() -> bool: return _events().is_free())
	assert_string_starts_with(_status(), "OBJECTIVE COMPLETE: PROTECT ")
	assert_has(Array(main.pause_menu.tally_source.call()), "Ships saved: 1")


func test_a_liner_that_raiders_have_stopped_for_good_fails_it() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("limping_in")
	var ship: CapitalShip = capital.groups[0].live_capitals()[0]
	ship.set_meta(StoppedShips.LOST_META, true)
	await _fly(3.0, func() -> bool: return not _has_one())
	assert_eq(capital.story.outcome, CapitalEventStory.LOST)
	assert_string_starts_with(_status(), "OBJECTIVE FAILED: ESCORT ")


func test_it_comes_with_the_radio_call_and_not_before() -> void:
	await _start()
	var before: Array[bool] = [false]
	var heard: Array[bool] = [false]
	main.services.radio.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void:
		heard[0] = heard[0] or line.text.contains("Request escort"))
	await _capital("limping_in", func() -> bool:
		before[0] = before[0] or (_has_one() and not heard[0])
		return _has_one())
	assert_true(heard[0])
	assert_false(before[0])
	assert_true(_texts()[0].begins_with("ESCORT "), str(_texts()))


func test_the_cruiser_lost_fails_it() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("limping_in")
	for ship: CapitalShip in capital.groups[0].live_capitals():
		ship.damage.scuttle()
	assert_eq(main.services.objectives.targets().size(), 0, "nothing to point at")
	await _fly(5.0, func() -> bool: return not _has_one())
	assert_string_starts_with(_status(), "OBJECTIVE FAILED: ESCORT ")


func test_ships_that_only_pass_are_none() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("omega_patrol", func() -> bool:
		return _director().capital.groups[0].state == FleetGroup.State.HERE)
	assert_eq(capital.groups[0].state, FleetGroup.State.HERE)
	await _fly(5.0)
	assert_false(_has_one())
	for event: Dictionary in capital.data["events"]:
		var passes: bool = (event["sides"] as Array).all(func(s: Dictionary) -> bool:
			return [CapitalEventData.PASS, CapitalEventData.CHECK].has(s["does"]) or s["does"] == CapitalEventData.STAND and s["poses_as"] == &"")
		if passes:
			assert_true((event["objective"] as Dictionary).is_empty(), event["id"])
		elif (event["sides"] as Array).size() == 2:
			assert_false((event["objective"] as Dictionary).is_empty(), event["id"])


func test_no_objective_for_a_side_he_is_the_enemy_of() -> void:
	await _start()
	main.services.standing.turn(Factions.EARTH_ALLIANCE)
	var capital: CapitalEncounters = await _capital("picket_attacked", func() -> bool:
		return _director().capital.groups[0].state == FleetGroup.State.HERE)
	await _fly(3.0)
	assert_eq(capital.groups[0].state, FleetGroup.State.HERE)
	assert_false(_has_one())


func test_turning_on_them_fails_it() -> void:
	await _start()
	await _capital("picket_attacked")
	assert_true(_has_one())
	main.services.standing.turn(Factions.EARTH_ALLIANCE)
	await _fly(2.0)
	assert_false(_has_one())
	assert_string_starts_with(_status(), "OBJECTIVE FAILED: ")


func test_a_false_distress_call_is_answered_by_coming() -> void:
	await _start()
	var capital: CapitalEncounters = await _capital("false_distress")
	assert_true(_texts()[0].begins_with("ASSIST "), str(_texts()))
	var at: Vector3 = main.services.objectives.targets()[0]["position"]
	main.ship.global_position = at + Vector3(1500.0, 0.0, 0.0)
	main.ship.linear_velocity = main.world.rest_velocity()
	await _fly(5.0, func() -> bool: return not _has_one())
	assert_true(capital.story.near)
	assert_string_starts_with(_status(), "OBJECTIVE COMPLETE: ASSIST ")


func test_a_raid_on_the_station_and_a_mayday_in_it_are_two_objectives_the_nearest_first() -> void:
	await _start()
	var civilian: Combatant = _civilian()
	assert_true(_run("traffic raid 3").ok)
	await _fly(20.0, _has_one)
	assert_eq(_texts(), PackedStringArray(["DEFEND BABYLON 5"]))
	_calls_out(civilian)
	await _fly(20.0, func() -> bool: return _texts().size() == 2)
	assert_eq(_events().open.size(), 1, "the mayday is no second event")
	var protect: String = "PROTECT %s" % civilian.display_name.to_upper()
	assert_true(_texts().has(protect), str(_texts()))
	main.ship.global_position = civilian.ship.global_position + Vector3(0.0, 800.0, 0.0)
	await _fly(1.5)
	assert_eq(_texts()[0], protect, "he is beside it")
	assert_eq(main.services.objectives.targets().size(), 2)
	civilian.damageable.kill()
	await _fly(2.0)
	assert_eq(_texts(), PackedStringArray(["DEFEND BABYLON 5"]))
	assert_eq(_status(), "OBJECTIVE FAILED: %s" % protect)
	main.services.standing.struck_foe_s = SimClock.now()  # he has hit a raider
	_events().end(_events().now(), FreeFlightEvent.WON)
	assert_false(_has_one())
	await _fly(6.0)
	assert_eq(_status(), "OBJECTIVE COMPLETE: DEFEND BABYLON 5", "one line after the other")


func test_a_mayday_with_nothing_else_going_on_is_an_event_that_ends_when_the_ship_is_left_alone() -> void:
	await _start()
	var civilian: Combatant = _civilian()
	_calls_out(civilian)
	await _fly(20.0, _has_one)
	assert_eq(_events().now().kind, FreeFlightEvent.MAYDAY)
	assert_eq(_events().now().subject, civilian.targetable)
	main.ship.global_position = civilian.ship.global_position + Vector3(0.0, 2000.0, 0.0)
	await _fly(CivilianWatch.CALM_S + 5.0, func() -> bool: return _events().is_free())
	assert_true(_events().is_free())
	assert_string_starts_with(_status(), "OBJECTIVE COMPLETE: PROTECT ")


func test_what_ends_well_without_him_is_not_his_to_complete() -> void:
	await _start()
	_calls_out(_civilian())
	await _fly(20.0, _has_one)
	await _fly(CivilianWatch.CALM_S + 5.0, func() -> bool: return _events().is_free())
	assert_true(_events().is_free())
	assert_false(_has_one())
	assert_false(_status().begins_with("OBJECTIVE"), _status())


func test_a_mayday_in_a_lost_event_is_not_failed_while_its_ship_lives() -> void:
	await _start()
	var civilian: Combatant = _civilian()
	assert_true(_run("traffic raid 3").ok)
	_calls_out(civilian)
	await _fly(25.0, func() -> bool: return _texts().size() == 2)
	var said: int = _objectives().notes.size()
	_events().end(_events().now(), FreeFlightEvent.LOST)
	assert_eq(_objectives().notes.slice(said).map(func(note: Dictionary) -> String: return note["text"]), ["OBJECTIVE FAILED: DEFEND BABYLON 5"])


func test_a_mayday_whose_time_runs_out_ends_without_a_word() -> void:
	await _start()
	var civilian: Combatant = _civilian()
	_calls_out(civilian)
	await _fly(20.0, _has_one)
	_events().now().most_s = 0.0
	await _fly(2.0, func() -> bool: return _events().is_free())
	assert_true(_events().is_free())
	assert_false(_has_one())
	assert_false(_status().begins_with("OBJECTIVE"), _status())


func test_a_protected_ship_that_leaves_play_leaves_no_target_behind() -> void:
	await _start()
	var civilian: Combatant = _civilian()
	assert_true(_run("traffic raid 3").ok)
	_calls_out(civilian)
	await _fly(25.0, func() -> bool: return _texts().size() == 2)
	assert_eq(_texts().size(), 2)
	_director().release_all()
	assert_eq(main.services.objectives.targets().size(), 1)
	await _fly(2.0)
	assert_eq(_texts(), PackedStringArray(["DEFEND BABYLON 5"]))


func test_the_console_drops_them_without_a_word() -> void:
	await _start()
	assert_true(_run("traffic raid 3").ok)
	await _fly(20.0, _has_one)
	assert_true(_run("encounters clear").ok)
	assert_false(_has_one())
	assert_false(_status().begins_with("OBJECTIVE"))


func test_objectives_are_green_as_the_hud_and_their_labels_stay_inside_the_ring() -> void:
	assert_eq(TargetCategories.COLORS[TargetCategories.Category.OBJECTIVES], Factions.HUD_LINE_COLOR)
	for size: Vector2 in [Vector2(1920.0, 1080.0), Vector2(1280.0, 720.0), Vector2(960.0, 540.0)]:
		_check_labels_stand_between_hub_and_rim(size)


# The longest names on rings of every size: each line of them whole, off the hub, inside the rim and on its own side of the ring.
func _check_labels_stand_between_hub_and_rim(size: Vector2) -> void:
	var s: float = RadialLayout.outer_radius(size) / RadialLayout.OUTER_PX
	for count: int in range(1, 9):
		for i: int in count:
			var middle: Vector2 = RadialLayout.label_pos(Vector2.ZERO, RadialLayout.label_radius(size), i, count)
			for label: String in ["BABYLON 5 CARGO BAY", "NAV 1"]:
				var said: String = ""
				for row: Array in RadialMenuView.label_rows(HudPainter.font(), size, label, "12.34 km", middle, s, RadialMenuView.label_room(size, count)):
					var what: String = "%s, %d of %d at %s" % [row[0], i, count, size]
					var letters: Rect2 = (row[3] as Rect2).grow_individual(0.0, -float(row[1]) * 0.2, 0.0, -float(row[1]) * 0.2)
					var nearest: Vector2 = Vector2.ZERO.clamp(letters.position, letters.end)
					assert_gt(nearest.length(), RadialLayout.inner_radius(size), "off the hub: " + what)
					assert_lt(letters.position.abs().max(letters.end.abs()).length(), RadialLayout.outer_radius(size), "inside the rim: " + what)
					if absf(middle.x) > 1.0:
						assert_gt(letters.position.x * signf(middle.x), 0.0, "on its side: " + what)
						assert_gt(letters.end.x * signf(middle.x), 0.0, "on its side: " + what)
					said += " " + str(row[0])
				assert_string_contains(said, label, "not cut")
