extends MissionTestCase
## The escort template's own test; a copy keeps its shape and renames `escort`. `test_every_mission.gd` already plays the
## mission dry and skipped to success, so test here what is particular to it.

const ID: StringName = &"escort"


func test_the_first_wave_comes_at_the_freighter_and_a_skip_ends_in_success() -> void:
	await fly(ID, 1)
	await goto(&"wave_one")
	assert_true(journal_has("spawn RAIDER 1 raider_fighter"))
	assert_true(journal_has("send RAIDER 4 -> CALLIOPE"), "the whole wave goes for the freighter")
	await skip_to_end()
	assert_ended(true, "every primary objective done")


func test_losing_the_freighter_fails_it_with_controls_last_line() -> void:
	await fly(ID, 1)
	await goto(&"depart")
	assert_true(_ship("CALLIOPE").damageable.kill())
	await wait_for("the end", func() -> bool: return api().has_ended(), 30)
	assert_ended(false, "objective failed: escort")
	assert_eq(api().dialog.current.id, &"control_freighter_lost")


func _ship(ship_name: String) -> Combatant:
	for ship: Combatant in main.scenario_ships:
		if ship.display_name == ship_name:
			return ship
	return null
