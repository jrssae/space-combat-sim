extends GutTest
## project.godot [input] must match architecture §6.1 exactly, using only the standard SDL layout.

# action -> [kind, index, sign] for its pad binding ("axis" sign is the axis_value direction).
const PAD_BINDINGS: Dictionary = {
	&"main_right": ["axis", JOY_AXIS_TRIGGER_RIGHT, 1],
	&"main_left": ["axis", JOY_AXIS_TRIGGER_LEFT, 1],
	&"retro_right": ["button", JOY_BUTTON_RIGHT_SHOULDER, 0],
	&"retro_left": ["button", JOY_BUTTON_LEFT_SHOULDER, 0],
	&"pitch_down": ["axis", JOY_AXIS_RIGHT_Y, -1],
	&"pitch_up": ["axis", JOY_AXIS_RIGHT_Y, 1],
	&"strafe_left": ["axis", JOY_AXIS_LEFT_X, -1],
	&"strafe_right": ["axis", JOY_AXIS_LEFT_X, 1],
	&"strafe_down": ["axis", JOY_AXIS_LEFT_Y, 1],
	&"strafe_up": ["axis", JOY_AXIS_LEFT_Y, -1],
	&"yaw_left": ["axis", JOY_AXIS_RIGHT_X, -1],
	&"yaw_right": ["axis", JOY_AXIS_RIGHT_X, 1],
	&"target_cycle": ["button", JOY_BUTTON_B, 0],
	&"weapon_next": ["button", JOY_BUTTON_DPAD_DOWN, 0],
	&"fire": ["button", JOY_BUTTON_A, 0],
	&"toggle_flight_assist": ["button", JOY_BUTTON_DPAD_UP, 0],
	&"toggle_running_lights": ["button", JOY_BUTTON_DPAD_LEFT, 0],
	&"comms_menu": ["button", JOY_BUTTON_DPAD_RIGHT, 0],
	&"brake": ["button", JOY_BUTTON_RIGHT_STICK, 0],
	&"autotrack": ["button", JOY_BUTTON_X, 0],
	&"camera_look": ["button", JOY_BUTTON_LEFT_STICK, 0],
	&"toggle_camera": ["button", JOY_BUTTON_Y, 0],
	&"reset_ship": ["button", JOY_BUTTON_BACK, 0],
	&"pause": ["button", JOY_BUTTON_START, 0],
}

# The pad reaches roll through the right stick's diagonals (the roll actions are the keys), and targets with B
# (target_cycle) instead of target_next (M3-T15).
const KEYBOARD_ONLY: Array[StringName] = [
	&"debug_toggle_overlay", &"target_ahead", &"target_prev", &"screenshot",
	&"wing_attack", &"wing_form", &"wing_engage", &"wing_cover", &"roll_left", &"roll_right", &"target_next",
	&"wing_dock", &"wing_form_hold", &"wing_hold", &"subsystem_next",
	&"roll_left_climb", &"roll_right_climb", &"roll_left_dive", &"roll_right_dive",
]

# The left-hand keyboard (architecture §6.1; layout B of M3-T01, remapped by M10-T104, Q125): every flight key under the left
# hand, because the right hand flies the mouse. action -> physical keys in event order (an action not listed has none). The
# mouse flies pitch and yaw, so those have no keys; target_prev is the wheel and target_ahead has no key. Q/E and Z/C roll while
# climbing and diving; the plain roll actions have no key. Keys 1-4 give the wing orders (M3-T07). Alt, the rest of the number
# row and ` are unbound (Alt frees the mouse, ` is the console).
const KEYS_B: Dictionary = {
	&"main_left": [KEY_W],
	&"main_right": [KEY_W],
	&"retro_left": [KEY_S],
	&"retro_right": [KEY_S],
	&"strafe_up": [KEY_SPACE],
	&"strafe_down": [KEY_CTRL],
	&"strafe_left": [KEY_A],
	&"strafe_right": [KEY_D],
	&"roll_left_climb": [KEY_Q],
	&"roll_right_climb": [KEY_E],
	&"roll_left_dive": [KEY_Z],
	&"roll_right_dive": [KEY_C],
	&"brake": [KEY_X],
	&"autotrack": [KEY_TAB],
	&"weapon_next": [KEY_V],
	&"target_next": [KEY_T],
	&"toggle_flight_assist": [KEY_R],
	&"toggle_camera": [KEY_G],
	&"pause": [KEY_ESCAPE],
	&"reset_ship": [KEY_BACKSPACE],
	&"screenshot": [KEY_N, KEY_PRINT],
	&"debug_toggle_overlay": [KEY_F3],
	&"wing_attack": [KEY_1],
	&"wing_form": [KEY_2],
	&"wing_engage": [KEY_3],
	&"wing_cover": [KEY_4],
	&"toggle_running_lights": [KEY_5],
	&"wing_dock": [KEY_6],
	&"wing_form_hold": [KEY_7],
	&"wing_hold": [KEY_8],
	&"comms_menu": [KEY_F],
	&"subsystem_next": [KEY_9],  # a direct cycle of the targeted capital's subsystems; X's long press does it on the pad (M10-T18)
}

