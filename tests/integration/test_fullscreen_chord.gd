extends GutTest
## Godot's built-in fullscreen toggle (Alt+Enter, Ctrl+Cmd+F) toggles without its key also selecting on a radial menu,
## accepting in a menu or giving an order.

const ACTION: StringName = &"ui_toggle_fullscreen"


## What the menus would see: a press nothing has handled, as `MenuScreen._unhandled_input` reads it, key echoes included.
class Listener:
	extends Node

	var accepts: int = 0

	func _unhandled_input(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_accept", true):
			accepts += 1


var _listener: Listener
var _source: GodotInputSource
var _mode_before: Window.Mode
var _mac_chord: InputEventKey
var _mac_chord_added: bool = false


func before_all() -> void:
	_mode_before = get_tree().root.mode  # the chords toggle a real window in a windowed run
	ControlProfiles.store.default_profile().apply_to_input_map()
	_mac_chord = InputEventKey.new()
	_mac_chord.keycode = KEY_F
	_mac_chord.ctrl_pressed = true
	_mac_chord.meta_pressed = true


func before_each() -> void:
	_release_everything()
	_mac_chord_added = not InputMap.action_has_event(ACTION, _mac_chord)  # macOS has it already; elsewhere it is added to test it
	if _mac_chord_added:
		InputMap.action_add_event(ACTION, _mac_chord)
	_source = GodotInputSource.new()
	_listener = add_child_autofree(Listener.new()) as Listener
	await wait_process_frames(2)


func after_each() -> void:
	_release_everything()
	if _mac_chord_added:
		InputMap.action_erase_event(ACTION, _mac_chord)


func after_all() -> void:
	get_tree().root.mode = _mode_before


func test_the_toggle_is_on() -> void:
	assert_true(get_tree().root.is_fullscreen_shortcut_enabled(), "the engine's shortcut stays on")
	assert_true(InputMap.has_action(ACTION))


func test_the_chord_toggles_a_window() -> void:
	if DisplayServer.get_name() == "headless":
		pending("needs a window: headless never changes mode")
		return
	var was_full: bool = _is_fullscreen()
	for full: bool in [not was_full, was_full]:
		_key(KEY_ALT, true)
		_key(KEY_ENTER, true, true)
		_key(KEY_ENTER, false, true)
		_key(KEY_ALT, false)
		await wait_process_frames(30)
		assert_eq(_is_fullscreen(), full)


func test_an_echo_after_alt_is_let_go_stays_taken() -> void:
	_key(KEY_ALT, true)
	_key(KEY_ENTER, true, true)
	_key(KEY_ALT, false)
	_key(KEY_ENTER, true, false, false, true)
	assert_eq(_listener.accepts, 0, "ui_accept")
	assert_false(_source.is_pressed(InputAdapter.RADIAL_SELECT), "radial_select")
	assert_eq(FullscreenChord.held(), "Enter")
	_key(KEY_ENTER, false)
	assert_eq(FullscreenChord.held(), "")


func test_alt_pressed_while_enter_repeats_takes_nothing() -> void:
	_key(KEY_ENTER, true)
	_key(KEY_ALT, true)
	_key(KEY_ENTER, true, true, false, true)
	assert_true(_source.is_pressed(InputAdapter.RADIAL_SELECT), "the Enter already held keeps selecting")
	assert_eq(FullscreenChord.held(), "", "the engine toggles on no echo")


func test_alt_enter_reaches_neither_the_menu_nor_the_radial_select() -> void:
	_key(KEY_ALT, true)
	_key(KEY_ENTER, true, true)
	assert_false(_source.is_pressed(InputAdapter.RADIAL_SELECT), "radial_select")
	_key(KEY_ENTER, false, true)
	_key(KEY_ALT, false)
	assert_eq(_listener.accepts, 0, "ui_accept")


func test_the_chord_stays_taken_until_enter_is_released() -> void:
	_key(KEY_ALT, true)
	_key(KEY_ENTER, true, true)
	_key(KEY_ALT, false)
	assert_false(_source.is_pressed(InputAdapter.RADIAL_SELECT), "Alt let go first")
	_key(KEY_ENTER, false)
	_key(KEY_ENTER, true)
	assert_true(_source.is_pressed(InputAdapter.RADIAL_SELECT), "a fresh Enter selects")
	_key(KEY_ENTER, false)
	assert_eq(_listener.accepts, 1, "a fresh Enter accepts")


func test_ctrl_cmd_f_gives_no_comms_order() -> void:
	_key(KEY_CTRL, true)
	_key(KEY_META, true)
	_key(KEY_F, true, false, true)
	assert_false(_source.is_pressed(InputAdapter.COMMS_MENU), "comms_menu")


func test_a_plain_f_after_the_chord_opens_comms() -> void:
	_key(KEY_CTRL, true)
	_key(KEY_META, true)
	_key(KEY_F, true, false, true)
	_key(KEY_F, false, false, true)
	_key(KEY_META, false)
	_key(KEY_CTRL, false)
	_key(KEY_F, true)
	assert_true(_source.is_pressed(InputAdapter.COMMS_MENU), "the same F again")
	_key(KEY_F, false)
	# On another layout the chord's F sits elsewhere: the key at F's place is not part of it.
	_send(KEY_F, KEY_Y, true, false, true)
	_key(KEY_F, true)
	assert_true(_source.is_pressed(InputAdapter.COMMS_MENU), "the physical F, with the chord on the physical Y")


func test_a_chord_with_no_physical_code_is_taken_too() -> void:
	_send(KEY_ALT, KEY_NONE, true)
	_send(KEY_ENTER, KEY_NONE, true, true)
	assert_true(FullscreenChord.takes(InputMap.action_get_events(InputAdapter.RADIAL_SELECT).filter(
			func(event: InputEvent) -> bool: return event is InputEventKey)[0] as InputEventKey), "the physical binding")
	_send(KEY_ALT, KEY_NONE, false)
	assert_eq(FullscreenChord.held(), "Enter", "letting Alt go leaves Enter taken")
	assert_eq(_listener.accepts, 0, "ui_accept")
	_send(KEY_ENTER, KEY_NONE, false)
	assert_eq(FullscreenChord.held(), "")


func test_the_guard_stays_ahead_of_a_scene_added_later() -> void:
	var later := Node.new()
	get_tree().root.add_child(later)
	await wait_process_frames(2)
	assert_eq(get_tree().root.get_child(-1), FullscreenChord as Node)
	later.free()


func _is_fullscreen() -> bool:
	var mode: Window.Mode = get_tree().root.mode
	return mode == Window.MODE_FULLSCREEN or mode == Window.MODE_EXCLUSIVE_FULLSCREEN


func _key(code: Key, pressed: bool, alt: bool = false, ctrl_meta: bool = false, echo: bool = false) -> void:
	_send(code, code, pressed, alt, ctrl_meta, echo)


func _send(code: Key, physical: Key, pressed: bool, alt: bool = false, ctrl_meta: bool = false, echo: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = physical
	event.alt_pressed = alt
	event.ctrl_pressed = ctrl_meta
	event.meta_pressed = ctrl_meta
	event.pressed = pressed
	event.echo = echo
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_everything() -> void:
	for code: Key in [KEY_ENTER, KEY_F, KEY_Y, KEY_ALT, KEY_CTRL, KEY_META]:
		_key(code, false)
	_send(KEY_F, KEY_Y, false)
	_send(KEY_ENTER, KEY_NONE, false)
	_send(KEY_ALT, KEY_NONE, false)
