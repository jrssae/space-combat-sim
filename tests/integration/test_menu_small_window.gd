extends ControlsScreenCase
## The smallest window (1280x720) with the largest menu text: the row in focus stays in the list whatever the text under it says, and
## the pause menu's list takes the height there is.

const PauseScene: PackedScene = preload("res://src/hud/pause_menu.tscn")
const WINDOW: Vector2 = Vector2(1280.0, 720.0)
const LARGEST: int = 36
const MARGIN_BOTTOM: float = 40.0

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
		assert_lte((frame.get_node(^"%Detail") as Label).get_line_count(), 3, "what to press is short")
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
