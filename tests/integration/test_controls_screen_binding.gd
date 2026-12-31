extends ControlsScreenCase
## The mapping pages' changes: a new control by a press (pad, d-pad, stick, key, mouse; cancel and give-up), the question when it is
## taken, clear and reset, what is refused, and that every change is saved at once.


# A button nothing uses in these tests: Select's action gives it up first.
func _free_a_button() -> void:
	assert_true(ControlProfiles.bind(&"brake", "pad:button:4")["ok"])
	for action: StringName in ControlEdit.users(ControlProfile.from_input_map("live"), "pad:button:4", InputAdapter.BRAKE):
		if ControlEdit.on_side(ControlProfile.from_input_map("live"), action, ControlsModel.PAD).size() == 1:
			assert_true(ControlProfiles.bind(action, "pad:button:8")["ok"])
		assert_true(ControlProfiles.unbind(action, "pad:button:4")["ok"])
	assert_true(ControlProfiles.unbind(&"brake", "pad:button:4")["ok"])


# --- A new control by a press ------------------------------------------------------------------------------------


func test_a_pad_press_is_taken_and_does_not_navigate_or_act() -> void:
	_free_a_button()
	await _open_controls()
	await _start_capture_on(InputAdapter.FIRE)
	assert_string_contains(screen.status(), "Press a button, stick, or trigger for Fire")
	assert_eq(_cell_text(InputAdapter.FIRE), "Press...")
	await _press_button(JOY_BUTTON_BACK)
	assert_eq(ControlEdit.on_side(ControlProfile.from_input_map("live"), InputAdapter.FIRE, ControlsModel.PAD)[0], "pad:button:4")
	assert_false(screen.is_capturing())
	assert_eq(frame.depth(), 2)
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.FIRE, 0), "the focus stays on the control")
	assert_eq(_cell_text(InputAdapter.FIRE), "Back")
	assert_string_contains(screen.status(), "Back now works for Fire. Saved as My controls.")


func test_a_press_on_the_alternate_adds_a_second_control() -> void:
	await _open_controls(ControlsModel.KEYS)
	var first: String = _cell_text(InputAdapter.BRAKE)
	await _start_capture_on(InputAdapter.BRAKE, 1)
	await _press_key(KEY_F9)
	assert_eq(_cell_text(InputAdapter.BRAKE, 0), first, "the primary stays")
	assert_eq(_cell_text(InputAdapter.BRAKE, 1), "F9")
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.BRAKE, 1))


func test_the_dpad_pressed_for_an_action_does_not_move_the_focus() -> void:
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert_eq(screen.current_view(), ControlsScreen.View.CONFLICT)
	assert_eq(_focused_text(), "Move here", "ui_down did not walk the rows")


func test_a_tap_of_b_is_a_press_and_not_a_step_back() -> void:
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_button(JOY_BUTTON_B)
	assert_eq(frame.depth(), 2, "B did not go back")
	assert_eq(screen.current_view(), ControlsScreen.View.CONFLICT)
	assert_true(frame.go_back())
	assert_eq(screen.current_view(), ControlsScreen.View.CONFLICT, "nor does the same press, as the pause action just after")
	screen.advance(ControlsScreen.GRACE_S + 0.1)
	assert_true(frame.go_back())
	assert_eq(screen.current_view(), ControlsScreen.View.LIST, "afterwards Back is Cancel")
	assert_eq(frame.depth(), 2)


func test_holding_b_cancels_the_wait_and_changes_nothing() -> void:
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	var before: PackedStringArray = _bindings(InputAdapter.BRAKE)
	await _dispatch(_button_event(JOY_BUTTON_B, true))
	assert_true(screen.is_capturing(), "B may still turn out to be a tap")
	screen.advance(BindingCapture.CANCEL_HOLD_S + 0.1)
	assert_false(screen.is_capturing())
	assert_eq(screen.status(), "Nothing changed.")
	await _dispatch(_button_event(JOY_BUTTON_B, false))
	assert_eq(_bindings(InputAdapter.BRAKE), before)
	assert_eq(frame.depth(), 2, "letting go of B is not a Back")
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.BRAKE, 0))


