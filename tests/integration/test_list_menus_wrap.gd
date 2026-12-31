extends GutTest
## Every list menu wraps (Q177): in each menu the player steps through, up from the first row lands on the last and down from
## the last on the first, by arrow key, d-pad and left stick, and the mouse wheel stops there, through real input events. One row per menu of
## the inventory in docs/milestones/m10/T165.md; the target menu's list, which the game draws itself, steps through `ListDriver`.

const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")
const FRAME_SIZE: Vector2 = Vector2(960.0, 540.0)
const DT: float = 1.0 / 60.0
const MENUS: Array[String] = [
	"main menu", "campaign", "mission start", "test scenarios", "free flight", "ship list", "fleet sandbox", "settings groups", "settings page",
	"controls", "keyboard mapping", "controller mapping", "controls profiles", "controls copy", "controls question", "pause menu", "change ship", "confirm", "debrief",
]
const SOURCES: Array[String] = ["key", "d-pad", "stick"]

var _saved_ship: Variant = null
var _frame: MenuFrame = null


func before_each() -> void:
	_saved_ship = Settings.get_value(FreeFlightShips.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(ShipCatalog.PLAYER_TYPE))
	_frame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(_frame)
	_frame.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_frame.size = FRAME_SIZE


func after_each() -> void:
	Settings.set_value(FreeFlightShips.SETTING, _saved_ship)


func test_every_list_menu_wraps_at_both_ends(menu: String = use_parameters(MENUS)) -> void:
	var page: MenuScreen = await _open(menu)
	assert_not_null(page, menu)
	if page == null:
		return
	var column: Array[Control] = page.focus_column()
	assert_gt(column.size(), 1, "%s: a list of rows" % menu)
	var first: Control = column[0]
	var last: Control = column.back()
	for source: String in SOURCES:
		first.grab_focus()
		await get_tree().process_frame
		await _step(source, -1, first)
		assert_eq(page.focused_option(), last, "%s, %s: up from the first row is the last" % [menu, source])
		await _step(source, 1, last)
		assert_eq(page.focused_option(), first, "%s, %s: down from the last row is the first" % [menu, source])


func test_the_wheel_stops_at_both_ends_of_every_list_menu(menu: String = use_parameters(MENUS)) -> void:
	var page: MenuScreen = await _open(menu)
	var column: Array[Control] = page.focus_column()
	for end: int in [-1, 1]:
		var row: Control = column[0 if end < 0 else -1]
		row.grab_focus()
		await wait_process_frames(2)
		await _step("wheel", end, row)
		assert_eq(page.focused_option(), row, "%s: a notch past the %s row" % [menu, "first" if end < 0 else "last"])
		await _step("wheel", -end, row)
		assert_ne(page.focused_option(), row, "%s: and back into the list" % menu)


func test_a_settings_choice_list_wraps_but_by_the_wheel(source: String = use_parameters(SOURCES + ["wheel"])) -> void:
	var wraps: bool = source != "wheel"
	var page: MenuScreen = await _open("settings page", &"graphics")
	var choice: OptionButton = null
	for control: Control in page.focus_column():
		if control is OptionButton and (control as OptionButton).item_count > 1:
			choice = control
			break
	assert_not_null(choice, "the graphics page has a choice list")
	if choice == null:
		return
	choice.grab_focus()
	choice.show_popup()
	await wait_process_frames(2)
	var popup: PopupMenu = choice.get_popup()
	var last: int = popup.item_count - 1
	var at: Vector2 = Vector2(popup.position) + Vector2(popup.size) * 0.5
	popup.set_focused_item(0)
	await _step_at(source, -1, at)
	assert_eq(popup.get_focused_item(), last if wraps else 0, "%s: up from the first choice" % source)
	popup.set_focused_item(last)
	await _step_at(source, 1, at)
	assert_eq(popup.get_focused_item(), 0 if wraps else last, "%s: down from the last choice" % source)
	popup.hide()


