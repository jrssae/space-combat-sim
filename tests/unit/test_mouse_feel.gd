extends GutTest
## The one mouse sensitivity (`MouseFeel`): what it means for the ship and the free look, and how a settings file with the two
## older settings loads, through a scratch `Settings`, without a change in feel.

const SettingsScript := preload("res://src/autoload/settings.gd")
const CONFIG_PATH := "user://test_mouse_feel.cfg"
## Saved pairs (full-turn speed, look gain): the old defaults, a tuned pair, each alone, and the ends of the old ranges.
const SAVED: Array = [[1200.0, 0.12], [1700.0, 0.2], [600.0, 0.12], [1200.0, 0.05], [100.0, 0.01], [100.0, 1.0], [10000.0, 0.01], [10000.0, 1.0]]

var settings: Node


func before_each() -> void:
	_delete_config()
	settings = SettingsScript.new()
	settings.config_path = CONFIG_PATH
	settings.joy_mappings_path = "user://test_no_such_gamecontrollerdb.txt"
	add_child_autofree(settings)


func after_all() -> void:
	_delete_config()


func _delete_config() -> void:
	if FileAccess.file_exists(CONFIG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CONFIG_PATH))


func _load(values: Dictionary) -> void:
	var cfg := ConfigFile.new()
	for key: String in values:
		cfg.set_value("settings", key, values[key])
	cfg.save(CONFIG_PATH)
	assert_eq(settings.revert(), OK)


func _full_rate() -> float:
	return MouseFeel.full_rate_px_s(float(settings.get_value(&"mouse_sensitivity")))


func _look_gain() -> float:
	return MouseFeel.look_deg_per_px(float(settings.get_value(&"mouse_sensitivity")), float(settings.get_value(&"mouse_look_ratio")))


func test_the_default_is_the_feel_the_mouse_had() -> void:
	assert_eq(_full_rate(), InputAdapter.MOUSE_FULL_RATE_PX_S)
	assert_almost_eq(_look_gain(), 0.12, 1e-9)


func test_higher_is_more_sensitive_for_the_ship_and_the_look_alike() -> void:
	assert_almost_eq(MouseFeel.full_rate_px_s(2.0), 600.0, 1e-6, "half the hand speed for the full turn rate")
	assert_almost_eq(MouseFeel.look_deg_per_px(2.0, 1.0), 0.24, 1e-9, "twice the turn for the same travel")


func test_saved_mouse_settings_keep_their_feel() -> void:
	for pair: Array in SAVED:
		_load({"mouse_full_rate_px_s": pair[0], "mouse_look_deg_per_px": pair[1]})
		assert_almost_eq(_full_rate() / float(pair[0]), 1.0, 1e-9, "%s: the ship turns as before" % [pair])
		assert_almost_eq(_look_gain() / float(pair[1]), 1.0, 1e-9, "%s: the look turns as before" % [pair])
		assert_false(settings.has_unsaved(), "as loaded, not as a change")
		for key: StringName in [&"mouse_sensitivity", &"mouse_look_ratio"]:
			assert_true(settings.schema.validate(key, settings.get_value(key))["ok"], "%s: %s is in its range" % [pair, key])
		assert_eq(settings.save(), OK)
		assert_eq(settings.revert(), OK)
		assert_almost_eq(_full_rate() / float(pair[0]), 1.0, 1e-9, "%s: still, once saved the new way" % [pair])
		assert_almost_eq(_look_gain() / float(pair[1]), 1.0, 1e-9)


func test_saving_drops_the_old_settings() -> void:
	_load({"mouse_full_rate_px_s": 600.0, "mouse_look_deg_per_px": 0.12})
	assert_eq(settings.save(), OK)
	var saved := ConfigFile.new()
	assert_eq(saved.load(CONFIG_PATH), OK)
	assert_false(saved.has_section_key("settings", "mouse_full_rate_px_s"))
	assert_false(saved.has_section_key("settings", "mouse_look_deg_per_px"))
	assert_eq(saved.get_value("settings", "mouse_sensitivity"), 2.0)


func test_a_file_with_one_old_setting_or_a_broken_one_takes_the_old_default_for_the_rest() -> void:
	_load({"mouse_full_rate_px_s": 600.0})
	assert_almost_eq(_full_rate(), 600.0, 1e-6)
	assert_almost_eq(_look_gain(), 0.12, 1e-9)
	_load({"mouse_full_rate_px_s": "fast", "mouse_look_deg_per_px": 0.3})
	assert_almost_eq(_full_rate(), 1200.0, 1e-6)
	assert_almost_eq(_look_gain(), 0.3, 1e-9)
	_load({"mouse_full_rate_px_s": 0.0})
	assert_almost_eq(_full_rate(), 1200.0, 1e-6, "out of its old range, as the game that wrote it read it")


func test_a_file_that_has_the_sensitivity_ignores_a_leftover_old_setting() -> void:
	_load({"mouse_sensitivity": 1.5, "mouse_full_rate_px_s": 100.0, "mouse_look_deg_per_px": 1.0})
	assert_eq(settings.get_value(&"mouse_sensitivity"), 1.5)
	assert_eq(settings.get_value(&"mouse_look_ratio"), 1.0)


func test_a_file_from_when_one_switch_turned_both_keeps_the_look_inverted() -> void:
	_load({"invert_y": true})
	assert_true(bool(settings.get_value(&"invert_y")))
	assert_true(bool(settings.get_value(&"invert_look_y")), "Invert pitch turned the free look too")
	_load({"invert_y": true, "invert_look_y": false})
	assert_false(bool(settings.get_value(&"invert_look_y")), "a file with both switches is read as it is")