# action -> mouse buttons in event order (an action not listed has none).
const MOUSE_B: Dictionary = {
	&"fire": [MOUSE_BUTTON_LEFT],
	&"target_next": [MOUSE_BUTTON_RIGHT],
	&"camera_look": [MOUSE_BUTTON_MIDDLE],
	&"autotrack": [MOUSE_BUTTON_XBUTTON1],
	&"weapon_next": [MOUSE_BUTTON_XBUTTON2],
}

# The left block of a US keyboard: the 1-5, Q-T, A-G and Z-B columns, Shift, Caps Lock, Tab, Space and Ctrl. The number keys
# are the wing orders (M3-T07), F the comms menu (M10-T104).
const LEFT_BLOCK: Array[Key] = [
	KEY_1, KEY_2, KEY_3, KEY_4, KEY_5,
	KEY_Q, KEY_W, KEY_E, KEY_R, KEY_T, KEY_A, KEY_S, KEY_D, KEY_F, KEY_G, KEY_Z, KEY_X, KEY_C, KEY_V, KEY_B,
	KEY_SHIFT, KEY_CAPSLOCK, KEY_TAB, KEY_SPACE, KEY_CTRL,
]

# The only keys outside the left block, each for one housekeeping action.
const OUTSIDE_THE_BLOCK: Dictionary = {
	KEY_ESCAPE: [&"pause"],
	KEY_BACKSPACE: [&"reset_ship"],
	KEY_N: [&"screenshot"],
	KEY_PRINT: [&"screenshot"],
	KEY_F3: [&"debug_toggle_overlay"],
	KEY_6: [&"wing_dock"],  # the next key of the number row: the wing's order to dock (M8-T06)
	KEY_7: [&"wing_form_hold"],  # and the two after it: the hold-fire orders (M8-T19)
	KEY_8: [&"wing_hold"],
	KEY_9: [&"subsystem_next"],
}


func before_all() -> void:
	# These tests pin project.godot's map. A saved control profile (settings.control_profile) may have replaced it
	# at start-up, so put the default snapshot back first (ControlProfile tests cover the profiles themselves).
	ControlProfiles.store.default_profile().apply_to_input_map()


func test_every_action_exists() -> void:
	for action: StringName in InputAdapter.ACTIONS:
		assert_true(InputMap.has_action(action), "InputMap has %s" % action)


func test_pad_bindings_match_the_layout() -> void:
	assert_eq(PAD_BINDINGS.size() + KEYBOARD_ONLY.size(), InputAdapter.ACTIONS.size(), "table covers every action")
	for action: StringName in PAD_BINDINGS.keys():
		var expected: Array = PAD_BINDINGS[action]
		var found: bool = false
		for event: InputEvent in InputMap.action_get_events(action):
			if expected[0] == "axis" and event is InputEventJoypadMotion:
				var m := event as InputEventJoypadMotion
				found = found or (m.axis == expected[1] and signf(m.axis_value) == float(expected[2]))
			elif expected[0] == "button" and event is InputEventJoypadButton:
				found = found or (event as InputEventJoypadButton).button_index == expected[1]
		assert_true(found, "%s bound to %s %s" % [action, expected[0], expected[1]])


