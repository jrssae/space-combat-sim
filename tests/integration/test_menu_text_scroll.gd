extends GutTest
## A text too long for the menus' right panel scrolls in its own area: by the pad's right stick, the wheel over the panel, and Page Up
## and Page Down (with Shift on the ship list, whose pages those keys turn). What stands still stays, and another entry starts at its top.

const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")
const SMALL := Vector2(1280, 720)

var _frame: MenuFrame = null
var _saved: Variant = null


func before_each() -> void:
	_saved = Settings.get_value(MenuText.SETTING)
	Settings.set_value(MenuText.SETTING, 36)
	_frame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(_frame)
	_frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	_frame.size = SMALL


func after_each() -> void:
	Settings.set_value(MenuText.SETTING, _saved)
	MenuText.apply(int(_saved))


func _panel() -> ObjectivesPanel:
	return _frame.objectives_panel()


func _at() -> int:
	return _panel().scroll_container().scroll_vertical


func _most() -> float:
	return _panel().content_height() - _panel().scroll_container().size.y


# A page of entries with long texts of their own.
func _long_page(compact: bool = true) -> ChoiceListScreen:
	var entries: Array[Dictionary] = []
	for i: int in 3:
		var words: String = "\n".join(range(20).map(func(k: int) -> String: return "Entry %d, paragraph %d, with enough words to wrap." % [i, k]))
		entries.append({"id": StringName("e%d" % i), "text": "Entry %d" % i, "info": ObjectivesModel.briefing("Entry %d" % i, words if i < 2 else "Short.")})
	var page := ChoiceListScreen.new()
	page.setup("Campaign", entries)
	page.compact = compact
	page.wide_right = compact
	page.show_pad = false
	_frame.set_root(page)
	await wait_process_frames(5)
	return page


func _ship_list() -> ShipListScreen:
	var page := FreeFlightSelect.new()
	page.setup_free_flight()
	_frame.set_root(page)
	var list: ShipListScreen = page.open_ship_list()
	await wait_process_frames(2)
	list.button_of(&"drakh_carrier").grab_focus()
	await wait_process_frames(5)
	return list


func _key(code: Key, shift: bool = false) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.shift_pressed = shift
		event.pressed = pressed
		get_viewport().push_input(event)
	await wait_process_frames(2)


func _stick(value: float) -> void:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_RIGHT_Y
	event.axis_value = value
	get_viewport().push_input(event)


func _wheel(button: MouseButton, over: Control) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	event.position = over.get_global_rect().get_center()
	event.global_position = event.position
	get_viewport().push_input(event)
	await wait_process_frames(2)


func test_the_right_stick_scrolls_the_text_and_stops_when_let_go() -> void:
	await _long_page()
	assert_true(_panel().can_scroll())
	_stick(0.1)
	await wait_process_frames(5)
	assert_eq(_at(), 0, "a resting stick does nothing")
	_stick(1.0)
	await wait_process_frames(10)
	assert_gt(_at(), 0, "down")
	_stick(0.0)
	await wait_process_frames(2)
	var held: int = _at()
	await wait_process_frames(5)
	assert_eq(_at(), held, "let go")
	_stick(-1.0)
	await wait_until(func() -> bool: return _at() == 0, 5.0)
	_stick(0.0)
	assert_eq(_at(), 0, "up again, to the top")


func test_the_page_keys_and_the_wheel_scroll_it_to_its_ends() -> void:
	DeviceInUse.note(InputEventKey.new())  # the hint is the keyboard's, and as tall, from the start
	for compact: bool in [true, false]:
		var page: ChoiceListScreen = await _long_page(compact)
		await _key(KEY_PAGEDOWN)
		var one: int = _at()
		assert_gt(one, 0, "a page down (compact: %s)" % compact)
		assert_lt(float(one), _panel().scroll_container().size.y, "less than what showed, so no line is skipped")
		await _key(KEY_PAGEUP)
		assert_eq(_at(), 0, "and back")
		var pinned_at: Vector2 = _panel().pinned().global_position
		await _wheel(MOUSE_BUTTON_WHEEL_DOWN, _panel().pinned())
		assert_gt(_at(), 0, "the wheel anywhere over the panel")
		for i: int in 40:
			await _key(KEY_PAGEDOWN)
		assert_almost_eq(float(_at()), _most(), 1.5, "down to the last line")
		assert_eq(_panel().pinned().global_position, pinned_at, "the headline stands still")
		assert_true(page.button_of(&"e0").has_focus(), "the list has not moved")