func test_a_wait_nobody_answers_gives_up() -> void:
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	var before: PackedStringArray = _bindings(InputAdapter.BRAKE)
	screen.advance(BindingCapture.TIMEOUT_S + 0.1)
	assert_false(screen.is_capturing())
	assert_eq(_bindings(InputAdapter.BRAKE), before)


func test_a_stick_pushed_is_taken_with_its_direction() -> void:
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	for value: float in [0.0, 1.0, 0.0]:
		await _dispatch(_axis_event(JOY_AXIS_LEFT_X, value))
	assert_eq(screen.current_view(), ControlsScreen.View.CONFLICT)
	assert_eq(_focused_text(), "Move here", "the stick did not walk the menu")
	await _pad(&"ui_down")
	screen.advance(1.0)
	await _pad(&"ui_accept")
	assert_has(_bindings(InputAdapter.BRAKE), "pad:axis:0+")


func test_a_mouse_button_is_taken() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on(InputAdapter.BRAKE, 1)
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_XBUTTON2
		event.pressed = pressed
		await _dispatch(event)
	screen.advance(1.0)
	assert_eq(screen.current_view(), ControlsScreen.View.CONFLICT, "it has a use already")
	await _pad(&"ui_accept")
	assert_has(_bindings(InputAdapter.BRAKE), "mouse:9")


func test_shift_and_ctrl_are_keys_like_any_other() -> void:
	await _open_controls(ControlsModel.KEYS)
	for code: Key in [KEY_SHIFT, KEY_CTRL]:
		await _start_capture_on(InputAdapter.SCREENSHOT)
		for pressed: bool in [true, false]:
			var event := InputEventKey.new()
			event.keycode = code
			event.physical_keycode = code
			event.shift_pressed = pressed and code == KEY_SHIFT
			event.ctrl_pressed = pressed and code == KEY_CTRL
			event.pressed = pressed
			await _dispatch(event)
		screen.advance(1.0)
		if screen.current_view() == ControlsScreen.View.CONFLICT:
			await _pad(&"ui_accept")
		assert_eq(_cell_text(InputAdapter.SCREENSHOT), OS.get_keycode_string(code))


func test_each_page_takes_its_own_sides_press_and_says_so() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_button(JOY_BUTTON_X)
	assert_true(screen.is_capturing(), "a controller's button is nothing on the keyboard's page")
	assert_string_contains(screen.status(), "The controller has a page of its own")
	await _dispatch(_button_event(JOY_BUTTON_B, true))
	screen.advance(BindingCapture.CANCEL_HOLD_S + 0.1)
	await _dispatch(_button_event(JOY_BUTTON_B, false))
	assert_false(screen.is_capturing(), "but a held B still cancels, for a player with the pad in hand")
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_key(KEY_F9)
	assert_true(screen.is_capturing(), "nor a key on the controller's page")
	assert_string_contains(screen.status(), "have a page of their own")


func test_the_console_key_is_refused_with_its_reason() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on(InputAdapter.BRAKE)
	var before: PackedStringArray = _bindings(InputAdapter.BRAKE)
	await _press_key(KEY_QUOTELEFT)
	assert_eq(screen.status(), "That key opens the console.")
	assert_eq(_bindings(InputAdapter.BRAKE), before)
	assert_false(DebugConsole.is_open(), "the wait took the key first")


func test_the_legend_and_the_list_follow_a_change_made_elsewhere() -> void:
	await _open_controls()
	assert_true(ControlProfiles.bind(&"brake", "pad:button:2")["ok"])  # the console's bind
	assert_eq(_cell_text(InputAdapter.BRAKE, 1), "X")
	assert_string_contains(frame.pad_diagram().legend.label_for(&"x"), "Brake")
	assert_string_contains(_focused_text(), "Profile: Standard", "the focus is kept")


# --- A control that is taken -------------------------------------------------------------------------------------


