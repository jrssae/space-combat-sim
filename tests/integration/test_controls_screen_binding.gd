extends ControlsScreenCase
## The mapping pages' rebinding by a press (pad, d-pad, stick, key, mouse; cancel and give-up), unbinding, and the rules that
## refuse a change (the last pad binding, modifiers, shared bindings, the `ui_*` actions).

# --- Rebinding by a press ----------------------------------------------------------------------------------------


func test_a_pad_press_is_bound_and_does_not_navigate_or_act() -> void:
	await _open_controls()
	await _start_capture_on("Fire")
	assert_string_contains(screen.status(), "Press a button, stick, or trigger for Fire")
	var focus: String = _focused_text()
	await _press_button(JOY_BUTTON_X)
	assert_has(_bindings(InputAdapter.FIRE), "pad:button:2")
	assert_false(screen.is_capturing())
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION, "the press did not leave the view")
	assert_eq(frame.depth(), 2)
	assert_eq(_focused_text(), focus, "nor move the focus")
	assert_string_contains(screen.status(), "X bound to Fire")
	assert_string_contains(screen.status(), "Not saved yet")
	assert_true(ControlProfiles.is_unsaved())


func test_the_accept_button_pressed_to_bind_it_does_not_also_press_the_row() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	await _press_button(JOY_BUTTON_A)  # A is ui_accept: it would press Add a binding again
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:0")
	assert_false(screen.is_capturing(), "no second wait was started by the same press")
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION)


func test_the_dpad_pressed_to_bind_it_does_not_move_the_focus() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	var focus: String = _focused_text()
	await _press_button(JOY_BUTTON_DPAD_DOWN)
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:12")
	assert_eq(_focused_text(), focus, "ui_down did not walk the rows")
	assert_string_contains(screen.status(), "also bound to", "D-pad down already does something else")


func test_the_press_does_not_reach_the_page_below_either() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	await _press_button(JOY_BUTTON_B)  # a tap of B binds it; it is not ui_cancel
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:1")
	assert_eq(frame.depth(), 2, "B did not go back")
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION)


func test_holding_b_cancels_the_wait_and_changes_nothing() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	var before: PackedStringArray = _bindings(InputAdapter.BRAKE)
	await _dispatch(_button_event(JOY_BUTTON_B, true))
	assert_true(screen.is_capturing(), "B may still turn out to be a tap")
	screen.advance(BindingCapture.CANCEL_HOLD_S + 0.1)
	assert_false(screen.is_capturing())
	assert_string_contains(screen.status(), "Cancelled")
	await _dispatch(_button_event(JOY_BUTTON_B, false))
	assert_eq(_bindings(InputAdapter.BRAKE), before)
	assert_eq(frame.depth(), 2, "letting go of B is not a Back")
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION)


func test_a_wait_nobody_answers_gives_up() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	var before: PackedStringArray = _bindings(InputAdapter.BRAKE)
	screen.advance(BindingCapture.TIMEOUT_S + 0.1)
	assert_false(screen.is_capturing())
	assert_string_contains(screen.status(), "No press")
	assert_eq(_bindings(InputAdapter.BRAKE), before)


func test_a_key_is_bound_by_its_physical_key() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on("Brake")
	await _press_key(KEY_J)
	assert_has(_bindings(InputAdapter.BRAKE), "key:J")


func test_a_stick_pushed_is_bound_with_its_direction() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	await _dispatch(_axis_event(JOY_AXIS_LEFT_X, 0.0))
	await _dispatch(_axis_event(JOY_AXIS_LEFT_X, 1.0))
	await _dispatch(_axis_event(JOY_AXIS_LEFT_X, 0.0))
	assert_has(_bindings(InputAdapter.BRAKE), "pad:axis:0+")
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION, "the stick did not walk the menu")


func test_a_mouse_button_is_bound() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on("Brake")
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = MOUSE_BUTTON_MIDDLE
		event.pressed = pressed
		await _dispatch(event)
	assert_has(_bindings(InputAdapter.BRAKE), "mouse:3")


func test_each_page_takes_its_own_sides_press_and_says_so() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on("Brake")
	var before: PackedStringArray = _bindings(InputAdapter.BRAKE)
	await _press_button(JOY_BUTTON_X)
	assert_true(screen.is_capturing(), "a controller's button does not bind on the keyboard's page")
	assert_string_contains(screen.status(), "the controller has its own")
	await _press_button(JOY_BUTTON_B)
	assert_true(screen.is_capturing(), "nor does a tap of B")
	assert_eq(_bindings(InputAdapter.BRAKE), before)
	await _dispatch(_button_event(JOY_BUTTON_B, true))
	screen.advance(BindingCapture.CANCEL_HOLD_S + 0.1)
	await _dispatch(_button_event(JOY_BUTTON_B, false))
	assert_false(screen.is_capturing(), "but a held B still cancels, for a player with the pad in hand")
	screen.advance(ControlsScreen.GRACE_S + 0.1)
	await _pad(&"ui_accept")
	await _press_key(KEY_J)
	assert_has(_bindings(InputAdapter.BRAKE), "key:J")
	await _open_controls()
	await _start_capture_on("Brake")
	await _press_key(KEY_K)
	assert_true(screen.is_capturing(), "a key does not bind on the controller's page")
	assert_string_contains(screen.status(), "have their own")
	await _press_button(JOY_BUTTON_X)
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:2")


