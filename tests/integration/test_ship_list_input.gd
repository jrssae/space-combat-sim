extends GutTest
## The ship list's controls (M10-T98, Q122), through real input events on the Free flight page's list: the d-pad and arrow
## keys walk it, LB/RB and PageUp/PageDown jump a page, Home and End go to the ends, A or Enter chooses, B or Esc goes back
## without a choice, left and right (the arrow keys, the d-pad, the stick, the panel's arrows) go through the ship's
## liveries, the list scrolls to keep the highlight in view, and the mouse wheel steps the highlight (it stops at both ends,
## Q177) and a click chooses.

const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")
## The frame's size: the headless window is tiny, and the list must be taller than the room it gets so it scrolls.
const FRAME_SIZE: Vector2 = Vector2(960.0, 540.0)

const SHUTTLE: StringName = &"ea_shuttle"

var _saved: Variant = null
var _saved_liveries: Variant = null
var _frame: MenuFrame = null
var _page: FreeFlightSelect = null


func before_each() -> void:
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(ShipCatalog.PLAYER_TYPE))
	_saved_liveries = Settings.get_value(FreeFlightLivery.SETTING)
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	Settings.set_value(FreeFlightLivery.SETTING, _saved_liveries)


func _open_list() -> ShipListScreen:
	_frame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(_frame)
	_frame.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_frame.size = FRAME_SIZE
	_page = FreeFlightSelect.new()
	_page.setup_free_flight()
	_frame.set_root(_page)
	var list: ShipListScreen = _page.open_ship_list()
	await wait_process_frames(3)
	return list


## Delivers `event` pressed, then released.
func _send(event: InputEvent) -> void:
	for pressed: bool in [true, false]:
		var sent: InputEvent = event.duplicate()
		sent.set(&"pressed", pressed)
		Input.parse_input_event(sent)
		Input.flush_buffered_events()
		await get_tree().process_frame


func _key(keycode: Key) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = keycode
	return event


func _joy(button: JoyButton) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = button
	return event


func _index(list: ShipListScreen) -> int:
	return list.model.ships().find(list.highlighted())


func test_the_panel_says_what_the_highlighted_ship_is_and_how_it_flies() -> void:
	var list: ShipListScreen = await _open_list()
	await _send(_key(KEY_DOWN))
	await wait_process_frames(2)
	var type: StringName = list.highlighted()
	var lines: PackedStringArray = _frame.objectives_panel().shown_lines()
	assert_true(lines.has(ShipDescriptions.about(type)), "what it is")
	assert_true(lines.has(ShipDescriptions.handling(type)), "how it flies")
	var label: Label = null
	for child: Node in _frame.objectives_panel().find_children("*", "Label", true, false):
		if (child as Label).text == ShipDescriptions.handling(type):
			label = child
	var slanted: FontVariation = label.get_theme_font(&"font") as FontVariation if label != null else null
	assert_not_null(slanted, "how it flies is set slanted")
	if slanted != null:
		assert_eq(slanted.base_font, _frame.objectives_panel().get_theme_font(&"font", &"Label"), "in the plain lines' font")


## Pushes the left stick to `value` sideways, then lets it go.
func _stick(value: float) -> void:
	for at: float in [value, 0.0]:
		var event := InputEventJoypadMotion.new()
		event.axis = JOY_AXIS_LEFT_X
		event.axis_value = at
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await get_tree().process_frame


func test_left_and_right_go_through_the_liveries_on_every_device() -> void:
	var list: ShipListScreen = await _open_list()
	var ship: Control = list.focused_option()
	assert_eq(list.livery_view.livery_name(), "Alpha wing", "the panel names the livery")
	assert_true(list.livery_view.instructs(), "and says how to change it")
	var words: Label = list.livery_view.find_children("*", "Label", true, false).filter(func(l: Label) -> bool: return l.text == "Change livery")[0]
	assert_eq(words.get_theme_font_size(&"font_size"), MenuText.body_px(), "in the menus' common size")
	assert_true(list.livery_view.paint.is_visible_in_tree(), "with the painted hull beside the wireframe")
	await _send(_key(KEY_RIGHT))
	assert_eq(list.picked_livery(), "beta", "Right")
	assert_eq(list.livery_view.livery_name(), "Beta wing")
	assert_eq(list.livery_view.paint.livery.describe(), "beta 01 (nose_band)", "the painted hull follows")
	await _send(_key(KEY_LEFT))
	await _send(_key(KEY_LEFT))
	assert_eq(list.picked_livery(), "unaffiliated", "Left, round past the first")
	await _send(_joy(JOY_BUTTON_DPAD_RIGHT))
	assert_eq(list.picked_livery(), "alpha", "D-pad right, round past the last")
	await _send(_joy(JOY_BUTTON_DPAD_LEFT))
	assert_eq(list.picked_livery(), "unaffiliated", "D-pad left")
	await _stick(1.0)
	assert_eq(list.picked_livery(), "alpha", "stick right")
	await _stick(-1.0)
	assert_eq(list.picked_livery(), "unaffiliated", "stick left")
	list.livery_view.arrow(1).pressed.emit()
	assert_eq(list.picked_livery(), "alpha", "the panel's right arrow")
	list.livery_view.arrow(-1).pressed.emit()
	assert_eq(list.picked_livery(), "unaffiliated", "the panel's left arrow")
	assert_eq(list.focused_option(), ship, "the focus never left the ship")
	assert_eq(list.livery_view.arrow(1).focus_mode, Control.FOCUS_NONE, "and cannot go to the arrows")