func test_another_entry_starts_at_the_top() -> void:
	var page: ChoiceListScreen = await _long_page()
	await _key(KEY_PAGEDOWN)
	assert_gt(_at(), 0)
	_frame.refresh_panel()
	await wait_process_frames(3)
	assert_gt(_at(), 0, "the same text drawn again stays where it was")
	page.button_of(&"e1").grab_focus()
	await wait_process_frames(4)
	assert_eq(_at(), 0, "another entry's starts at its top")
	assert_true(_panel().can_scroll())
	page.button_of(&"e2").grab_focus()
	await wait_process_frames(4)
	assert_false(_panel().can_scroll(), "a short one does not scroll")
	assert_false(_panel().hint().visible or _panel().bar().visible)


func test_the_bar_shows_how_much_there_is_and_can_be_dragged() -> void:
	await _long_page()
	var bar: VScrollBar = _panel().bar()
	assert_true(bar.is_visible_in_tree())
	var left_gap: float = -(bar.get_theme_stylebox(&"scroll") as StyleBoxFlat).expand_margin_left  # not drawn on
	assert_between(bar.size.x - left_gap, 9.0, 11.0, "easy to see and to catch")
	assert_gte(bar.global_position.x + left_gap, _panel().scroll_container().get_global_rect().end.x, "beside the text, not over it")
	assert_almost_eq(bar.max_value, _panel().content_height(), 1.5)
	assert_almost_eq(bar.page, _panel().scroll_container().size.y, 1.5)
	bar.value = 100.0
	await wait_process_frames(2)
	assert_eq(_at(), 100)
	_panel().text_area().scroll_by(10.0)
	assert_eq(_at(), 110, "the stick goes on from there")


func test_on_the_ship_list_shift_and_the_page_keys_scroll_the_ships_text() -> void:
	var list: ShipListScreen = await _ship_list()
	assert_true(_panel().can_scroll())
	DeviceInUse.note(InputEventKey.new())
	list.info_changed.emit()
	assert_string_contains(_panel().hint().text, "Shift + Page Up and Page Down")
	DeviceInUse.note(InputEventJoypadButton.new())
	list.info_changed.emit()
	assert_string_contains(_panel().hint().text, "R stick up/down", "with a pad in hand")
	DeviceInUse.forget()
	var views: Array[Control] = _panel().shown_views()
	var picture: Rect2 = views[0].get_global_rect()
	await _key(KEY_PAGEDOWN, true)
	assert_gt(_at(), 0)
	assert_eq(list.highlighted(), &"drakh_carrier", "the list has not moved")
	assert_eq(views[0].get_global_rect(), picture, "the wireframe stands still")
	await _key(KEY_PAGEDOWN)
	assert_ne(list.highlighted(), &"drakh_carrier", "the keys alone turn the list's page")
	assert_eq(_at(), 0)


func test_a_livery_step_leaves_the_text_where_it_is() -> void:
	var list: ShipListScreen = await _ship_list()
	if list.livery_view == null:
		list = ShipListScreen.new()
		list.setup_ship_list("Ship", &"starfury_aurora", "The ship to fly.", &"", true)
		_frame.set_root(list)
	list.button_of(&"starfury_aurora").grab_focus()
	await wait_process_frames(5)
	assert_true(_panel().can_scroll())
	await _key(KEY_PAGEDOWN, true)
	var at: int = _at()
	assert_gt(at, 0)
	list.step_livery(1)
	await wait_process_frames(4)
	assert_eq(_at(), at)
