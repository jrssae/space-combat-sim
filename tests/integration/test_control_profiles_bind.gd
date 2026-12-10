extends ControlProfilesCase
## Binding and unbinding on the profile in use (session-only until `controls save`), the setting that selects a profile, and
## start-up and restarts: a saved selection is applied before the first frame, a missing or invalid one falls back.

# --- bind / unbind (AC13) -------------------------------------------------------------------------------------


func test_bind_is_session_only_until_controls_save() -> void:
	var result: ConsoleResult = _run("bind fire key:k")
	assert_true(result.ok, result.text())
	assert_string_contains(result.text(), "fire: pad:button:0 mouse:1 key:K (deadzone 0.50)")
	assert_false(result.text().contains("is also bound"), "K is free in the default: no note")
	assert_string_contains(result.text(), "session only")
	assert_true(registry.read("controls.unsaved")["value"])
	_key(KEY_K, true)
	assert_true(source.is_pressed(&"fire"), "the new binding is live")
	_key(KEY_K, false)
	assert_eq(settings.get_value(&"control_profile"), "default", "no selection changed")
	assert_eq(_stored_user_profiles(), PackedStringArray(), "no profile file exists")

	var discarded: ConsoleResult = _run("controls use default")
	assert_string_contains(discarded.text(), "discarded unsaved bind/unbind changes")
	assert_eq(_descriptors(&"fire"), PackedStringArray(["pad:button:0", "mouse:1"]))
	assert_false(registry.read("controls.unsaved")["value"])

	_run("bind fire key:K")
	var saved: ConsoleResult = _run("controls save mine")
	assert_true(saved.ok, saved.text())
	assert_string_contains(saved.text(), "saved user://test_control_profiles/mine.cfg")
	assert_true(FileAccess.file_exists(USER_DIR.path_join("mine.cfg")))
	assert_eq(registry.read("controls.profile")["value"], "mine")
	assert_false(registry.read("controls.unsaved")["value"])
	assert_eq(settings.get_value(&"control_profile"), "mine", "selected")
	assert_true(settings.is_unsaved(&"control_profile"), "but only `save` makes the selection stick")
	assert_false(FileAccess.file_exists(CONFIG_PATH))

	assert_true(_run("controls use default").ok)
	assert_false(_descriptors(&"fire").has("key:K"))
	assert_true(_run("controls use mine").ok)
	assert_true(_descriptors(&"fire").has("key:K"), "the saved bind is back")


func test_controls_save_with_no_name_updates_the_active_user_profile() -> void:
	_run("bind fire key:K")
	assert_true(_run("controls save mine").ok)
	_run("bind weapon_next key:Y")
	assert_true(registry.read("controls.unsaved")["value"])
	var result: ConsoleResult = _run("controls save")
	assert_true(result.ok, result.text())
	assert_string_contains(result.text(), "saved user://test_control_profiles/mine.cfg")
	assert_false(registry.read("controls.unsaved")["value"])
	var loaded: Dictionary = node.store.load_profile("mine")
	assert_true(loaded["ok"], str(loaded["errors"]))
	assert_true((loaded["profile"] as ControlProfile).descriptors_for(&"weapon_next").has("key:Y"))


func test_unbind_then_bind_moves_a_pad_button() -> void:
	assert_true(_run("bind fire pad:button:7").ok)
	var refused: ConsoleResult = _run("unbind fire pad:button:99")
	assert_false(refused.ok)
	assert_true(_run("unbind fire pad:button:0").ok)
	_button(JOY_BUTTON_A, true)
	assert_false(source.is_pressed(&"fire"), "A no longer fires")
	_button(JOY_BUTTON_LEFT_STICK, true)
	assert_true(source.is_pressed(&"fire"), "L3 does")
	assert_true(source.is_pressed(&"camera_look"), "(and still holds the free look)")


func test_binding_a_key_another_action_uses_says_so() -> void:
	var result: ConsoleResult = _run("bind fire key:t")
	assert_true(result.ok, result.text())
	assert_string_contains(result.text(), "note: key:T is also bound to target_next")
	assert_true(_run("controls use default").ok, "discard the session bind")


func test_binding_something_twice_says_so() -> void:
	var result: ConsoleResult = _run("bind fire MOUSE:1")
	assert_true(result.ok)
	assert_string_contains(result.text(), "mouse:1 was already bound to fire")
	assert_eq(resyncs, 0, "nothing changed")
	assert_false(node.is_unsaved())


func test_a_bind_undone_is_not_unsaved() -> void:
	_run("bind fire key:K")
	assert_true(node.is_unsaved())
	_run("unbind fire key:K")
	assert_false(node.is_unsaved(), "back to what the profile holds")


func test_show() -> void:
	assert_eq(_run("controls show fire").text(), "fire: pad:button:0 mouse:1 (deadzone 0.50)")
	var all: ConsoleResult = _run("controls show")
	assert_eq(all.lines.size(), InputAdapter.ACTIONS.size() + 1)
	assert_eq(all.lines[0], "control profile: default")
	var typo: ConsoleResult = _run("controls show fier")
	assert_false(typo.ok)
	assert_string_contains(typo.error, "unknown action 'fier' (did you mean fire?)")
	_run("bind fire key:K")
	assert_string_contains(_run("controls show").lines[0], "(unsaved changes)")