func test_a_middle_row_still_steps_one_row() -> void:
	var page: MenuScreen = await _open("pause menu")
	var column: Array[Control] = page.focus_column()
	column[1].grab_focus()
	await get_tree().process_frame
	await _step("key", 1, column[1])
	assert_eq(page.focused_option(), column[2])
	await _step("wheel", -1, column[2])
	assert_eq(page.focused_option(), column[1])


func test_the_wheel_off_the_options_leaves_the_focus() -> void:
	var page: MenuScreen = await _open("campaign")
	var column: Array[Control] = page.focus_column()
	column[0].grab_focus()
	await get_tree().process_frame
	var wheel := _wheel(1, Vector2(FRAME_SIZE.x - 4.0, FRAME_SIZE.y - 4.0))
	await _send(wheel)
	assert_eq(page.focused_option(), column[0], "the right panel keeps its own wheel")


func test_the_wheel_waits_while_the_controls_page_captures_a_press() -> void:
	var page := await _open("controller mapping") as ControlsScreen
	page.cell(InputAdapter.BRAKE, 0).pressed.emit()
	assert_true(page.is_capturing())
	assert_false(page.takes_wheel())
	await _send(_wheel(1, _frame.get_global_rect().get_center()))
	assert_true(page.is_capturing(), "the wheel is not a control to set, and it does not walk the rows either")


func test_the_target_menus_list_wraps_by_stick_and_stops_by_wheel() -> void:
	var list := TargetList.new()
	list.window = 6
	var entries: Array[Dictionary] = []
	for i: int in 9:
		entries.append({"label": "Raider %d" % i, "sub": "", "color": Color.WHITE, "source": null, "payload": i})
	var groups: Array[Dictionary] = [{"category": &"enemies", "label": "ENEMIES", "color": Color.RED, "entries": entries}]
	list.build(groups)
	list.set_highlight(0)
	var last: int = list.entry_count() - 1
	var driver := ListDriver.new()
	list.step(driver.steps(Vector2(0.0, 1.0), Vector2.ZERO, DT).y)
	assert_eq(list.highlight(), last, "stick or arrow up from the first: the last")
	driver.steps(Vector2.ZERO, Vector2.ZERO, DT)
	list.step(driver.steps(Vector2(0.0, -1.0), Vector2.ZERO, DT).y)
	assert_eq(list.highlight(), 0, "down from the last: the first")
	driver.steps(Vector2.ZERO, Vector2.ZERO, DT)
	list.roll(-1)
	assert_eq(list.highlight(), 0, "a wheel notch up from the first stays there")
	list.roll(2)
	assert_eq(list.highlight(), 2, "a notch a row")
	list.roll(last + 5)
	assert_eq(list.highlight(), last, "and down it stops at the last")
	list.roll(1)
	assert_eq(list.highlight(), last)


# --- the menus ---------------------------------------------------------------------------------------------------------