func test_only_standard_sdl_indices_and_any_device() -> void:
	for action: StringName in InputAdapter.ACTIONS:
		var pad_events: int = 0
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventJoypadMotion:
				pad_events += 1
				var axis: int = (event as InputEventJoypadMotion).axis
				assert_between(axis, 0, 5, "%s axis index" % action)
			elif event is InputEventJoypadButton:
				pad_events += 1
				var button: int = (event as InputEventJoypadButton).button_index
				assert_between(button, 0, 14, "%s button index" % action)
				assert_ne(button, JOY_BUTTON_GUIDE, "%s must not use Guide" % action)
			if event is InputEventJoypadMotion or event is InputEventJoypadButton:
				assert_eq(event.device, -1, "%s binds any pad" % action)
		if not KEYBOARD_ONLY.has(action):
			assert_gt(pad_events, 0, "%s has a pad binding" % action)


func test_every_action_is_reachable_from_somewhere() -> void:
	# The mouse wheel covers target_prev and the target menu target_ahead; the right stick's diagonals and the banked-roll keys
	# cover the plain roll actions (M10-T104). Pitch and yaw keep their pad bindings and the mouse's motion.
	var eventless: Array[StringName] = [&"target_ahead", &"target_prev", &"roll_left", &"roll_right"]
	for action: StringName in InputAdapter.ACTIONS:
		var count: int = InputMap.action_get_events(action).size()
		if eventless.has(action):
			assert_eq(count, 0, "%s: no key, no pad button (reached another way)" % action)
		else:
			assert_gt(count, 0, "%s has a binding" % action)


func test_keyboard_layout_b_is_exactly_the_table() -> void:
	for action: StringName in InputAdapter.ACTIONS:
		var keys: Array = []
		var buttons: Array = []
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				var key := event as InputEventKey
				assert_eq(key.keycode, KEY_NONE, "%s: a physical key, not a logical one" % action)
				assert_false(key.shift_pressed or key.ctrl_pressed or key.alt_pressed or key.meta_pressed,
						"%s: no modifier flags" % action)
				keys.append(key.physical_keycode)
			elif event is InputEventMouseButton:
				buttons.append((event as InputEventMouseButton).button_index)
		assert_eq(keys, KEYS_B.get(action, []), "%s: keys" % action)
		assert_eq(buttons, MOUSE_B.get(action, []), "%s: mouse buttons" % action)


func test_no_flight_key_is_right_of_the_g_b_column() -> void:
	for action: StringName in InputAdapter.ACTIONS:
		for event: InputEvent in InputMap.action_get_events(action):
			if not event is InputEventKey:
				continue
			var key: Key = (event as InputEventKey).physical_keycode
			if LEFT_BLOCK.has(key):
				continue
			var owners: Array = OUTSIDE_THE_BLOCK.get(key, [])
			assert_true(owners.has(action), "%s: %s is outside the left block" % [action, OS.get_keycode_string(key)])


func test_pitch_and_yaw_have_no_keys_because_the_mouse_flies() -> void:
	for action: StringName in [&"pitch_down", &"pitch_up", &"yaw_left", &"yaw_right"]:
		for event: InputEvent in InputMap.action_get_events(action):
			assert_false(event is InputEventKey or event is InputEventMouseButton, "%s: pad only" % action)


func test_console_key_is_never_bound() -> void:
	# Godot's own ui_* actions are left alone (ui_swap_input_direction is a text-editing shortcut that only
	# reaches focused text fields, after the console has handled `); every game action is checked.
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			continue
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventKey:
				var key := event as InputEventKey
				assert_ne(key.physical_keycode, KEY_QUOTELEFT, "` is the console key (%s)" % action)
				assert_ne(key.physical_keycode, KEY_SECTION, "the ISO console key is not bindable (%s)" % action)
				assert_ne(key.keycode, KEY_QUOTELEFT, "` is the console key (%s)" % action)


func test_both_sides_keys() -> void:
	# W and S fire both pods of a pair; the single-pod keys went with M10-T104 (Q125), so Q, E, A and D drive no pod.
	assert_true(_has_key(&"main_right", KEY_W) and _has_key(&"main_left", KEY_W), "W = both mains")
	assert_true(_has_key(&"retro_right", KEY_S) and _has_key(&"retro_left", KEY_S), "S = both retros")
	for action: StringName in [&"main_left", &"main_right", &"retro_left", &"retro_right"]:
		for key: Key in [KEY_Q, KEY_E, KEY_A, KEY_D]:
			assert_false(_has_key(action, key), "%s: no single-pod key %s" % [action, OS.get_keycode_string(key)])