# What the question says under its answers.
func _answer() -> String:
	return (screen.get_child(-1) as Label).text


func test_what_an_answer_does_stands_right_under_the_answers() -> void:
	await _press_fire_for_the_brake()
	var help := screen.get_child(-1) as Label
	var cancel := screen.get_child(-2) as Button
	assert_eq(cancel.text, "Cancel")
	assert_almost_eq(help.global_position.y, cancel.get_global_rect().end.y, 12.0)
	assert_eq(frame.detail_text(), "", "and nowhere else")
	await _pad(&"ui_down")
	assert_string_contains(_answer(), "at the same time")


func test_the_question_and_the_message_name_the_target_button_as_its_row_does() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_key(KEY_T)
	screen.advance(1.0)
	assert_eq((screen.get_node(^"%Heading") as Label).text, "T is already used for Target / target menu")
	assert_string_ends_with(_answer(), "no longer for Target / target menu.")


func test_the_question_names_the_actions_in_the_pages_order() -> void:
	var live: ControlProfile = ControlProfile.from_input_map("live")
	for action: StringName in [InputAdapter.RESET_SHIP, InputAdapter.PAUSE, InputAdapter.TARGET_NEXT, InputAdapter.FIRE]:
		live.bindings[action] = (live.bindings[action] as Array) + ["key:K"]
	assert_eq(ControlEdit.users(live, "key:K", InputAdapter.BRAKE),
			[InputAdapter.FIRE, InputAdapter.TARGET_NEXT, InputAdapter.PAUSE, InputAdapter.RESET_SHIP] as Array[StringName])


# Presses fire's button for the brake, which opens the question.
func _press_fire_for_the_brake() -> void:
	await _open_controls()
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_button(JOY_BUTTON_A)  # A is ui_accept too: it must not answer the question
	screen.advance(1.0)
	assert_eq(screen.current_view(), ControlsScreen.View.CONFLICT)
	assert_eq((screen.get_node(^"%Heading") as Label).text, "A is already used for Fire")
	assert_string_contains(_answer(), "no longer for Fire")


func test_move_here_takes_the_control_from_the_other_action() -> void:
	await _press_fire_for_the_brake()
	await _pad(&"ui_accept")
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:0")
	assert_does_not_have(_bindings(InputAdapter.FIRE), "pad:button:0")
	assert_false(ControlEdit.on_side(ControlProfile.from_input_map("live"), InputAdapter.FIRE, ControlsModel.PAD).is_empty())
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.BRAKE, 0))


func test_use_for_both_shares_it() -> void:
	await _press_fire_for_the_brake()
	await _pad(&"ui_down")
	assert_eq(_focused_text(), "Use for both")
	await _pad(&"ui_accept")
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:0")
	assert_has(_bindings(InputAdapter.FIRE), "pad:button:0")


func test_cancel_leaves_everything_as_it_was() -> void:
	var before: Array[PackedStringArray] = [_bindings(InputAdapter.BRAKE), _bindings(InputAdapter.FIRE)]
	await _press_fire_for_the_brake()
	await _pad(&"ui_up")
	assert_eq(_focused_text(), "Cancel")
	await _pad(&"ui_accept")
	assert_eq([_bindings(InputAdapter.BRAKE), _bindings(InputAdapter.FIRE)], before)
	assert_eq(ControlProfiles.active_name, ControlProfile.DEFAULT_NAME)
	assert_eq(screen.status(), "Nothing changed.")


# --- Clear and reset ---------------------------------------------------------------------------------------------


func test_delete_the_left_face_button_and_a_right_click_clear_a_control() -> void:
	await _open_controls(ControlsModel.KEYS)
	for action: StringName in [InputAdapter.FIRE, InputAdapter.BRAKE, InputAdapter.PAUSE]:
		var had: String = ControlEdit.on_side(ControlProfile.from_input_map("live"), action, ControlsModel.KEYS)[0]
		screen.cell(action, 0).grab_focus()
		match action:
			InputAdapter.FIRE:
				await _press_key(KEY_DELETE)
			InputAdapter.BRAKE:
				await _press_button(JOY_BUTTON_X)
			_:
				var click := InputEventMouseButton.new()
				click.button_index = MOUSE_BUTTON_RIGHT
				click.pressed = true
				screen.cell(action, 0).gui_input.emit(click)
		assert_does_not_have(_bindings(action), had, String(action))
		assert_string_contains(screen.status(), "no longer works for %s" % ControlHelp.title_of(action))