func test_delete() -> void:
	_run("controls save mine")
	assert_string_contains(_run("controls delete mine").error, "the active profile")
	assert_true(_run("controls use default").ok)
	assert_true(_run("controls delete mine").ok)
	assert_false(FileAccess.file_exists(USER_DIR.path_join("mine.cfg")))
	assert_string_contains(_run("controls delete default").error, "built-in")
	assert_string_contains(_run("controls delete mien").error, "no user profile 'mien'")
	assert_false(_run("controls delete").ok)


# --- The setting ----------------------------------------------------------------------------------------------


func test_setting_the_setting_applies_the_profile() -> void:
	var result: ConsoleResult = _run("set settings.control_profile m1_classic")
	assert_true(result.ok, result.text())
	assert_eq(node.active_name, "m1_classic")
	assert_eq(_descriptors(&"roll_left"), PackedStringArray(["pad:button:13", "key:CapsLock"]))
	assert_eq(resyncs, 1)
	assert_true(_run("default settings.control_profile").ok)
	assert_eq(node.active_name, "default")
	assert_eq(_descriptors(&"roll_left"), PackedStringArray(), "the default rolls on Q/E and Z/C (M10-T104)")
	settings.set_value(&"control_profile", "m1_classic")
	settings.revert()  # nothing was saved: back to the default selection
	assert_eq(node.active_name, "default", "revert re-applies the saved selection")


# --- Start-up and restarts (AC13, AC20) -----------------------------------------------------------------------


func test_the_saved_selection_is_applied_when_the_node_enters_the_tree() -> void:
	var mine: ControlProfile = default_profile.duplicate_profile()
	mine.bindings[&"fire"] = ["pad:button:0", "key:Space", "mouse:1", "key:K"]
	_write_user_profile("mine", mine)
	_free_node()
	settings.set_value(&"control_profile", "mine")
	resyncs = 0
	node = _make_node()  # _ready is "before the first frame"
	assert_eq(node.active_name, "mine")
	assert_eq(_descriptors(&"fire"), PackedStringArray(["pad:button:0", "key:Space", "mouse:1", "key:K"]))
	assert_eq(resyncs, 1)
	assert_false(node.is_unsaved())
	assert_eq(registry.read("controls.profile")["value"], "mine")


func test_the_built_in_default_snapshot_is_taken_before_the_selection_applies() -> void:
	_free_node()
	settings.set_value(&"control_profile", "m1_classic")
	node = _make_node()
	assert_eq(node.active_name, "m1_classic")
	assert_true(node.store.default_profile().same_bindings(default_profile), "default is still the project map")
	assert_true(_run("controls use default").ok)
	assert_eq(_descriptors(&"roll_left"), PackedStringArray(), "the default rolls on Q/E and Z/C (M10-T104)")


func test_a_missing_profile_falls_back_to_the_default_controls() -> void:
	var before: String = _snapshot()
	_free_node()
	settings.set_value(&"control_profile", "ghost")
	node = _make_node()
	assert_eq(node.active_name, "default")
	assert_eq(_snapshot(), before)
	assert_eq(settings.get_value(&"control_profile"), "ghost", "the choice is kept, not overwritten, until you change it")
	assert_true(_run("controls use default").ok)
	assert_eq(settings.get_value(&"control_profile"), "default")


func test_an_invalid_profile_falls_back_to_the_default_controls() -> void:
	var broken: ControlProfile = default_profile.duplicate_profile()
	broken.bindings[&"fire"] = ["pad:button:15"]
	_write_user_profile("broken", broken)
	var before: String = _snapshot()
	_free_node()
	settings.set_value(&"control_profile", "broken")
	node = _make_node()
	assert_eq(node.active_name, "default")
	assert_eq(_snapshot(), before, "nothing half-applied")


func test_a_saved_profile_and_selection_survive_a_restart() -> void:
	_run("bind fire key:K")
	_run("bind yaw_left pad:axis:2-")
	_run("unbind yaw_left pad:button:13")
	assert_true(_run("controls save mine").ok)
	assert_eq(settings.save(), OK, "what the console's `save` does")
	var expected: String = _snapshot()

	# "Restart": the process starts over with the project.godot map, new Settings reading the file, new node.
	_shutdown()
	default_profile.apply_to_input_map()
	assert_ne(_snapshot(), expected, "the fresh process starts from the project map")
	_boot()
	assert_eq(settings.get_value(&"control_profile"), "mine", "the selection was saved")
	assert_eq(node.active_name, "mine")
	assert_eq(_snapshot(), expected, "the map is exactly what was saved, applied before anything else ran")
	assert_eq(_descriptors(&"yaw_left"), PackedStringArray(["pad:axis:2-"]))
	assert_true(_descriptors(&"fire").has("key:K"))
	assert_eq(registry.read("controls.profile")["value"], "mine")
	assert_false(registry.read("controls.unsaved")["value"])


func test_without_save_the_selection_does_not_survive() -> void:
	assert_true(_run("controls use m1_classic").ok)
	_shutdown()
	default_profile.apply_to_input_map()
	_boot()
	assert_eq(node.active_name, "default")
