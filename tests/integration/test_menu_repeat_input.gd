extends GutTest
## Holding a direction keeps moving the highlight (M10-T98): left stick, d-pad and arrow key, on the ship list and on a plain
## option list (the front end's and the pause menu's page type), through real input events.

const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")
const FRAME_SIZE: Vector2 = Vector2(960.0, 540.0)
const ROWS: int = 20

var _saved: Variant = null
var _frame: MenuFrame = null


func before_each() -> void:
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(ShipCatalog.PLAYER_TYPE))
	_frame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(_frame)
	_frame.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_frame.size = FRAME_SIZE


func after_each() -> void:
	Settings.set_value(FreeFlightShips.SETTING, _saved)


func _ship_list() -> ShipListScreen:
	var page := FreeFlightSelect.new()
	page.setup_free_flight()
	_frame.set_root(page)
	var list: ShipListScreen = page.open_ship_list()
	await wait_process_frames(3)
	list.model.home()
	list.jump(&"home")
	return list


func _option_list() -> MenuScreen:
	var page := MenuScreen.new()
	page.title = "LIST"
	for i: int in ROWS:
		page.add_option("Row %d" % i, func() -> void: pass)
	_frame.set_root(page)
	await wait_process_frames(3)
	return page


func _send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	await get_tree().process_frame


func _key(pressed: bool, echo: bool = false) -> InputEventKey:
	var event := InputEventKey.new()
	event.keycode = KEY_DOWN
	event.physical_keycode = KEY_DOWN
	event.pressed = pressed
	event.echo = echo
	return event


func _pad_button(pressed: bool) -> InputEventJoypadButton:
	var event := InputEventJoypadButton.new()
	event.button_index = JOY_BUTTON_DPAD_DOWN
	event.pressed = pressed
	return event


func _stick(value: float) -> InputEventJoypadMotion:
	var event := InputEventJoypadMotion.new()
	event.axis = JOY_AXIS_LEFT_Y
	event.axis_value = value
	return event


func _row_of(page: MenuScreen) -> int:
	var holder: Control = page.focused_option()
	return holder.get_index() if holder != null else -1


## Holds one source for about a second and returns how far the highlight went; then lets go and checks it stops.
func _hold_and_count(down: Array[InputEvent], up: InputEvent, row_now: Callable, jitter: InputEvent = null) -> int:
	var start: int = row_now.call()
	for event: InputEvent in down:
		await _send(event)
	var until: int = Time.get_ticks_msec() + 1000
	while Time.get_ticks_msec() < until:
		if jitter != null:
			await _send(jitter.duplicate())
		else:
			await get_tree().process_frame
	await _send(up)
	var moved: int = int(row_now.call()) - start
	await wait_seconds(0.5)
	assert_eq(int(row_now.call()) - start, moved, "released: it stops")
	return moved


func test_holding_the_arrow_key_walks_an_option_list() -> void:
	var page: MenuScreen = await _option_list()
	page.focus_first()
	var moved: int = await _hold_and_count([_key(true)], _key(false), func() -> int: return _row_of(page), _key(true, true))
	assert_between(moved, 5, 12, "one on the press, then ~0.1 s steps after 0.35 s; key echoes add nothing")


func test_holding_the_dpad_walks_an_option_list() -> void:
	var page: MenuScreen = await _option_list()
	page.focus_first()
	var moved: int = await _hold_and_count([_pad_button(true)], _pad_button(false), func() -> int: return _row_of(page))
	assert_between(moved, 5, 12)


func test_holding_the_stick_walks_an_option_list_despite_jitter() -> void:
	var page: MenuScreen = await _option_list()
	page.focus_first()
	var moved: int = await _hold_and_count([_stick(0.9)], _stick(0.0), func() -> int: return _row_of(page), _stick(0.95))
	assert_between(moved, 5, 12, "every jittering motion past the deadzone is not a move of its own")


func test_a_single_tap_still_moves_exactly_one_row() -> void:
	var page: MenuScreen = await _option_list()
	page.focus_first()
	await _send(_key(true))
	await _send(_key(false))
	await wait_seconds(0.6)
	assert_eq(_row_of(page), 1)


func test_holding_walks_the_ship_list_with_each_source() -> void:
	var list: ShipListScreen = await _ship_list()
	var sources: Array[Array] = [
		[_key(true), _key(false)], [_pad_button(true), _pad_button(false)], [_stick(0.9), _stick(0.0)]]
	for pair: Array in sources:
		list.model.home()
		list.jump(&"home")
		await wait_process_frames(2)
		var row_now := func() -> int: return list.model.ships().find(list.highlighted())
		var moved: int = await _hold_and_count([pair[0]], pair[1], row_now)
		assert_between(moved, 5, 12, "the ship list walks several ships while held")