func test_a_ship_with_one_livery_has_no_livery_line() -> void:
	Settings.set_value(FreeFlightShips.SETTING, "ea_omega")
	var list: ShipListScreen = await _open_list()
	assert_eq(list.highlighted(), &"ea_omega")
	assert_false(list.livery_view.instructs(), "no instruction")
	assert_false(list.livery_view.paint.is_visible_in_tree(), "no painted hull")
	assert_true(list.view.is_visible_in_tree(), "the wireframe alone")
	await _send(_key(KEY_RIGHT))
	await _send(_joy(JOY_BUTTON_DPAD_LEFT))
	assert_eq(list.picked_livery(), "")
	assert_eq(list.highlighted(), &"ea_omega", "left and right do nothing")
	assert_eq(list.focused_option(), list.button_of(&"ea_omega"))


func test_a_picked_livery_is_kept_with_its_ship_and_dropped_on_the_way_back() -> void:
	var list: ShipListScreen = await _open_list()
	await _send(_key(KEY_RIGHT))
	await _send(_key(KEY_DOWN))
	assert_eq(list.highlighted(), &"ea_thunderbolt")
	assert_eq(list.livery_view.livery_name(), "Alpha wing", "the Thunderbolt has a livery of its own")
	await _send(_key(KEY_UP))
	assert_eq(list.livery_view.livery_name(), "Beta wing", "the pick waits on its ship")
	assert_eq(Settings.get_value(FreeFlightLivery.SETTING), "", "not kept yet")
	await _send(_joy(JOY_BUTTON_B))
	assert_eq(Settings.get_value(FreeFlightLivery.SETTING), "", "going back drops it")
	list = _page.open_ship_list()
	await wait_process_frames(2)
	assert_eq(list.picked_livery(), "alpha")
	await _send(_key(KEY_RIGHT))
	await _send(_key(KEY_ENTER))
	assert_eq(FreeFlightLivery.chosen(ShipCatalog.PLAYER_TYPE), "beta", "choosing the ship keeps it")
	assert_eq(FreeFlightLivery.chosen(&"ea_thunderbolt"), "alpha")
	list = _page.open_ship_list()
	await wait_process_frames(2)
	assert_eq(list.livery_view.livery_name(), "Beta wing", "the list opens on it")


func test_the_painted_hull_draws_only_when_something_changes() -> void:
	var list: ShipListScreen = await _open_list()
	await wait_process_frames(3)
	var paint: ShipPaintView = list.livery_view.paint
	assert_not_null(paint.hull_mesh())
	var drawn: int = paint.renders
	assert_gt(drawn, 0)
	await wait_process_frames(5)
	assert_eq(paint.renders, drawn, "still while nothing changes")
	await _send(_key(KEY_RIGHT))
	assert_gt(paint.renders, drawn, "a new livery is a new picture")


func test_the_arrow_keys_and_the_d_pad_walk_the_list() -> void:
	var list: ShipListScreen = await _open_list()
	var start: int = _index(list)
	await _send(_key(KEY_DOWN))
	assert_eq(_index(list), start + 1, "Down")
	assert_eq(list.focused_option(), list.button_of(list.highlighted()), "the focus is the highlight")
	await _send(_joy(JOY_BUTTON_DPAD_UP))
	assert_eq(_index(list), start, "d-pad up")
	await _send(_joy(JOY_BUTTON_DPAD_DOWN))
	await _send(_key(KEY_UP))
	assert_eq(_index(list), start, "d-pad down, Up")


