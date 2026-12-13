extends GutTest
## Godot's built-in fullscreen toggle (Alt+Enter, Ctrl+Cmd+F) toggles without its key also selecting on a radial menu,
## accepting in a menu or giving an order.

const ACTION: StringName = &"ui_toggle_fullscreen"


## What the menus would see: every node's `_input` after the guard's.
class Listener:
	extends Node

	var accepts: int = 0

	func _input(event: InputEvent) -> void:
		if event.is_action_pressed(&"ui_accept"):
			accepts += 1


var _listener: Listener
var _source: GodotInputSource
var _button: Button
var _presses: int = 0


func before_all() -> void:
	ControlProfiles.store.default_profile().apply_to_input_map()


func before_each() -> void:
	_release_everything()
	_source = GodotInputSource.new()
	_presses = 0
	_button = add_child_autofree(Button.new()) as Button
	_button.pressed.connect(func() -> void: _presses += 1)
	_button.grab_focus()
	_listener = add_child_autofree(Listener.new()) as Listener
	await wait_process_frames(2)


func after_each() -> void:
	_release_everything()


func test_the_toggle_is_on() -> void:
	assert_true(get_tree().root.is_fullscreen_shortcut_enabled(), "the engine's shortcut stays on")
	assert_true(InputMap.has_action(ACTION))


func test_alt_enter_reaches_neither_the_menu_nor_the_radial_select() -> void:
	_key(KEY_ALT, true)
	_key(KEY_ENTER, true, true)
	assert_false(_source.is_pressed(InputAdapter.RADIAL_SELECT), "radial_select")
	_key(KEY_ENTER, false, true)
	_key(KEY_ALT, false)
	assert_eq(_listener.accepts, 0, "ui_accept")
	assert_eq(_presses, 0, "the focused button")


func test_the_chord_stays_taken_until_enter_is_released() -> void:
	_key(KEY_ALT, true)
	_key(KEY_ENTER, true, true)
	_key(KEY_ALT, false)
	assert_false(_source.is_pressed(InputAdapter.RADIAL_SELECT), "Alt let go first")
	_key(KEY_ENTER, false)
	assert_eq(_presses, 0, "the focused button")
	_key(KEY_ENTER, true)
	assert_true(_source.is_pressed(InputAdapter.RADIAL_SELECT), "a fresh Enter selects")
	_key(KEY_ENTER, false)
	assert_eq(_presses, 1, "a fresh Enter accepts")
	assert_eq(_listener.accepts, 1, "ui_accept")


func test_ctrl_cmd_f_gives_no_comms_order() -> void:
	var chord := InputEventKey.new()
	chord.keycode = KEY_F
	chord.ctrl_pressed = true
	chord.meta_pressed = true
	InputMap.action_add_event(ACTION, chord)  # the macOS default, added so every OS tests it
	_key(KEY_CTRL, true)
	_key(KEY_META, true)
	_key(KEY_F, true, false, true)
	assert_false(_source.is_pressed(InputAdapter.COMMS_MENU), "comms_menu")
	_key(KEY_F, false, false, true)
	_key(KEY_META, false)
	_key(KEY_CTRL, false)
	InputMap.action_erase_event(ACTION, chord)


func test_the_guard_stays_ahead_of_a_scene_added_later() -> void:
	var scene: Node = add_child_autofree(Node.new())
	var later := Node.new()
	get_tree().root.add_child(later)
	await wait_process_frames(2)
	assert_eq(get_tree().root.get_child(-1), FullscreenChord as Node)
	assert_not_null(scene)
	later.free()


func _key(code: Key, pressed: bool, alt: bool = false, ctrl_meta: bool = false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.alt_pressed = alt
	event.ctrl_pressed = ctrl_meta
	event.meta_pressed = ctrl_meta
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


func _release_everything() -> void:
	for code: Key in [KEY_ENTER, KEY_F, KEY_ALT, KEY_CTRL, KEY_META]:
		_key(code, false)