func _open(menu: String, group: StringName = &"audio") -> MenuScreen:
	var page: MenuScreen = null
	match menu:
		"main menu":
			var choices := ChoiceListScreen.new()
			choices.setup(AppIdentity.DISPLAY_NAME, FrontEnd.MAIN_ENTRIES)
			page = choices
		"mission start":
			var start := MissionStartSelect.new()
			start.setup_mission_start({"id": &"escort", "title": "Escort", "briefing": "Escort."}, [
					{"checkpoint": {"step": "one", "label": "the end of the first wave"}}])
			page = start
		"campaign":
			var missions: Array[Dictionary] = []
			missions.assign(MissionCatalog.entries())
			var new_game := NewGameSelect.new()
			new_game.setup_new_game(missions)
			page = new_game
		"test scenarios":
			var scenarios: Array[Dictionary] = []
			scenarios.assign(MissionCatalog.test_scenarios())
			var tests := TestScenarioSelect.new()
			tests.setup_test_scenarios(scenarios)
			page = tests
		"free flight", "ship list":
			var free_flight := FreeFlightSelect.new()
			free_flight.setup_free_flight()
			page = free_flight
		"fleet sandbox":
			var fleets := FleetSandboxScreen.new()
			fleets.setup_fleet_sandbox()
			page = fleets
		"settings groups":
			page = MenuScreens.settings()
		"settings page":
			page = MenuScreens.settings_screen(group)
		"controls":
			page = MenuScreens.settings_screen(&"controls")
		"controller mapping", "controls profiles", "controls copy", "controls question":
			page = MenuScreens.mapping(ControlsModel.PAD)
		"keyboard mapping":
			page = MenuScreens.mapping(ControlsModel.KEYS)
		"pause menu":
			var paused := ChoiceListScreen.new()
			paused.setup("Paused", PauseMenu.ENTRIES)
			page = paused
		"change ship":
			var ships := ShipListScreen.new()
			ships.setup_ship_list("Change ship", ShipCatalog.PLAYER_TYPE, PauseMenu.SHIP_CHANGE_TEXT)
			page = ships
		"confirm":
			var confirm := ConfirmScreen.new()
			confirm.setup_confirm("Quit to desktop?")
			page = confirm
		"debrief":
			var debrief := DebriefPage.new()
			debrief.setup("MISSION FAILED", [{"id": &"checkpoint", "text": "Restart from the gate"},
					{"id": &"retry", "text": "Restart whole mission"}, {"id": &"front_end", "text": "Front end"}] as Array[Dictionary])
			page = debrief
	if page == null:
		return null
	_frame.set_root(page)
	await wait_process_frames(3)
	match menu:
		"ship list":
			page = (page as FreeFlightSelect).open_ship_list()
		"controls profiles":
			(page.focus_column()[2] as Button).pressed.emit()  # the profile row opens the profile list
			page = _frame.current_page()
		"controls copy":
			(page as ControlsScreen)._open_save_as()
			page = _frame.current_page()
		"controls question":
			(page as ControlsScreen)._ask("pad:button:0", [InputAdapter.FIRE] as Array[StringName])
	await wait_process_frames(3)
	return page


# --- input ------------------------------------------------------------------------------------------------------------


# One step by `source` (dir -1 up, +1 down), pressed then released, from the row `at` (the wheel's notch is over it).
func _step(source: String, dir: int, at: Control) -> void:
	await _step_at(source, dir, at.get_global_rect().get_center())


func _step_at(source: String, dir: int, at: Vector2) -> void:
	match source:
		"key":
			var key := InputEventKey.new()
			key.keycode = KEY_UP if dir < 0 else KEY_DOWN
			key.physical_keycode = key.keycode
			await _press_release(key)
		"d-pad":
			var button := InputEventJoypadButton.new()
			button.button_index = JOY_BUTTON_DPAD_UP if dir < 0 else JOY_BUTTON_DPAD_DOWN
			await _press_release(button)
		"stick":
			var lean := InputEventJoypadMotion.new()
			lean.axis = JOY_AXIS_LEFT_Y
			lean.axis_value = 0.9 * float(dir)
			await _send(lean)
			var rest := InputEventJoypadMotion.new()
			rest.axis = JOY_AXIS_LEFT_Y
			rest.axis_value = 0.0
			await _send(rest)
		"wheel":
			await _send(_wheel(dir, at))
	await wait_process_frames(2)


func _press_release(event: InputEvent) -> void:
	for pressed: bool in [true, false]:
		var sent: InputEvent = event.duplicate()
		sent.set(&"pressed", pressed)
		await _send(sent)


func _wheel(dir: int, at: Vector2) -> InputEventMouseButton:
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP if dir < 0 else MOUSE_BUTTON_WHEEL_DOWN
	wheel.pressed = true
	wheel.factor = 1.0
	wheel.position = at
	wheel.global_position = at
	return wheel


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame
