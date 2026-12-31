extends ControlsScreenCase
## The smallest window (1280x720) with the largest menu text: a page stays in the window, the row in focus stays in the list whatever the
## text under it says, and the pause menu's list takes the height there is.

const PauseScene: PackedScene = preload("res://src/hud/pause_menu.tscn")
const WINDOW: Vector2 = Vector2(1280.0, 720.0)
const LARGEST: int = 36
const MARGIN_BOTTOM: float = 40.0
const MARGIN_SIDE: float = 48.0

var _saved_px: int = 0


func before_each() -> void:
	super.before_each()
	_saved_px = MenuText.body_px()


func after_each() -> void:
	Settings.set_value(MenuText.SETTING, _saved_px)
	MenuText.apply(_saved_px)
	super.after_each()


func _in_window(of: MenuFrame, px: int) -> void:
	Settings.set_value(MenuText.SETTING, px)
	of.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	of.size = WINDOW
	of.position = Vector2.ZERO
	await wait_process_frames(6)


func _list_rect(of: MenuFrame) -> Rect2:
	return (of.get_node(^"%Scroll") as Control).get_global_rect()


func _row_shows() -> bool:
	var row: Control = screen.focused_option().get_parent().get_parent() as Control
	return _list_rect(frame).grow(0.5).encloses(row.get_global_rect())


func test_the_row_that_waits_for_a_key_stays_in_the_list() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _in_window(frame, LARGEST)
	for action: StringName in [InputAdapter.ROLL_LEFT_CLIMB, InputAdapter.WING_HOLD, InputAdapter.TOGGLE_OVERLAY]:
		await _start_capture_on(action)
		await wait_process_frames(4)
		assert_eq(_cell_text(action), "Press...")
		assert_true(_row_shows(), "%s waits in sight" % action)
		assert_lte((frame.get_node(^"%Detail") as SymbolLabel).layout().line_count, 3, "what to press is short")
		await _press_button(JOY_BUTTON_X)  # nothing here: the page says so in more words
		await wait_process_frames(4)
		assert_true(_row_shows(), "%s still does" % action)
		screen.advance(BindingCapture.TIMEOUT_S + 0.1)
		screen.advance(1.0)
		await wait_process_frames(4)
		assert_true(_row_shows(), "and after it")


func test_the_list_keeps_its_height_from_row_to_row() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _in_window(frame, LARGEST)
	screen.cell(InputAdapter.AUTOTRACK, 0).grab_focus()  # one of the longest texts
	await wait_process_frames(4)
	var height: float = _list_rect(frame).size.y
	for action: StringName in [InputAdapter.FIRE, InputAdapter.PITCH_UP, InputAdapter.PAUSE]:
		screen.cell(action, 0).grab_focus()
		await wait_process_frames(4)
		assert_eq(_list_rect(frame).size.y, height, String(action))
		assert_true(_row_shows(), String(action))


func _paused_free_flight(px: int) -> PauseMenu:
	var pause: PauseMenu = PauseScene.instantiate() as PauseMenu
	pause.game = game
	add_child_autofree(pause)
	game.flow.request = {"kind": &"free_flight", "scenario_id": &"free_flight", "encounters": true}
	pause.ship_source = func() -> StringName: return &"starfury_aurora"
	pause.open()
	await _in_window(pause.frame(), px)
	return pause


func test_the_free_flight_pause_list_uses_the_windows_height() -> void:
	for px: int in [24, LARGEST]:
		var pause: PauseMenu = await _paused_free_flight(px)
		var page := pause.frame().current_page() as ChoiceListScreen
		for id: StringName in [&"quit", &"quit_game"]:
			assert_true(_list_rect(pause.frame()).encloses(page.button_of(id).get_global_rect()), "%s shows without scrolling at %d" % [id, px])
		var box: Rect2 = (pause.frame().get_node(^"%OptionsPanel") as Control).get_global_rect()
		assert_lte(box.end.y, WINDOW.y - MARGIN_BOTTOM, "inside the margin")
		pause.close()


func test_the_question_about_a_used_control_stays_in_the_window() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _in_window(frame, LARGEST)
	await _start_capture_on(InputAdapter.BRAKE)
	screen._ask("mouse:2", [InputAdapter.CAMERA_LOOK, InputAdapter.TARGET_NEXT] as Array[StringName])
	await wait_process_frames(4)
	var box: Rect2 = (frame.get_node(^"%OptionsPanel") as Control).get_global_rect()
	assert_between(box.position.x, MARGIN_SIDE - 0.5, MARGIN_SIDE + 0.5)
	assert_lte(box.end.x, WINDOW.x - MARGIN_SIDE + 0.5)
	var heading := screen.get_node(^"%Heading") as SymbolLabel
	assert_gt(heading.layout().line_count, 1, "its heading wraps")
	assert_gte(heading.size.y, heading.layout().size.y, "and all of it shows")


func test_the_way_out_is_named_and_takes_no_line_of_its_own() -> void:
	await _open_controls(ControlsModel.KEYS)
	DeviceInUse.note(InputEventKey.new())
	var detail := frame.get_node(^"%Detail") as SymbolLabel
	for px: int in [24, LARGEST]:
		await _in_window(frame, px)
		for action: StringName in [InputAdapter.FIRE, InputAdapter.PITCH_UP, InputAdapter.AUTOTRACK]:
			screen.cell(action, 0).grab_focus()
			await wait_process_frames(4)
			assert_string_ends_with(detail.text, "Esc: back")
			var whole: SymbolText = detail.layout()
			var footer: String = frame._marked_detail().get_slice("\n", frame._marked_detail().count("\n"))
			assert_string_ends_with(footer, ControlSymbols.key("ESC") + ": back", "it is drawn")
			var lines: int = SymbolText.of(detail.get_theme_font(&"font"), footer, px, detail.size.x).line_count
			assert_lte(lines, 1 if px == 24 else 2, "%s at %d px" % [action, px])
			assert_gte(detail.size.y, whole.size.y, "all of it shows")
	DeviceInUse.forget()


func test_every_control_of_a_settings_page_has_the_columns_width() -> void:
	var saved: Array = [Settings.get_value(&"capital_shadows"), Settings.get_value(&"upscale_preset")]
	Settings.set_value(&"capital_shadows", &"far_mesh")  # the longest choices
	Settings.set_value(&"upscale_preset", &"performance")
	for window: Vector2 in [WINDOW, Vector2(1920.0, 1080.0)]:
		for px: int in [18, 24, LARGEST]:
			for group: Dictionary in SettingsSchema.GROUPS:
				var page := MenuScreens.settings_screen(group["id"]) as SettingsScreen
				var of: MenuFrame = FrameScene.instantiate() as MenuFrame
				add_child_autofree(of)
				of.set_root(page)
				await _in_window(of, px)
				of.size = window
				await wait_process_frames(4)
				var places: Dictionary = {}
				for key: StringName in page.listed_keys():
					var field: Rect2 = page._fields[key].get_global_rect()
					places[Vector2(roundf(field.position.x), roundf(field.size.x))] = key
				assert_eq(places.size(), 1, "%s at %d in %s: %s" % [group["id"], px, window, places])
				assert_eq(of.size, window, "%s at %d in %s: the page fits" % [group["id"], px, window])
				of.queue_free()
	Settings.set_value(&"capital_shadows", saved[0])
	Settings.set_value(&"upscale_preset", saved[1])
