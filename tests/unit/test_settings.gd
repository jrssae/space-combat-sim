extends GutTest
## Settings autoload behaviour on a scratch config file: session vs saved, round trips, rejection.

const SettingsScript := preload("res://src/autoload/settings.gd")
const CONFIG_PATH := "user://test_settings.cfg"

var settings: Node


func before_each() -> void:
	_delete_config()
	settings = SettingsScript.new()
	settings.config_path = CONFIG_PATH
	settings.joy_mappings_path = "user://test_no_such_gamecontrollerdb.txt"
	add_child_autofree(settings)


func after_all() -> void:
	_delete_config()


func test_defaults_without_a_file() -> void:
	for key: StringName in settings.keys():
		assert_eq(settings.get_value(key), settings.schema.get_default(key), String(key))
	assert_false(settings.has_unsaved())


func test_set_value_applies_but_never_writes() -> void:
	watch_signals(settings)
	assert_eq(settings.set_value(&"stick_deadzone", 0.2), OK)
	assert_almost_eq(float(settings.get_value(&"stick_deadzone")), 0.2, 1e-9)
	assert_true(settings.is_unsaved(&"stick_deadzone"))
	assert_signal_emitted_with_parameters(settings, "changed", [&"stick_deadzone", 0.2])
	assert_false(FileAccess.file_exists(CONFIG_PATH), "set_value alone must not write the config file")


func test_rejected_values_keep_old_value_and_explain() -> void:
	assert_eq(settings.set_value(&"stick_deadzone", 0.9), ERR_INVALID_PARAMETER)
	assert_string_contains(settings.get_last_error(), "stick_deadzone")
	assert_eq(settings.set_value(&"invert_y", "yes"), ERR_INVALID_PARAMETER)
	assert_string_contains(settings.get_last_error(), "bool")
	assert_eq(settings.set_value(&"nope", true), ERR_INVALID_PARAMETER)
	assert_almost_eq(float(settings.get_value(&"stick_deadzone")), 0.15, 1e-9)
	assert_false(settings.has_unsaved())


func test_every_key_round_trips_through_save_and_revert() -> void:
	var changed_values: Dictionary = {}
	for key: StringName in settings.keys():
		var value: Variant = _non_default_value(key)
		assert_eq(settings.set_value(key, value), OK, String(key))
		changed_values[key] = settings.get_value(key)
	assert_eq(settings.save(), OK)
	assert_false(settings.has_unsaved())
	# A fresh instance reading the same file sees every value.
	var fresh: Node = SettingsScript.new()
	fresh.config_path = CONFIG_PATH
	fresh.joy_mappings_path = "user://test_no_such_gamecontrollerdb.txt"
	add_child_autofree(fresh)
	for key: StringName in changed_values.keys():
		var kept: bool = settings.schema.is_saved(key)
		assert_eq(fresh.get_value(key), changed_values[key] if kept else settings.schema.get_default(key), String(key))


func test_revert_drops_unsaved_changes() -> void:
	settings.set_value(&"invert_y", true)
	settings.save()
	settings.set_value(&"invert_y", false)
	settings.set_value(&"camera_default", &"cockpit")
	assert_eq(settings.revert(), OK)
	assert_eq(settings.get_value(&"invert_y"), true)
	assert_eq(settings.get_value(&"camera_default"), &"chase")
	assert_false(settings.has_unsaved())


func test_a_menu_change_is_written_alone() -> void:
	settings.set_value(&"invert_y", true)  # the console's, for this run
	assert_eq(settings.change(&"target_hold_s", 0.5), OK)
	assert_eq(settings.flush(), OK)
	assert_false(settings.is_unsaved(&"target_hold_s"))
	assert_true(settings.is_unsaved(&"invert_y"), "not written along")
	assert_eq(settings.revert(), OK)
	assert_almost_eq(float(settings.get_value(&"target_hold_s")), 0.5, 1e-9)
	assert_eq(settings.get_value(&"invert_y"), false)
	settings.change_to_default(&"target_hold_s")
	settings.flush()
	settings.revert()
	assert_almost_eq(float(settings.get_value(&"target_hold_s")), 0.35, 1e-9)
	assert_eq(settings.change(&"target_hold_s", 99.0), ERR_INVALID_PARAMETER)


func test_a_setting_can_be_written_at_once_and_alone() -> void:
	settings.set_value(&"invert_y", true)
	settings.set_value(&"target_hold_s", 0.5)
	assert_eq(settings.keep_now(&"target_hold_s"), OK)
	assert_true(settings.is_unsaved(&"invert_y"), "not written along")
	assert_eq(settings.revert(), OK)
	assert_almost_eq(float(settings.get_value(&"target_hold_s")), 0.5, 1e-9)


func test_reset_restores_default_for_session() -> void:
	settings.set_value(&"target_hold_s", 0.5)
	settings.save()
	assert_eq(settings.reset(&"target_hold_s"), OK)
	assert_almost_eq(float(settings.get_value(&"target_hold_s")), 0.35, 1e-9)
	assert_true(settings.is_unsaved(&"target_hold_s"))