func test_no_key_does_two_things_in_flight() -> void:
	# M10-T104: every key and mouse button of a flight action belongs to that action alone (W and S drive a pod pair: one thing).
	var pairs: Array = [[&"main_left", &"main_right"], [&"retro_left", &"retro_right"]]
	var owner: Dictionary = {}
	for action: StringName in InputAdapter.ACTIONS:
		for event: InputEvent in InputMap.action_get_events(action):
			var id: String = ControlProfile.descriptor_of(event)
			if id.begins_with("pad:"):
				continue
			if owner.has(id):
				var shared: bool = pairs.has([owner[id], action]) or pairs.has([action, owner[id]])
				assert_true(shared, "%s drives %s and %s" % [id, owner[id], action])
			owner[id] = action


func test_trigger_deadzone() -> void:
	assert_almost_eq(InputMap.action_get_deadzone(&"main_right"), 0.05, 1e-6)
	assert_almost_eq(InputMap.action_get_deadzone(&"strafe_left"), 0.15, 1e-6)


func test_the_right_stick_pitches_and_yaws_and_the_dpad_sides_are_lights_and_free() -> void:
	# M3-T15: the right stick is pitch (Y) and yaw (X), read as one vector (InputAdapter.split_stick rolls on its
	# diagonals); the roll actions are the keys alone. M3-T27: D-pad Left is the running lights; D-pad Right is the comms menu (M5-T07).
	for action: StringName in [&"yaw_left", &"yaw_right", &"pitch_down", &"pitch_up"]:
		assert_almost_eq(InputMap.action_get_deadzone(action), 0.15, 1e-6, "%s: stick deadzone" % action)
		assert_false(_has_pad_button(action), "%s: no pad button" % action)
	for action: StringName in [&"roll_left", &"roll_right"]:
		assert_false(_has_pad_button(action), "%s: no pad button" % action)
		for event: InputEvent in InputMap.action_get_events(action):
			assert_false(event is InputEventJoypadMotion, "%s: no stick axis" % action)
	assert_eq(InputMap.action_get_events(&"roll_left").size() + InputMap.action_get_events(&"roll_right").size(), 0,
			"no plain roll key: Q/E and Z/C roll with pitch (M10-T104)")
	assert_eq(_actions_on_button(JOY_BUTTON_DPAD_LEFT), [&"toggle_running_lights"] as Array[StringName], "D-pad Left: the lights")
	assert_eq(_actions_on_button(JOY_BUTTON_DPAD_RIGHT), [&"comms_menu"] as Array[StringName], "D-pad Right: the comms menu (M5-T07)")


func test_pad_b_cycles_targets_and_dpad_up_toggles_assist() -> void:
	assert_eq(_actions_on_button(JOY_BUTTON_B), [&"target_cycle"] as Array[StringName], "B: tap the nearest enemy, hold the target menu")
	assert_eq(_actions_on_button(JOY_BUTTON_DPAD_UP), [&"toggle_flight_assist"] as Array[StringName])
	assert_false(InputAdapter.EDGE_ACTIONS.has(&"target_cycle"), "a tap-or-hold button: the tap fires on release")
	assert_false(InputAdapter.EDGE_ACTIONS.has(&"target_next"), "and so is target_next")
	assert_true(InputAdapter.EDGE_ACTIONS.has(&"target_ahead"), "an event bound to target_ahead stays a press edge")
	assert_true(_has_key(&"target_next", KEY_T), "keyboard T: the same tap and hold (M10-T104)")
	assert_eq(InputMap.action_get_events(&"target_ahead").size(), 0, "nearest the nose stays an action, unbound (M5-T25)")
	assert_true(_has_mouse(&"target_next", MOUSE_BUTTON_RIGHT), "and so does Mouse 2")
	assert_false(_has_pad_button(&"target_next"), "the pad targets with target_cycle")


