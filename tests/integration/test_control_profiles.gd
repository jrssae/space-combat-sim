extends ControlProfilesCase
## Wiring, switching and refusals of the ControlProfiles node (architecture §15.12, AC13): switching profiles changes
## what GodotInputSource reads, with no phantom edges; invalid profiles are refused and change nothing; `default` cannot be
## overwritten. The real autoload is only checked for its wiring.

# --- Wiring ---------------------------------------------------------------------------------------------------


func test_commands_and_provider_are_registered() -> void:
	for command: StringName in [&"controls", &"bind", &"unbind"]:
		assert_true(registry.has_command(command), String(command))
	assert_true(registry.has_provider(&"controls"))
	assert_eq(registry.read("controls.profile")["value"], "default")
	assert_eq(registry.read("controls.profiles")["value"], ["default", "m1_classic"])
	assert_eq(registry.read("controls.unsaved")["value"], false)


func test_the_real_autoload_is_wired_into_the_real_console() -> void:
	assert_true(DebugConsole.registry.has_command(&"controls"))
	assert_true(DebugConsole.registry.has_command(&"bind"))
	assert_true(DebugConsole.registry.has_command(&"unbind"))
	assert_true(DebugConsole.registry.has_provider(&"controls"))
	assert_true(Settings.validators.has(&"control_profile"), "set settings.control_profile is checked")
	assert_true(ControlProfiles.store.has_default())


func test_removing_the_node_removes_its_console_entries_and_validator() -> void:
	_free_node()
	assert_false(registry.has_command(&"controls"))
	assert_false(registry.has_provider(&"controls"))
	assert_false(settings.validators.has(&"control_profile"))
	node = _make_node()  # for after_each


func test_list_marks_the_profile_in_use() -> void:
	var text: String = _run("controls list").text()
	assert_string_contains(text, "control profiles (* = in use):")
	assert_string_contains(text, "* default")
	assert_string_contains(text, "  m1_classic  built-in  Original M1 layout")
	assert_eq(_run("controls").text(), text, "list is the default")
	_run("controls save mine")
	text = _run("controls list").text()
	assert_string_contains(text, "  default")
	assert_string_contains(text, "* mine")
	assert_string_contains(text, "user")


# --- Switching (AC13) -----------------------------------------------------------------------------------------


func test_use_changes_what_godot_input_source_reads() -> void:
	_axis(JOY_AXIS_RIGHT_X, 1.0)
	_button(JOY_BUTTON_DPAD_RIGHT, true)
	var v: Vector2 = source.get_vector(&"yaw_left", &"yaw_right", &"pitch_down", &"pitch_up", 0.15)
	assert_almost_eq(v.x, 1.0, 1e-5, "default: the stick X is yaw")
	assert_false(source.is_pressed(&"roll_right"), "default: the D-pad Right is free")

	var result: ConsoleResult = _run("controls use m1_classic")
	assert_true(result.ok, result.text())
	assert_eq(registry.read("controls.profile")["value"], "m1_classic")
	assert_true(source.is_pressed(&"yaw_right"), "m1_classic: the stick X is yaw too")
	assert_true(source.is_pressed(&"roll_right"), "m1_classic: the D-pad Right is roll")

	_button(JOY_BUTTON_DPAD_RIGHT, false)
	assert_false(source.is_pressed(&"roll_right"))
	assert_true(source.is_pressed(&"yaw_right"), "the stick is still held")

	_axis(JOY_AXIS_RIGHT_X, 0.1)
	assert_false(source.is_pressed(&"yaw_right"), "inside the yaw deadzone the profile brought (0.15)")
	assert_almost_eq(InputMap.action_get_deadzone(&"yaw_right"), 0.15, 1e-6)
	assert_almost_eq(InputMap.action_get_deadzone(&"roll_right"), 0.5, 1e-6)

	assert_true(_run("controls use default").ok)
	_button(JOY_BUTTON_DPAD_RIGHT, true)
	assert_false(source.is_pressed(&"roll_right"), "back to the default: the D-pad does not roll")