func test_set_from_text() -> void:
	assert_eq(settings.set_from_text(&"show_fps", "on"), OK)
	assert_eq(settings.get_value(&"show_fps"), true)
	assert_eq(settings.set_from_text(&"stick_deadzone", "0.9"), ERR_INVALID_PARAMETER)


func test_a_command_line_option_sets_its_setting_for_the_run() -> void:
	settings.apply_args(PackedStringArray(["--menu", "--menu-text-size=28", "--other=3"]))
	assert_eq(settings.get_value(&"menu_text_size"), 28)
	assert_true(settings.is_unsaved(&"menu_text_size"), "for this run: nothing is written")
	assert_false(FileAccess.file_exists(CONFIG_PATH))


func test_a_command_line_option_out_of_range_is_refused() -> void:
	settings.apply_args(PackedStringArray(["--menu-text-size=37"]))
	assert_push_error("--menu-text-size=37")
	assert_eq(settings.get_value(&"menu_text_size"), 24)


func test_the_debug_overlay_starts_off_even_where_an_old_file_says_on() -> void:
	assert_false(bool(settings.get_value(&"show_overlay")), "off by default")
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "show_overlay", true)
	cfg.save(CONFIG_PATH)
	assert_eq(settings.revert(), OK)
	assert_false(bool(settings.get_value(&"show_overlay")), "the file's value is ignored")


func test_showing_the_debug_overlay_is_for_the_run_and_never_written() -> void:
	assert_eq(settings.set_value(&"show_overlay", true), OK)
	assert_eq(settings.save(), OK)
	var saved := ConfigFile.new()
	assert_eq(saved.load(CONFIG_PATH), OK)
	assert_false(saved.has_section_key("settings", "show_overlay"), "not saved")
	assert_eq(settings.change(&"show_overlay", true), OK)
	assert_eq(settings.flush(), OK)
	assert_eq(saved.load(CONFIG_PATH), OK)
	assert_false(saved.has_section_key("settings", "show_overlay"), "nor by a kept change")


func test_the_show_overlay_switch_shows_it_for_the_run() -> void:
	settings.apply_args(PackedStringArray(["--menu", "--show-overlay"]))
	assert_true(bool(settings.get_value(&"show_overlay")))
	assert_false(FileAccess.file_exists(CONFIG_PATH), "nothing is written")
	settings.apply_args(PackedStringArray(["--show-overlay=off"]))
	assert_false(bool(settings.get_value(&"show_overlay")), "it takes a value too")


func test_a_removed_key_in_an_old_file_is_ignored_and_dropped_on_save() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "yaw_ramp_s", 0.5)  # the D-pad ramp, gone with M3-T15
	cfg.set_value("settings", "invert_y", true)
	cfg.save(CONFIG_PATH)
	assert_eq(settings.revert(), OK)
	assert_eq(settings.get_value(&"invert_y"), true, "the rest of the file still loads")
	assert_false(settings.has_unsaved())
	assert_eq(settings.save(), OK)
	var saved := ConfigFile.new()
	assert_eq(saved.load(CONFIG_PATH), OK)
	assert_false(saved.has_section_key("settings", "yaw_ramp_s"), "save writes only schema keys")


func test_an_old_encounters_value_loads_into_all_three_switches() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "encounters", false)
	cfg.save(CONFIG_PATH)
	assert_eq(settings.revert(), OK)
	for key: StringName in [&"encounters_civilian", &"encounters_allied", &"encounters_enemy"]:
		assert_false(bool(settings.get_value(key)), "%s takes the old value" % key)
	assert_eq(settings.save(), OK)
	var saved := ConfigFile.new()
	assert_eq(saved.load(CONFIG_PATH), OK)
	assert_false(saved.has_section_key("settings", "encounters"), "the old key is dropped on save")
	assert_true(saved.has_section_key("settings", "encounters_enemy"))


func test_a_file_from_before_m4_t37_loads_its_removed_switches_and_the_inline_step_without_error() -> void:
	# M4-T37 removed the old paths' switches and the single-thread step: a saved file that still names them loads, the keys
	# ignored and `sim_step inline` read as the default, with no warning, and the next save drops them.
	assert_true(SettingsSchema.RETIRED_VALUES.has(&"sim_step"), "the inline step is listed as removed")
	var cfg := ConfigFile.new()
	for key: StringName in SettingsSchema.RETIRED:
		cfg.set_value("settings", String(key), false)
	cfg.set_value("settings", "sim_step", "inline")
	cfg.set_value("settings", "invert_y", true)
	cfg.save(CONFIG_PATH)
	assert_eq(settings.revert(), OK, "the file loads")
	assert_eq(settings.get_value(&"sim_step"), &"threaded", "the inline step, gone, loads as the default")
	assert_false(settings.is_unsaved(&"sim_step"), "as loaded, not as a change")
	assert_eq(settings.get_value(&"invert_y"), true, "the rest of the file still loads")
	for key: StringName in SettingsSchema.RETIRED:
		assert_false(settings.schema.has_key(key), "%s is no longer a setting" % key)
		assert_null(settings.get_value(key), "%s reads nothing" % key)
	assert_false((settings.schema.get_entry(&"sim_step")["choices"] as Array).has(&"inline"), "inline is no longer a choice")
	assert_eq(settings.save(), OK)
	var saved := ConfigFile.new()
	assert_eq(saved.load(CONFIG_PATH), OK)
	for key: StringName in SettingsSchema.RETIRED:
		assert_false(saved.has_section_key("settings", String(key)), "save drops %s" % key)
	assert_eq(saved.get_value("settings", "sim_step"), "threaded", "and writes the step as it is now")


