extends GutTest
## `ControlSymbols`: which symbol a line of text shows for a control, on the device used last and as it is bound now.

const PAD: InputSource.Device = InputSource.Device.PAD
const KEYS: InputSource.Device = InputSource.Device.KEYS

var bound: Dictionary = {}  # action -> Array[InputEvent]


func before_each() -> void:
	PadLayout.active = PadLayout.XBOX_360
	bound = {
		&"autotrack": [_button(JOY_BUTTON_X), _key(KEY_TAB), _mouse(MOUSE_BUTTON_XBUTTON1)],
		&"target_cycle": [_button(JOY_BUTTON_B)],
		&"target_next": [_key(KEY_T), _mouse(MOUSE_BUTTON_RIGHT)],
		&"main_left": [_axis(JOY_AXIS_TRIGGER_LEFT, 1.0), _key(KEY_Q), _key(KEY_W)],
		&"main_right": [_axis(JOY_AXIS_TRIGGER_RIGHT, 1.0), _key(KEY_E), _key(KEY_W)],
		&"pitch_up": [_axis(JOY_AXIS_RIGHT_Y, 1.0)],
		&"pitch_down": [_axis(JOY_AXIS_RIGHT_Y, -1.0)],
		&"camera_look": [_button(JOY_BUTTON_LEFT_STICK), _key(KEY_ALT), _mouse(MOUSE_BUTTON_MIDDLE)],
		&"toggle_camera": [_key(KEY_G)],
		&"nothing": [],
	}


func after_all() -> void:
	PadLayout.active = PadLayout.XBOX_360


func _events(action: StringName) -> Array:
	return bound.get(action, [])


func _button(index: JoyButton) -> InputEventJoypadButton:
	var e := InputEventJoypadButton.new()
	e.button_index = index
	return e


func _axis(axis: JoyAxis, value: float) -> InputEventJoypadMotion:
	var e := InputEventJoypadMotion.new()
	e.axis = axis
	e.axis_value = value
	return e


func _key(code: Key) -> InputEventKey:
	var e := InputEventKey.new()
	e.physical_keycode = code
	return e


func _mouse(index: MouseButton) -> InputEventMouseButton:
	var e := InputEventMouseButton.new()
	e.button_index = index
	return e


# The text with its marks in square brackets, to read in a failure.
func _shown(marked: String) -> String:
	return marked.replace(ControlSymbols.OPEN, "[").replace(ControlSymbols.CLOSE, "]")


func _read(text: String, device: InputSource.Device) -> String:
	return _shown(ControlSymbols.resolve(text, device, _events))


func _check(entry: Dictionary, device: InputSource.Device) -> String:
	var check := ControlCheck.new()
	check.actions.assign(entry["actions"])
	check.need_all = entry.get("all", false)
	check.press = entry.get("press", &"press")
	check.pad_extra = entry.get("pad", "")
	check.keys_extra = entry.get("keys", "")
	check.held = entry.get("held", false)
	return _shown(ControlSymbols.for_check(check, device, _events))


func test_a_line_shows_the_control_of_the_device_used_last() -> void:
	var line: String = "Tap {action:autotrack}. Then hold {action:target_cycle,target_next}."
	assert_eq(_read(line, PAD), "Tap [pad:x]. Then hold [pad:b].")
	assert_eq(_read(line, KEYS), "Tap [key:TAB] / [mouse:4]. Then hold [key:T] / [mouse:2].")
	assert_eq(_read("No control here.", PAD), "No control here.")


func test_a_rebind_shows_and_an_unbound_control_says_so() -> void:
	bound[&"autotrack"] = [_axis(JOY_AXIS_LEFT_X, -1.0), _key(KEY_LEFT)]
	assert_eq(_read("{action:autotrack}", PAD), "[pad:ls:l]")
	assert_eq(_read("{action:autotrack}", KEYS), "[key:LEFT]")
	assert_eq(_read("{action:toggle_camera}", PAD), "[key:G]", "the pad has none: the key's own symbol tells which device")
	assert_eq(_read("{action:nothing}", PAD), ControlText.UNBOUND)