func test_use_produces_no_phantom_edges() -> void:
	var without_resync := InputAdapter.new()
	_button(JOY_BUTTON_DPAD_UP, true)  # held across the switch
	assert_true(adapter.sample(source, DT).flight.toggle_assist, "D-pad Up is flight assist: its own edge")
	assert_true(without_resync.sample(source, DT).flight.toggle_assist)
	assert_false(adapter.sample(source, DT).flight.toggle_assist, "once")

	resyncs = 0
	var result: ConsoleResult = _run("bind toggle_camera pad:button:11")
	assert_true(result.ok, result.text())
	assert_eq(resyncs, 1, "the input adapter was told")
	assert_true(source.is_pressed(&"toggle_camera"), "D-pad Up now means camera as well")
	var after: PilotCommand = adapter.sample(source, DT)
	assert_false(after.ui.toggle_camera, "no phantom camera toggle from a button that was already down")
	assert_false(after.flight.toggle_assist)
	assert_true(without_resync.sample(source, DT).ui.toggle_camera, "(without the resync the edge would have fired)")

	_button(JOY_BUTTON_DPAD_UP, false)
	adapter.sample(source, DT)
	_button(JOY_BUTTON_DPAD_UP, true)
	assert_true(adapter.sample(source, DT).ui.toggle_camera, "a real press still toggles")


func test_a_tap_or_hold_in_progress_is_dropped_by_a_switch() -> void:
	_button(JOY_BUTTON_B, true)  # pad B: target_cycle under the default
	assert_false(adapter.sample(source, DT).combat.target_nearest)
	assert_true(_run("controls use m1_classic").ok)
	_button(JOY_BUTTON_B, false)
	assert_false(adapter.sample(source, DT).combat.target_nearest, "the press began under the old profile")


func test_applied_signal() -> void:
	watch_signals(node)
	assert_true(_run("controls use m1_classic").ok)
	assert_signal_emitted_with_parameters(node, "applied", ["m1_classic"])
	assert_true(_run("bind fire key:K").ok)
	assert_signal_emit_count(node, "applied", 2)


func test_use_is_case_insensitive_and_needs_a_name() -> void:
	assert_true(_run("controls use M1_Classic").ok)
	assert_eq(node.active_name, "m1_classic")
	var missing: ConsoleResult = _run("controls use")
	assert_false(missing.ok)
	assert_string_contains(missing.error, "needs a profile name")
	var extra: ConsoleResult = _run("controls list now")
	assert_false(extra.ok)
	assert_string_contains(extra.error, "takes no argument")
	var typo: ConsoleResult = _run("controls usee m1_classic")
	assert_false(typo.ok)
	assert_string_contains(typo.error, "did you mean use?")


func test_use_hints_that_save_keeps_the_choice() -> void:
	var text: String = _run("controls use m1_classic").text()
	assert_string_contains(text, "control profile: m1_classic")
	assert_string_contains(text, "type save to start with it next time")
	assert_true(settings.is_unsaved(&"control_profile"))
	assert_false(FileAccess.file_exists(CONFIG_PATH), "never written by use")


# --- Refusals (AC13) ------------------------------------------------------------------------------------------


func test_an_unknown_profile_is_refused_with_the_names_that_exist() -> void:
	var before: String = _snapshot()
	var result: ConsoleResult = _run("controls use m1_clasic")
	assert_false(result.ok)
	assert_string_contains(result.error, "no control profile 'm1_clasic' (did you mean m1_classic?)")
	assert_string_contains(result.error, "available: default, m1_classic")
	assert_eq(_snapshot(), before)
	assert_eq(node.active_name, "default")
	assert_eq(settings.get_value(&"control_profile"), "default")
	assert_false(_run("controls use ../evil").ok)
	assert_eq(_snapshot(), before)


func test_an_invalid_profile_file_is_refused_and_the_map_is_unchanged() -> void:
	var broken: ControlProfile = default_profile.duplicate_profile()
	broken.bindings.erase(&"pause")
	broken.bindings[&"fire"] = ["pad:button:0", "pad:button:15"]
	broken.bindings[&"brake"] = ["pad:button:2", "key:QuoteLeft"]
	_write_user_profile("broken", broken)
	var before: String = _snapshot()
	var result: ConsoleResult = _run("controls use broken")
	assert_false(result.ok)
	assert_string_contains(result.error, "controls use broken: 3 problems, nothing changed")
	var details: String = "\n".join(result.lines)
	assert_string_contains(details, "bindings.pause: missing")
	assert_string_contains(details, "bindings.fire[1]: pad button 15 is outside the standard layout (0-14)")
	assert_string_contains(details, "bindings.brake[1]: key:QuoteLeft is the console key")
	assert_eq(_snapshot(), before, "InputMap unchanged")
	assert_eq(node.active_name, "default")
	assert_eq(settings.get_value(&"control_profile"), "default")
	assert_eq(resyncs, 0, "nothing applied, nobody told")
	assert_string_contains(_run("controls list").text(), "INVALID")