func test_the_controllers_last_control_of_an_action_stays() -> void:
	await _open_controls()
	screen.cell(InputAdapter.FIRE, 0).grab_focus()
	await _press_key(KEY_DELETE)
	assert_has(_bindings(InputAdapter.FIRE), "pad:button:0")
	assert_eq(screen.status(), "Fire must keep a control on the controller.")
	assert_eq(ControlProfiles.active_name, ControlProfile.DEFAULT_NAME, "nothing was applied or saved")


func test_reset_brings_an_actions_standard_controls_back() -> void:
	await _open_controls(ControlsModel.KEYS)
	var standard: PackedStringArray = _bindings(InputAdapter.BRAKE)
	assert_eq(screen.reset_button(InputAdapter.BRAKE).focus_mode, Control.FOCUS_NONE, "nothing to reset yet")
	screen.cell(InputAdapter.BRAKE, 0).grab_focus()
	await _press_key(KEY_DELETE)
	assert_ne(_bindings(InputAdapter.BRAKE), standard)
	await _pad(&"ui_right")
	await _pad(&"ui_right")
	assert_eq(screen.focused_option(), screen.reset_button(InputAdapter.BRAKE))
	await _pad(&"ui_accept")
	assert_eq(_bindings(InputAdapter.BRAKE), standard)
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.BRAKE, 0))


# --- Saved at once -----------------------------------------------------------------------------------------------


func test_a_change_is_saved_at_once_and_is_there_after_the_next_start() -> void:
	Settings.config_path = SETTINGS_PATH
	await _open_controls(ControlsModel.KEYS)
	screen.persist = true
	screen.cell(InputAdapter.FIRE, 0).grab_focus()
	await _press_key(KEY_DELETE)
	var changed: PackedStringArray = _bindings(InputAdapter.FIRE)
	assert_eq(ControlProfiles.active_name, "my_controls")
	assert_false(ControlProfiles.is_unsaved())
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(SETTINGS_PATH), OK, "the settings file was written")
	assert_eq(cfg.get_value("settings", "control_profile", ""), "my_controls", "and the next start uses it")
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	assert_ne(_bindings(InputAdapter.FIRE), changed)
	assert_true(ControlProfiles.use("my_controls")["ok"])
	assert_eq(_bindings(InputAdapter.FIRE), changed)


func test_a_second_change_goes_in_the_same_profile_and_a_built_in_one_never_changes() -> void:
	await _open_controls(ControlsModel.KEYS)
	for action: StringName in [InputAdapter.FIRE, InputAdapter.BRAKE]:
		screen.cell(action, 0).grab_focus()
		await _press_key(KEY_DELETE)
	assert_eq(ControlProfiles.store.user_names(), PackedStringArray(["my_controls"]))
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	screen.cell(InputAdapter.FIRE, 0).grab_focus()
	await _press_key(KEY_DELETE)
	assert_eq(ControlProfiles.active_name, "my_controls_2", "the first one keeps what was saved in it")


func test_ui_actions_survive_every_change_the_page_makes() -> void:
	var before: Dictionary = _ui_snapshot()
	assert_gt(before.size(), 4, "the menus have their actions")
	await _press_fire_for_the_brake()
	await _pad(&"ui_accept")
	assert_eq(_ui_snapshot(), before, "after A was moved to an action")
	await _pad(&"ui_right")
	await _pad(&"ui_right")
	await _pad(&"ui_accept")
	assert_eq(_ui_snapshot(), before, "after a reset")
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	assert_eq(_ui_snapshot(), before, "after going back to the standard profile")