func test_every_part_of_the_pad_and_the_mouse_has_a_symbol() -> void:
	for widget: StringName in PadLegend.WIDGETS:
		assert_string_starts_with(ControlSymbols.of_widget(widget), "pad:")
	assert_eq(ControlSymbols.of_event(_button(JOY_BUTTON_DPAD_RIGHT)), "pad:dpad:r")
	assert_eq(ControlSymbols.of_event(_button(JOY_BUTTON_GUIDE)), "", "the game does not use it")
	assert_eq(ControlSymbols.of_event(_mouse(MOUSE_BUTTON_XBUTTON2)), "mouse:5", "the number on the mouse, not the engine's")
	assert_eq(ControlSymbols.of_event(_mouse(MOUSE_BUTTON_WHEEL_DOWN)), "mouse:wheel:d")


func test_a_check_shows_its_buttons_together_or_as_a_choice() -> void:
	var pods: Dictionary = {"actions": [&"main_left", &"main_right"], "all": true}
	assert_eq(_check(pods, PAD), "[pad:lt] + [pad:rt]")
	assert_eq(_check(pods, KEYS), "[key:W]", "the one key that does both")
	var pitch: Dictionary = {"actions": [&"pitch_up", &"pitch_down"], "keys": "MOUSE"}
	assert_eq(_check(pitch, PAD), "[pad:rs:ud]", "one stick, both ways")
	assert_eq(_check(pitch, KEYS), "[mouse:move]")
	assert_eq(_check({"actions": [&"toggle_camera"], "keys": "MOUSE WHEEL DOWN"}, KEYS), "[key:G] / [mouse:wheel:d]")
	assert_eq(_check({"actions": [&"autotrack"], "press": &"hold"}, PAD), "HOLD [pad:x]")
	assert_eq(_check({"actions": [&"nothing"]}, PAD), ControlText.UNBOUND)


func test_what_goes_with_a_held_button_is_joined_to_it() -> void:
	var look: Dictionary = {"actions": [&"camera_look"], "press": &"hold", "held": true, "pad": "R STICK", "keys": "MOUSE"}
	assert_eq(_check(look, PAD), "HOLD [pad:l3] + [pad:rs]")
	assert_eq(_check(look, KEYS), "HOLD [key:ALT] / [mouse:3] + [mouse:move]")


func test_every_check_of_the_tutorial_has_symbols_it_knows() -> void:
	var book: ControlCheckBook = ControlCheckBook.load_file()["book"]
	for id: StringName in book.ids():
		var check: ControlCheck = book.make(id)
		for extra: String in [check.pad_extra, check.keys_extra]:
			assert_true(extra.is_empty() or ControlSymbols.NAMED.has(extra), "%s: %s" % [id, extra])
		for device: InputSource.Device in [PAD, KEYS]:
			assert_string_contains(ControlSymbols.for_check(check, device), ControlSymbols.OPEN, String(id))


func test_the_words_of_a_symbol_are_the_games() -> void:
	var line: String = "Hold {action:autotrack}."
	assert_eq(ControlSymbols.plain(ControlSymbols.resolve(line, KEYS, _events)), ControlText.resolve(line, KEYS, _events))
	assert_eq(ControlSymbols.plain(ControlSymbols.resolve(line, PAD, _events)), "Hold X.")
	assert_eq(ControlSymbols.name_of("pad:rs:ud"), "R STICK UP/DOWN")
	PadLayout.active = PadLayout.SWITCH
	assert_eq(ControlSymbols.name_of("pad:x"), "Y", "the letter printed there on the pad in use")
	PadLayout.active = PadLayout.PLAYSTATION
	var words: Array = ["pad:a", "pad:b", "pad:x", "pad:y"].map(ControlSymbols.name_of)
	assert_eq(words, ["CROSS", "CIRCLE", "SQUARE", "TRIANGLE"], "drawn as signs, read as words")