func test_the_radial_menus_actions_are_fixed_and_outside_the_profiles() -> void:
	# M5-T25 (the stick moved from the right to the left in M7-T37): the left stick or the arrow keys point, A, Enter or Mouse 1
	# select, B, Backspace or Mouse 2 go back. They are
	# read only while a radial menu is open, so sharing A with fire and B with the target button is the point.
	var expected: Dictionary = {
		&"radial_up": [JOY_AXIS_LEFT_Y, -1.0, KEY_UP], &"radial_down": [JOY_AXIS_LEFT_Y, 1.0, KEY_DOWN],
		&"radial_left": [JOY_AXIS_LEFT_X, -1.0, KEY_LEFT], &"radial_right": [JOY_AXIS_LEFT_X, 1.0, KEY_RIGHT],
	}
	assert_eq(InputAdapter.RADIAL_ACTIONS.size(), 8 + InputAdapter.RADIAL_ENTRIES.size())
	for action: StringName in InputAdapter.RADIAL_ACTIONS:
		assert_true(InputMap.has_action(action), "InputMap has %s" % action)
		assert_false(InputAdapter.ACTIONS.has(action), "%s is not a profile action" % action)
	for action: StringName in expected:
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		assert_eq(events.size(), 2, String(action))
		var motion := events[0] as InputEventJoypadMotion
		assert_eq(motion.axis, expected[action][0], "%s: the left stick, not the right (M7-T37)" % action)
		assert_eq(motion.axis_value, expected[action][1], String(action))
		assert_eq((events[1] as InputEventKey).physical_keycode, expected[action][2], "%s: its arrow key" % action)
		assert_almost_eq(InputMap.action_get_deadzone(action), 0.15, 1e-6)
	var buttons: Dictionary = {&"radial_select": [JOY_BUTTON_A, KEY_ENTER, MOUSE_BUTTON_LEFT],
			&"radial_back": [JOY_BUTTON_B, KEY_BACKSPACE, MOUSE_BUTTON_RIGHT]}
	for action: StringName in buttons:
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		assert_eq(events.size(), 3, String(action))
		assert_eq((events[0] as InputEventJoypadButton).button_index, buttons[action][0], String(action))
		assert_eq((events[1] as InputEventKey).physical_keycode, buttons[action][1], String(action))
		assert_eq((events[2] as InputEventMouseButton).button_index, buttons[action][2], String(action))
	# Q176: a list in a radial menu pages with LB and RB or Page Up and Page Down.
	var pages: Dictionary = {InputAdapter.RADIAL_PAGE_UP: [JOY_BUTTON_LEFT_SHOULDER, KEY_PAGEUP],
			InputAdapter.RADIAL_PAGE_DOWN: [JOY_BUTTON_RIGHT_SHOULDER, KEY_PAGEDOWN]}
	for action: StringName in pages:
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		assert_eq(events.size(), 2, String(action))
		assert_eq((events[0] as InputEventJoypadButton).button_index, pages[action][0], String(action))
		assert_eq((events[1] as InputEventKey).physical_keycode, pages[action][1], String(action))


func test_the_radial_entry_picks_are_the_dpad_and_the_numbered_keys() -> void:
	# M8-T24 (D90): keys 1-8 are entries 1-8, the keyboard only (the D-pad does nothing in a radial menu, maintainer
	# 2026-11-19; a ring has at most eight slices, Q176). Fixed, outside the profiles, read only while a radial menu is open.
	assert_eq(InputAdapter.RADIAL_ENTRIES.size(), 8)
	assert_false(InputMap.has_action(&"radial_entry_9"), "no ring has a ninth entry")
	for i: int in 8:
		var action: StringName = InputAdapter.RADIAL_ENTRIES[i]
		assert_true(InputAdapter.RADIAL_ACTIONS.has(action), String(action))
		assert_false(InputAdapter.ACTIONS.has(action), "%s is not a profile action" % action)
		var events: Array[InputEvent] = InputMap.action_get_events(action)
		assert_eq(events.size(), 1, "%s: one key, no pad button" % action)
		assert_eq((events[0] as InputEventKey).physical_keycode, KEY_1 + i, "%s: key %d" % [action, i + 1])


func _actions_on_button(button: JoyButton) -> Array[StringName]:
	var out: Array[StringName] = []
	for action: StringName in InputAdapter.ACTIONS:
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == button:
				out.append(action)
	return out


func _has_pad_button(action: StringName) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventJoypadButton:
			return true
	return false


func _has_key(action: StringName, key: Key) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventKey and (event as InputEventKey).physical_keycode == key:
			return true
	return false


func _has_mouse(action: StringName, button: MouseButton) -> bool:
	for event: InputEvent in InputMap.action_get_events(action):
		if event is InputEventMouseButton and (event as InputEventMouseButton).button_index == button:
			return true
	return false
