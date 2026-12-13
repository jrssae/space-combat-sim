extends MissionTestCase
## The defend-a-point template's own test; a copy keeps its shape and renames `defend_point`. `test_every_mission.gd` already
## plays the mission dry and skipped to success, so test here what is particular to it.

const ID: StringName = &"defend_point"


func test_the_first_wave_goes_for_the_depot_and_a_skip_ends_in_success() -> void:
	await fly(ID, 1)
	await goto(&"wave_one")
	assert_true(journal_has("spawn RAIDER 1 raider_fighter"))
	assert_true(journal_has("send RAIDER 4 -> DEPOT"), "the whole wave goes for the depot")
	await skip_to_end()
	assert_ended(true, "every primary objective done")


func test_losing_the_depot_fails_it_with_controls_last_line() -> void:
	await fly(ID, 1)
	await goto(&"wave_one")
	assert_true(_ship("DEPOT").damageable.kill())
	await wait_for("the end", func() -> bool: return api().has_ended(), 30)
	assert_ended(false, "objective failed: defend")
	assert_eq(api().dialog.current.id, &"control_depot_lost")


func _ship(ship_name: String) -> Combatant:
	for ship: Combatant in main.scenario_ships:
		if ship.display_name == ship_name:
			return ship
	return null
