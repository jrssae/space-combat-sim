extends GutTest
## The Fleet sandbox page, driven as a pad and a keyboard drive it: Test scenarios opens it, a row steps with A, left and right, the
## Ship row opens the ship list, and Start asks for the fight that shows.

const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const JOY: Dictionary[StringName, JoyButton] = {
	&"ui_up": JOY_BUTTON_DPAD_UP, &"ui_down": JOY_BUTTON_DPAD_DOWN, &"ui_left": JOY_BUTTON_DPAD_LEFT, &"ui_right": JOY_BUTTON_DPAD_RIGHT,
	&"ui_accept": JOY_BUTTON_A, &"ui_cancel": JOY_BUTTON_B,
}
const KEYS: Dictionary[StringName, Key] = {
	&"ui_up": KEY_UP, &"ui_down": KEY_DOWN, &"ui_left": KEY_LEFT, &"ui_right": KEY_RIGHT, &"ui_accept": KEY_ENTER, &"ui_cancel": KEY_ESCAPE,
}

var game: RecordingGame = null
var front: FrontEnd = null


func before_each() -> void:
	get_tree().paused = false
	FleetSandboxScreen._last = {}
	FleetSandboxScreen._last_ship = ShipCatalog.PLAYER_TYPE
	game = RecordingGame.new()
	autofree(game)
	front = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	front.test_scenario_entries = func() -> Array[Dictionary]:
		return [{"id": FleetSandbox.SCENARIO, "title": "Fleet sandbox", "description": "Two fleets."}] as Array[Dictionary]
	add_child_autofree(front)
	await wait_process_frames(2)


func after_each() -> void:
	FleetSandboxScreen._last = {}
	FleetSandboxScreen._last_ship = &""


# Pressed and let go in one frame: a slow frame between them would be a held direction, which repeats.
func _press(action: StringName, keyboard: bool) -> void:
	for pressed: bool in [true, false]:
		var event: InputEvent = null
		if keyboard:
			var key := InputEventKey.new()
			key.keycode = KEYS[action]
			key.physical_keycode = KEYS[action]
			key.pressed = pressed
			event = key
		else:
			var button := InputEventJoypadButton.new()
			button.button_index = JOY[action]
			button.pressed = pressed
			event = button
		Input.parse_input_event(event)
		Input.flush_buffered_events()
	await get_tree().process_frame


func _page() -> FleetSandboxScreen:
	return front.frame().current_page() as FleetSandboxScreen


func _open(keyboard: bool) -> void:
	for i: int in 2:
		await _press(&"ui_down", keyboard)
	await _press(&"ui_accept", keyboard)
	await _press(&"ui_accept", keyboard)


func _row() -> String:
	return (_page().focused_option() as Button).text


func test_the_page_is_walked_and_started(keyboard: bool = use_parameters([false, true])) -> void:
	await _open(keyboard)
	assert_not_null(_page(), "the scenario opens its page")
	assert_eq(_row(), "Your fleet: EarthForce line")
	await _press(&"ui_right", keyboard)
	assert_eq(_row(), "Your fleet: EarthForce picket", "right steps on, and the focus stays")
	await _press(&"ui_left", keyboard)
	assert_eq(_row(), "Your fleet: EarthForce line", "left steps back")
	await _press(&"ui_accept", keyboard)
	assert_eq(_row(), "Your fleet: EarthForce picket", "A steps on")
	await _press(&"ui_down", keyboard)
	assert_eq(_row(), "Enemy fleet: EarthForce renegades")
	await _press(&"ui_down", keyboard)
	assert_eq(_row(), "Range: 8 km")
	await _press(&"ui_left", keyboard)
	assert_eq(_row(), "Range: 25 km", "it wraps")
	await _press(&"ui_down", keyboard)
	assert_eq(_row(), "Arrival: in formation")
	await _press(&"ui_right", keyboard)
	assert_eq(_row(), "Arrival: by jump point")
	await _press(&"ui_down", keyboard)
	assert_eq(_row(), "Mines: neither fleet has any", "one that has only just come in has laid none")
	await _press(&"ui_up", keyboard)
	await _press(&"ui_right", keyboard)
	await _press(&"ui_down", keyboard)
	assert_eq(_row(), "Mines: laid")
	await _press(&"ui_right", keyboard)
	assert_eq(_row(), "Mines: none laid")
	await _press(&"ui_down", keyboard)
	await _press(&"ui_down", keyboard)
	assert_eq(_row(), "Start")
	await _press(&"ui_accept", keyboard)
	assert_eq(game.played.size(), 1)
	var asked: Dictionary = game.played[0]
	assert_eq(asked["fleets"], {"own": &"ea_picket", "enemy": &"ea_renegades", "range_m": 25000.0, "arrive": FleetData.PLACED, "mines": false})
	assert_eq([asked["kind"], asked["scenario_id"], asked["ship"]], [&"sandbox", FleetSandbox.SCENARIO, ShipCatalog.PLAYER_TYPE])
	assert_gt(int(asked["seed"]), 0)


func test_the_ship_row_opens_the_ship_list(keyboard: bool = use_parameters([false, true])) -> void:
	await _open(keyboard)
	for i: int in 5:
		await _press(&"ui_down", keyboard)
	assert_eq(_row(), "Ship: Starfury")
	await _press(&"ui_accept", keyboard)
	var list := front.frame().current_page() as ShipListScreen
	assert_not_null(list)
	var other: StringName = FreeFlightShips.next(ShipCatalog.PLAYER_TYPE)
	list.button_of(other).pressed.emit()
	assert_eq(_page().ship, other, "the choice comes back")
	assert_eq(_row(), "Ship: %s" % FreeFlightShips.display_name(other))
	assert_eq(_page().view.type, other)
	await _press(&"ui_cancel", keyboard)
	assert_eq(front.frame().current_page().title, "Test scenarios", "back")


func test_the_panel_says_what_both_fleets_are() -> void:
	await _open(false)
	assert_eq(_page().choose(&"enemy", &"minbari_guard"), "")
	var shown: String = "\n".join(front.frame().objectives_panel().shown_lines())
	for word: String in ["Your fleet: EarthForce line", "1 Omega", "Enemy fleet: Minbari guard", "Sharlin"]:
		assert_string_contains(shown, word)


func test_the_page_remembers_its_last_choice() -> void:
	await _open(false)
	_page().choose(&"range_m", 15000.0)
	await _press(&"ui_cancel", false)
	await _press(&"ui_accept", false)
	assert_eq(_page().choice["range_m"], 15000.0)


func test_the_console_sets_and_starts_the_page() -> void:
	assert_false(DebugConsole.registry.execute_tokens(["fleetsandbox", "start"] as PackedStringArray).ok, "not open")
	for line: String in ["open", "own centauri_squadron", "enemy brakiri_convoy", "range 8", "arrive jump", "mines off", "ship ea_omega"]:
		var said: ConsoleResult = DebugConsole.registry.execute_tokens(("fleetsandbox " + line).split(" "))
		assert_true(said.ok, line)
	assert_false(DebugConsole.registry.execute_tokens(["fleetsandbox", "range", "9"] as PackedStringArray).ok, "no such range")
	DebugConsole.registry.execute_tokens(["fleetsandbox", "start"] as PackedStringArray)
	assert_eq(game.played[0]["fleets"], {"own": &"centauri_squadron", "enemy": &"brakiri_convoy", "range_m": 8000.0, "arrive": FleetData.JUMP, "mines": false})
	assert_eq(game.played[0]["ship"], &"ea_omega")