func test_the_page_keys_and_the_shoulders_jump_a_page_home_and_end_go_to_the_ends() -> void:
	var list: ShipListScreen = await _open_list()
	var last: int = list.model.ships().size() - 1
	await _send(_key(KEY_HOME))
	assert_eq(_index(list), 0, "Home")
	await _send(_key(KEY_PAGEDOWN))
	assert_eq(_index(list), ShipListModel.PAGE, "PageDown")
	await _send(_joy(JOY_BUTTON_RIGHT_SHOULDER))
	assert_eq(_index(list), 2 * ShipListModel.PAGE, "RB")
	await _send(_joy(JOY_BUTTON_LEFT_SHOULDER))
	assert_eq(_index(list), ShipListModel.PAGE, "LB")
	await _send(_key(KEY_PAGEUP))
	assert_eq(_index(list), 0, "PageUp")
	await _send(_key(KEY_END))
	assert_eq(_index(list), last, "End")
	assert_eq(list.focused_option(), list.button_of(list.highlighted()))


func test_enter_and_a_choose_esc_and_b_go_back() -> void:
	var list: ShipListScreen = await _open_list()
	await _send(_key(KEY_DOWN))
	var picked: StringName = list.highlighted()
	await _send(_key(KEY_ENTER))
	assert_eq(_frame.current_page(), _page, "Enter chooses and closes the list")
	assert_eq(_page.chosen_ship(), picked)
	list = _page.open_ship_list()
	await wait_process_frames(2)
	await _send(_key(KEY_UP))
	picked = list.highlighted()
	await _send(_joy(JOY_BUTTON_A))
	assert_eq(_page.chosen_ship(), picked, "A chooses")
	for back: InputEvent in [_key(KEY_ESCAPE), _joy(JOY_BUTTON_B)]:
		list = _page.open_ship_list()
		await wait_process_frames(2)
		await _send(_key(KEY_END))
		await _send(back)
		assert_eq(_frame.current_page(), _page, "%s goes back" % back.as_text())
		assert_eq(_page.chosen_ship(), picked, "with no choice")
	assert_eq(Settings.get_value(FreeFlightShips.SETTING), String(picked))


func test_the_list_scrolls_to_keep_the_highlight_and_its_faction_in_view() -> void:
	var list: ShipListScreen = await _open_list()
	var scroll: ScrollContainer = list.get_parent().get_parent() as ScrollContainer
	assert_not_null(scroll)
	if scroll.get_v_scroll_bar().max_value <= scroll.size.y:
		pending("the window holds the whole list; nothing to scroll")
		return
	await _send(_key(KEY_END))
	await wait_process_frames(2)
	assert_gt(scroll.scroll_vertical, 0, "End scrolls down")
	assert_true(scroll.get_global_rect().encloses(list.button_of(list.highlighted()).get_global_rect()), "the last ship shows")
	await _send(_key(KEY_HOME))
	await wait_process_frames(2)
	assert_eq(scroll.scroll_vertical, 0, "Home scrolls to the top, the first faction's name with it")


func test_the_list_opens_scrolled_to_the_current_ship() -> void:
	Settings.set_value(FreeFlightShips.SETTING, "raider_fighter")
	var list: ShipListScreen = await _open_list()
	var scroll: ScrollContainer = list.get_parent().get_parent() as ScrollContainer
	assert_eq(list.highlighted(), &"raider_fighter")
	assert_true(scroll.get_global_rect().encloses(list.button_of(&"raider_fighter").get_global_rect()), "the last ship shows")


func test_the_mouse_wheel_steps_and_a_click_chooses() -> void:
	var list: ShipListScreen = await _open_list()
	var scroll: ScrollContainer = list.get_parent().get_parent() as ScrollContainer
	await _send(_key(KEY_HOME))
	await wait_process_frames(2)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	wheel.position = scroll.get_global_rect().get_center()
	wheel.global_position = wheel.position
	wheel.factor = 1.0
	await _send(wheel)
	assert_eq(_index(list), 1, "a notch down steps one ship down")
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	await _send(wheel)
	await _send(wheel)
	assert_eq(_index(list), 0, "up at the first row it stops")
	wheel.button_index = MOUSE_BUTTON_WHEEL_DOWN
	for i: int in list.model.ships().size() + 3:
		await _send(wheel)
	await wait_process_frames(3)
	assert_eq((get_viewport().gui_get_focus_owner() as Button).text, "Back", "down it stops at the last row")
	if scroll.get_v_scroll_bar().max_value > scroll.size.y:
		assert_gt(scroll.scroll_vertical, 0, "the list scrolled with it")
	var want: StringName = list.model.ships()[1]
	var target: Button = list.button_of(want)
	scroll.ensure_control_visible(target)
	await wait_process_frames(1)
	target.notification(Control.NOTIFICATION_MOUSE_ENTER)  # the headless window is too small for a real hover there
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = target.get_global_rect().get_center()
	click.global_position = click.position
	await _send(click)
	assert_eq(_page.chosen_ship(), want, "a click chooses")
	assert_eq(_frame.current_page(), _page)
