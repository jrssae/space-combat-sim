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
	# A Mac's Alt key is its Option key, and the engine names it so there.
	var alt: String = OS.get_keycode_string(KEY_ALT).to_upper()
	assert_eq(_check(look, KEYS), "HOLD [key:%s] / [mouse:3] + [mouse:move]" % alt)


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


func test_a_mark_goes_through_wrapping_and_capitals_whole() -> void:
	var line: String = "Hold %s or %s now" % [ControlSymbols.key("PAGE UP"), ControlSymbols.mark("pad:rs:ud")]
	assert_eq(line.split(" ").size(), 5, "no space in a mark")
	assert_eq(ControlSymbols.plain(line), "Hold PAGE UP or R STICK UP/DOWN now")
	assert_eq(ControlSymbols.pieces(line.to_upper()).map(func(piece: PackedStringArray) -> String: return piece[1]),
			["", "key:PAGE UP", "", "pad:rs:ud", ""])
	assert_eq(ControlSymbols.plain(line.to_upper()), "HOLD PAGE UP OR R STICK UP/DOWN NOW")


func test_a_menus_button_is_the_one_that_does_the_work_there() -> void:
	PadLayout.active = PadLayout.XBOX_360
	assert_eq(ControlSymbols.plain(ControlSymbols.menu_button(JOY_BUTTON_A)), "A")
	PadLayout.active = PadLayout.SWITCH
	assert_eq(ControlSymbols.plain(ControlSymbols.menu_button(JOY_BUTTON_A)), "A", "a pad that reports by label: the A it has")
	PadLayout.active = PadLayout.PLAYSTATION
	assert_eq(ControlSymbols.plain(ControlSymbols.menu_button(JOY_BUTTON_A)), "CROSS")


func test_the_consoles_line_names_both_devices() -> void:
	var check := ControlCheck.new()
	check.label = "SWITCH IT"
	check.press = &"hold"
	check.actions.assign([&"autotrack"])
	assert_eq(ControlSymbols.line_of(check, _events), "HOLD X / TAB / MOUSE 4: SWITCH IT")
	assert_true(ControlSymbols.is_bound(check, _events))
	check.actions.assign([&"toggle_camera"])
	assert_eq(ControlSymbols.line_of(check, _events), "HOLD G: SWITCH IT", "the pad has none")
	check.actions.assign([&"nothing"])
	assert_eq(ControlSymbols.line_of(check, _events), "NOT BOUND: SWITCH IT")
	assert_false(ControlSymbols.is_bound(check, _events))
	check.keys_extra = "MOUSE"
	assert_true(ControlSymbols.is_bound(check, _events), "an input no action binds is enough")


func test_the_live_bindings_of_the_default_layout_and_a_rebind() -> void:
	var saved: ControlProfile = ControlProfile.from_input_map("saved")
	ControlProfiles.store.default_profile().apply_to_input_map()
	var book: ControlCheckBook = ControlCheckBook.load_file()["book"]
	var expected: Dictionary = {
		&"roll": "R STICK DIAGONAL / Q or E or Z or C",
		&"main_pods": "LT + RT / W",
		&"retros": "LB + RB / S",
		&"strafe_left": "L STICK LEFT / A",
		&"strafe_up": "L STICK UP / SPACE",
		&"assist_off": "D-PAD UP / R",
		&"brake": "HOLD R3 / X",
		&"camera_to_chase": "Y / G / MOUSE WHEEL DOWN",
		&"free_look": "HOLD L3 + R STICK / MMB + MOUSE",
		&"autotrack": "TAP X / TAB / MOUSE 4",
		&"interact": "HOLD X / TAB / MOUSE 4",
		&"target_next": "TAP B / T / RMB",
		&"target_menu": "HOLD B / T / RMB",
		&"wing_form": "D-PAD RIGHT / F or 2",
	}
	for id: StringName in expected:
		var check: ControlCheck = book.make(id)
		assert_eq(ControlSymbols.line_of(check), "%s: %s" % [expected[id], check.title()])
	var profile: ControlProfile = ControlProfile.from_input_map("edit")
	profile.bindings[InputAdapter.TOGGLE_ASSIST] = ["pad:button:11", "key:F9"]
	profile.bindings[InputAdapter.MAIN_LEFT] = ["pad:axis:4+", "key:Q"]
	assert_eq(profile.apply_to_input_map(), PackedStringArray(), "the edited layout applies")
	assert_eq(ControlSymbols.line_of(book.make(&"assist_off")), "D-PAD UP / F9: SWITCH FLIGHT ASSIST OFF")
	assert_eq(ControlSymbols.line_of(book.make(&"main_pods")), "LT + RT / Q + W: FIRE BOTH MAIN PODS", "with no shared key left, each pod's own")
	saved.apply_to_input_map()


func test_a_check_only_the_other_device_can_do_shows_that_one() -> void:
	assert_eq(_check({"actions": [&"target_next"], "press": &"tap"}, PAD), "TAP [key:T] / [mouse:2]")


func test_a_profiles_binding_has_its_symbol_and_the_menus_words_for_it() -> void:
	for layout: StringName in PadLayout.LAYOUTS:
		PadLayout.active = layout
		var profile: ControlProfile = ControlProfiles.store.default_profile()
		var seen: int = 0
		for action: StringName in InputAdapter.ACTIONS:
			for descriptor: String in profile.descriptors_for(action):
				var drawn: String = ControlSymbols.binding(descriptor)
				assert_ne(drawn, "", descriptor)
				assert_eq(ControlSymbols.in_menu_words(drawn), ControlsModel.binding_text(descriptor), "%s on %s" % [descriptor, layout])
				seen += 1
		assert_gt(seen, 50)
	for descriptor: String in ["key:PageUp", "key:Kp 0", "key:F10", "key:BracketLeft", "mouse:9", "mouse:3"]:
		assert_eq(ControlSymbols.in_menu_words(ControlSymbols.binding(descriptor)), ControlsModel.binding_text(descriptor))
	assert_eq(ControlSymbols.binding("pad:button:99"), "", "not one of the game's")
	assert_eq(ControlsModel.binding_mark("pad:button:99"), "pad:button:99")