func test_replace_swaps_a_binding_for_the_pressed_one() -> void:
	await _open_controls()
	await _walk_to("Fire:")
	await _pad(&"ui_accept")
	await _walk_to("Replace A")
	await _pad(&"ui_accept")
	assert_true(screen.is_capturing())
	await _press_button(JOY_BUTTON_X)
	var bound: PackedStringArray = _bindings(InputAdapter.FIRE)
	assert_has(bound, "pad:button:2")
	assert_does_not_have(bound, "pad:button:0")
	assert_string_contains(screen.status(), "X replaces A on Fire")


func test_the_legend_follows_a_rebind_and_comes_back() -> void:
	await _open_controls()
	assert_eq(frame.pad_diagram().legend.label_for(&"x"), "Auto-track")
	await _start_capture_on("Fire")
	await _press_button(JOY_BUTTON_X)
	assert_string_contains(frame.pad_diagram().legend.label_for(&"x"), "Fire")
	assert_string_contains(frame.pad_diagram().legend.label_for(&"x"), "Auto-track")
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	assert_eq(frame.pad_diagram().legend.label_for(&"x"), "Auto-track", "and back")


func test_a_change_made_elsewhere_shows_in_the_list_at_once() -> void:
	await _open_controls()
	assert_true(ControlProfiles.bind(&"brake", "pad:button:2")["ok"])  # the console's bind
	var row: String = ""
	for child: Node in screen.get_children():
		if child is Button and (child as Button).text.begins_with("Brake:"):
			row = (child as Button).text
	assert_string_contains(row, "X")
	assert_string_contains(_focused_text(), "Profile: default (unsaved changes)".left(16), "the focus is kept")


# --- Unbinding ---------------------------------------------------------------------------------------------------


func test_unbind_removes_one_binding() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _walk_to("Fire:")
	await _pad(&"ui_accept")
	await _walk_to("Unbind Left mouse button")
	await _pad(&"ui_accept")
	var left: PackedStringArray = _bindings(InputAdapter.FIRE)
	assert_does_not_have(left, "mouse:1")
	assert_has(left, "pad:button:0")
	assert_string_contains(screen.status(), "Unbound Left mouse button from Fire")
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION)


# --- The rules ---------------------------------------------------------------------------------------------------


func test_the_last_pad_binding_cannot_be_unbound_and_the_reason_is_shown() -> void:
	await _open_controls()
	await _walk_to("Fire:")
	await _pad(&"ui_accept")
	await _walk_to("Unbind A")
	await _pad(&"ui_accept")
	assert_has(_bindings(InputAdapter.FIRE), "pad:button:0", "still bound")
	assert_string_contains(screen.status(), "Not changed")
	assert_string_contains(screen.status(), "needs a pad binding")
	assert_false(ControlProfiles.is_unsaved(), "nothing was applied")


func test_a_refused_bind_shows_its_reason() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on("Brake")
	var before: PackedStringArray = _bindings(InputAdapter.BRAKE)
	await _press_key(KEY_QUOTELEFT)  # the console key
	assert_string_contains(screen.status(), "console key")
	assert_string_contains(screen.status(), "Not changed")
	assert_eq(_bindings(InputAdapter.BRAKE), before)
	assert_false(DebugConsole.is_open(), "the capture took the key first")
	assert_false(screen.is_capturing())


func test_a_modifier_alone_is_refused_with_a_hint_and_the_wait_goes_on() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _start_capture_on("Brake")
	var shift := InputEventKey.new()
	shift.keycode = KEY_SHIFT
	shift.physical_keycode = KEY_SHIFT
	shift.shift_pressed = true
	shift.pressed = true
	await _dispatch(shift)
	assert_true(screen.is_capturing())
	assert_string_contains(screen.status().to_lower(), "modifier")
	shift.pressed = false
	await _dispatch(shift)


func test_a_binding_shared_with_another_action_is_allowed_and_named() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	await _press_button(JOY_BUTTON_Y)  # the camera button
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:3")
	assert_string_contains(screen.status(), "also bound to Camera")


func test_ui_actions_survive_every_change_the_page_makes() -> void:
	var before: Dictionary = _ui_snapshot()
	assert_gt(before.size(), 4, "the menus have their actions")
	await _open_controls()
	await _pad(&"ui_accept")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")  # m1_classic
	assert_eq(_ui_snapshot(), before, "after a profile was applied")
	await _start_capture_on("Brake")
	await _press_button(JOY_BUTTON_A)
	assert_eq(_ui_snapshot(), before, "after A was bound to an action")
	await _pad(&"ui_down")  # off Add a binding
	screen.advance(ControlsScreen.GRACE_S + 0.1)
	await _walk_to("Unbind A")
	await _pad(&"ui_accept")
	assert_eq(_ui_snapshot(), before, "after it was unbound")
	await _pad(&"ui_cancel")
	await _walk_to("Save as a new profile")
	await _pad(&"ui_accept")
	await _pad(&"ui_accept")
	assert_eq(_ui_snapshot(), before, "after a save")
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	assert_eq(_ui_snapshot(), before, "after going back to the default")
