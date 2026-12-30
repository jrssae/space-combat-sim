class_name TestSteps
extends GutTest
## Test fixture (M5-T38): the helpers every scene test used to copy, so a test file extends this instead. `_ticks` waits
## whole physics ticks, `_exec` runs one console line, `_console` also asserts it was a single statement.


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _exec(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _console(line: String) -> ConsoleResult:
	var results: Array[ConsoleResult] = DebugConsole.registry.execute(line)
	assert_eq(results.size(), 1, "one statement: " + line)
	return results[0]


## Changes the player's ship as the player does: the pause menu's Change ship page, `livery` stepped to ("" for the one kept), and the
## choice made while the game stands still.
func _pick_ship(main: Main, type: StringName, livery: String = "") -> void:
	main.pause_menu.open()
	var page: ShipListScreen = main.pause_menu.open_ship_change(type)
	for i: int in FreeFlightLivery.choices(type).size():
		if not livery.is_empty() and page.picked_livery() != livery:
			page.step_livery(1)
	assert_true(livery.is_empty() or page.picked_livery() == livery, "the page offers %s" % livery)
	assert_true(get_tree().paused)
	page.button_of(type).pressed.emit()
	assert_false(main.pause_menu.is_open(), "%s taken" % type)
	assert_eq(main.services.player_type(), type)