func test_a_profile_saved_before_new_actions_existed_is_used_with_a_notice() -> void:
	var old: ControlProfile = default_profile.duplicate_profile()
	for action: StringName in [InputAdapter.WING_ATTACK, InputAdapter.WING_FORM, InputAdapter.WING_ENGAGE,
			InputAdapter.WING_COVER]:
		old.bindings.erase(action)
		old.deadzones.erase(action)
	_write_user_profile("old", old)
	var result: ConsoleResult = _run("controls use old")
	assert_true(result.ok, result.error)
	assert_string_contains(result.text(),
			"control profile 'old' was saved before wing_attack, wing_form, wing_engage, wing_cover existed")
	assert_eq(node.active_name, "old")
	assert_false(node.is_unsaved(), "the filled bindings are the profile's until it is saved")
	assert_eq(ControlProfile.from_input_map().descriptors_for(InputAdapter.WING_FORM), PackedStringArray(["key:2"]))


func test_set_setting_to_an_unknown_profile_is_refused() -> void:
	var before: String = _snapshot()
	var refused: String = _setting_write("ghost")
	assert_string_contains(refused, "no control profile 'ghost'")
	assert_eq(settings.get_value(&"control_profile"), "default")
	assert_eq(_snapshot(), before)
	var result: ConsoleResult = _run("set settings.control_profile Bad_Name")
	assert_false(result.ok)
	assert_string_contains(result.error, "control_profile must match")


func test_default_cannot_be_overwritten() -> void:
	_run("bind fire key:K")
	for line: String in ["controls save default", "controls save m1_classic", "controls save"]:
		var result: ConsoleResult = _run(line)
		assert_false(result.ok, line)
		assert_string_contains(result.error, "built-in profile and read-only", line)
	assert_eq(_stored_user_profiles(), PackedStringArray(), "nothing was written")
	assert_true(_run("controls use m1_classic").ok)
	var again: ConsoleResult = _run("controls save")
	assert_false(again.ok, "also while a built-in is in use")
	assert_string_contains(again.error, "give a name")
	assert_eq(ControlProfiles.store.load_profile("m1_classic")["path"], "res://data/controls/m1_classic.cfg")


func test_only_changes_to_a_profile_of_the_players_can_be_saved_and_a_removed_one_gives_way_to_the_standard() -> void:
	_run("bind fire key:K")
	assert_false(node.can_save_active(), "a built-in one is never written")
	assert_true(node.save_as("mine").is_empty())
	assert_false(node.can_save_active(), "nothing changed since")
	_run("bind fire key:J")
	assert_true(node.can_save_active())
	assert_ne(node.remove("m1_classic"), "")
	assert_eq(node.active_name, "mine")
	assert_eq(node.remove("mine"), "")
	assert_eq(node.active_name, ControlProfile.DEFAULT_NAME)
	assert_false(node.is_unsaved())
	assert_eq(_stored_user_profiles(), PackedStringArray())


func test_save_rejects_bad_names_and_lower_cases_the_rest() -> void:
	_run("bind fire key:K")
	for line: String in ["controls save ../evil", "controls save a-b", "controls save has.dot"]:
		var result: ConsoleResult = _run(line)
		assert_false(result.ok, line)
		assert_string_contains(result.error, "is not a profile name", line)
	assert_eq(_stored_user_profiles(), PackedStringArray(), "nothing was written")
	assert_true(_run("controls save MixedCase").ok)
	assert_eq(_stored_user_profiles(), PackedStringArray(["mixedcase"]))


func test_bind_and_unbind_errors_leave_the_map_alone() -> void:
	var before: String = _snapshot()
	var cases: Dictionary = {
		"bind fier key:K": "unknown action 'fier' (did you mean fire?)",
		"bind fire key:NoSuchKey": "unknown key name",
		"bind fire key:QuoteLeft": "console key",
		"bind fire key:Section": "console key",  # the same key on an ISO board (M7-T39)
		"bind fire pad:button:15": "outside the standard layout",
		"bind fire pad:axis:5-": "trigger",
		"bind fire joystick:1": "unknown binding",
		"unbind fire key:K": "fire has no key:K binding (it has: pad:button:0 mouse:1)",
		"unbind fire pad:button:0": "needs a pad binding",
		"unbind pitch_up pad:axis:3+": "needs a pad binding",
	}
	for line: String in cases.keys():
		var result: ConsoleResult = _run(line)
		assert_false(result.ok, line)
		assert_string_contains(result.error + "\n".join(result.lines), cases[line], line)
		assert_eq(_snapshot(), before, line)
	assert_eq(resyncs, 0)
	assert_false(node.is_unsaved())
