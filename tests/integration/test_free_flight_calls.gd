extends EncountersCase
## What Babylon 5's Control tells a pilot in free flight: every raid's coming and its end, on whom it is, and the thanks of a ship he saved.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"

var said: Array[DialogBook.Line] = []


func _start() -> void:
	said.clear()
	main = await _make_main(true, POOLS)
	DebugConsole.flags.invulnerable = true
	main.services.radio.queue.started.connect(func(_ticket: int, line: DialogBook.Line) -> void: said.append(line))


func _events() -> FreeFlightEvents:
	return _director().events


# The last line said with `id`, "" for none.
func _line(id: StringName) -> String:
	for i: int in range(said.size() - 1, -1, -1):
		if said[i].id == id:
			return said[i].text
	return ""


func _objectives() -> Array[Dictionary]:
	return main.services.objectives.active()


# A civilian 8 km off, and a raid on it.
func _raid_on_civilian() -> Combatant:
	var e: EncounterEvent = _director().take_forced(&"traffic")
	e.trim(1)
	e.positions[0] = Vector3(0.0, 0.0, -8000.0)
	e.velocities[0] = Vector3(20.0, 0.0, 0.0)
	assert_true(_director().start(e))
	var civilian: Combatant = _director().alive()[-1]
	assert_true(_director().start(_raid(true)))
	return civilian


func test_a_raid_on_him_is_called_with_its_distance_and_is_no_objective() -> void:
	await _start()
	var e: EncounterEvent = _raid(false)
	assert_true(_director().start(e))
	await _fly(20.0, func() -> bool: return not _line(&"raid_call").is_empty())
	var said_km: int = int(_line(&"raid_call").get_slice("jumping in, ", 1))
	assert_almost_eq(float(said_km), main.world.universe_to_local(e.entry).distance_to(main.ship.global_position) / 1000.0, 1.0, "how far off")
	assert_string_contains(_line(&"raid_call"), "%d kilometers from you" % said_km)
	assert_string_contains(_line(&"raid_call"), "Raiders jumping in")
	assert_eq(_objectives().size(), 0)
	_events().end(_events().now(), FreeFlightEvent.WON)
	await _fly(20.0, func() -> bool: return not _line(&"raid_over").is_empty())
	assert_string_contains(_line(&"raid_over"), "You are clear")


func test_a_raid_on_a_civilian_names_it_and_asks_for_his_help() -> void:
	await _start()
	var civilian: Combatant = _raid_on_civilian()
	await _fly(20.0, func() -> bool: return not _objectives().is_empty())
	assert_string_contains(_line(&"raid_call"), "going after the %s, 8 kilometers from you" % civilian.display_name)
	assert_eq(_objectives()[0]["text"], "PROTECT %s" % civilian.display_name.to_upper())
	main.ship.global_position = civilian.ship.global_position + Vector3(0.0, 1500.0, 0.0)
	await _fly(1.5)
	_events().end(_events().now(), FreeFlightEvent.SAFE)
	await _fly(30.0, func() -> bool: return not _line(&"standing_thanks").is_empty())
	assert_string_contains(_line(&"raid_over"), "The %s is safe" % civilian.display_name)
	assert_ne(_line(&"standing_thanks"), "", "she thanks him")


func test_a_ship_saved_without_him_thanks_nobody() -> void:
	await _start()
	_raid_on_civilian()
	await _fly(20.0, func() -> bool: return not _objectives().is_empty())
	_events().end(_events().now(), FreeFlightEvent.SAFE)
	await _fly(20.0)
	assert_ne(_line(&"raid_over"), "")
	assert_eq(_line(&"standing_thanks"), "")
	assert_eq(_objectives().size(), 0)


func test_a_ship_left_adrift_is_not_called_destroyed_and_draws_no_second_raid() -> void:
	await _start()
	var civilian: Combatant = _raid_on_civilian()
	await _fly(20.0, func() -> bool: return not _objectives().is_empty())
	civilian.ship.adrift = true
	var stopped := StoppedShips.Entry.new()
	stopped.lost = true
	main.services.stopped_ships._entries[civilian.ship.get_instance_id()] = stopped
	await _fly(30.0, func() -> bool: return not _line(&"raid_over").is_empty())
	assert_string_contains(_line(&"raid_over"), "too late for the %s. She is adrift." % civilian.display_name)
	assert_null(_director()._raid_target(_raid(true)), "the next raid leaves her alone")


func test_a_raid_that_shot_him_down_is_lost_not_won() -> void:
	await _start()
	assert_true(_director().start(_raid(false)))
	var event: FreeFlightEvent = _events().now()
	await _fly(12.0)
	DebugConsole.flags.invulnerable = false
	main.services.player_died.emit()
	await _fly(3.0, func() -> bool: return _events().is_free())
	assert_eq(event.how, FreeFlightEvent.LOST)
	await _fly(12.0)
	assert_eq(_line(&"raid_over"), "", "his loss has a call of its own")


func test_control_has_no_word_for_a_renegade() -> void:
	await _start()
	main.services.standing.turn(Factions.EARTH_ALLIANCE)
	assert_true(_director().start(_raid(false)))
	await _fly(15.0)
	assert_eq(_line(&"raid_call"), "")