func test_an_old_default_in_a_file_from_before_becomes_the_new_one_and_a_choice_stays() -> void:
	var key: StringName = &"encounter_max_ships"
	var new_default: int = settings.schema.get_default(key)
	for row: Array in [[24, new_default], [48, 48], [12, 12]]:
		var cfg := ConfigFile.new()
		cfg.set_value("settings", String(key), row[0])
		cfg.save(CONFIG_PATH)
		assert_eq(settings.revert(), OK)
		assert_eq(settings.get_value(key), row[1], "%d in a file from before" % row[0])
		assert_false(settings.is_unsaved(key), "as loaded, not as a change")
	settings.set_value(key, 24)
	assert_eq(settings.save(), OK)
	assert_eq(settings.revert(), OK)
	assert_eq(settings.get_value(key), 24, "chosen since, it stays")


func test_invalid_file_values_fall_back_to_defaults() -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("settings", "stick_deadzone", 5.0)
	cfg.set_value("settings", "invert_y", true)
	cfg.save(CONFIG_PATH)
	settings.revert()
	assert_almost_eq(float(settings.get_value(&"stick_deadzone")), 0.15, 1e-9)
	assert_eq(settings.get_value(&"invert_y"), true)


func test_pad_calibration_is_data_and_persists() -> void:
	assert_eq(settings.get_trigger_rest("abc", 0.0), 0.0)
	settings.set_trigger_rest("abc", -1.0)
	settings.save()
	var fresh: Node = SettingsScript.new()
	fresh.config_path = CONFIG_PATH
	fresh.joy_mappings_path = "user://test_no_such_gamecontrollerdb.txt"
	add_child_autofree(fresh)
	assert_eq(fresh.get_trigger_rest("abc", 0.0), -1.0)
	assert_false(fresh.schema.has_key(&"abc"))


func _non_default_value(key: StringName) -> Variant:
	var schema: SettingsSchema = settings.schema
	var entry: Dictionary = schema.get_entry(key)
	match schema.get_type(key):
		TYPE_BOOL:
			return not bool(entry["default"])
		TYPE_FLOAT:
			return (float(entry["min"]) + float(entry["max"])) * 0.5 + 0.01
		SettingsSchema.TYPE_ENUM:
			for choice: StringName in entry["choices"]:
				if choice != entry["default"]:
					return choice
	return entry["default"]


func _delete_config() -> void:
	if FileAccess.file_exists(CONFIG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CONFIG_PATH))


func test_a_validator_can_refuse_a_write_and_explain() -> void:
	var seen: Array = []
	settings.validators[&"control_profile"] = func(value: Variant) -> String:
		seen.append(value)
		return "" if value == "mine" else "no control profile '%s'" % value
	assert_eq(settings.set_value(&"control_profile", "ghost"), ERR_INVALID_PARAMETER)
	assert_eq(settings.get_last_error(), "no control profile 'ghost'")
	assert_eq(settings.get_value(&"control_profile"), "default", "unchanged")
	assert_false(settings.is_unsaved(&"control_profile"))
	assert_eq(settings.set_value(&"control_profile", "mine"), OK)
	assert_eq(settings.get_value(&"control_profile"), "mine")
	assert_eq(settings.get_last_error(), "")
	assert_eq(seen, ["ghost", "mine"])
	assert_eq(settings.set_value(&"control_profile", "Bad Name"), ERR_INVALID_PARAMETER, "the schema is checked first")
	assert_eq(seen.size(), 2, "so the validator never sees a value the schema refused")


func test_validators_do_not_block_reset_or_loading_a_stale_value() -> void:
	settings.set_value(&"control_profile", "gone")
	assert_eq(settings.save(), OK)
	settings.validators[&"control_profile"] = func(_value: Variant) -> String: return "never"
	assert_eq(settings.revert(), OK)
	assert_eq(settings.get_value(&"control_profile"), "gone", "a stale saved name still loads (start-up falls back)")
	assert_eq(settings.reset(&"control_profile"), OK)
	assert_eq(settings.get_value(&"control_profile"), "default")
	assert_eq(settings.set_value(&"invert_y", true), OK, "other keys are not affected")


func test_the_profile_name_is_saved_as_text_and_comes_back() -> void:
	settings.set_value(&"control_profile", "mine")
	assert_eq(settings.save(), OK)
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(CONFIG_PATH), OK)
	assert_eq(cfg.get_value("settings", "control_profile"), "mine")
	settings.set_value(&"control_profile", "other")
	settings.revert()
	assert_eq(settings.get_value(&"control_profile"), "mine")
