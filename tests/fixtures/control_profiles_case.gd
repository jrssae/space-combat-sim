class_name ControlProfilesCase
extends GutTest
## The shared harness of the control profile tests: the node on scratch folders, a scratch Settings and its own console
## registry, a one-pad input source, and the helpers that boot, restart and clean them.

const ControlProfilesScript := preload("res://src/autoload/control_profiles.gd")
const SettingsScript := preload("res://src/autoload/settings.gd")
const DebugConsoleScript := preload("res://src/autoload/debug_console.gd")

const USER_DIR := "user://test_control_profiles"
const CONFIG_PATH := "user://test_control_profiles_settings.cfg"
const HISTORY_PATH := "user://test_control_profiles_history.txt"
const DT := 1.0 / 60.0


## GodotInputSource with one fake pad, driven with parse_input_event.
class OnePadSource:
	extends GodotInputSource

	## Past any id a real pad gets (Godot numbers them from 0), so a pad on the desk cannot feed the test.
	const DEVICE: int = 15

	func _pad_ids() -> Array[int]:
		var pads: Array[int] = [DEVICE]
		return pads

	func _pad_guid(_pad: int) -> String:
		return "fakepad0"

	func _pad_name(_pad: int) -> String:
		return "Fake Pad"


var default_profile: ControlProfile
var settings: SettingsScript
var console: DebugConsoleScript
var registry: ConsoleRegistry
var node: ControlProfilesScript
var source: OnePadSource
var adapter: InputAdapter
var resyncs: int = 0


func before_all() -> void:
	default_profile = ControlProfiles.store.default_profile()


func before_each() -> void:
	_clean()
	default_profile.apply_to_input_map()
	source = OnePadSource.new()
	adapter = InputAdapter.new()
	_boot()


func after_each() -> void:
	_release_everything()
	_shutdown()
	default_profile.apply_to_input_map()
	_clean()


func after_all() -> void:
	_clean()


# --- Helpers --------------------------------------------------------------------------------------------------


# A fresh "process": Settings reading the scratch file, a console (its registry and `set`/`default`/`save`
# commands), and the node under test.
func _boot() -> void:
	resyncs = 0
	settings = _make_settings()
	console = DebugConsoleScript.new()
	console.settings = settings
	console.history = ConsoleHistory.new(HISTORY_PATH)
	console.autoexec_path = "user://test_no_such_autoexec.cfg"
	console.user_args = PackedStringArray()
	console.run_startup = false
	console.mirror_stdout = false
	add_child_autofree(console)
	registry = console.registry
	node = _make_node()


func _shutdown() -> void:
	_free_node()
	for freed: Node in [console, settings]:
		if is_instance_valid(freed):
			if freed.get_parent() != null:
				freed.get_parent().remove_child(freed)
			freed.free()


func _make_settings() -> SettingsScript:
	var made: SettingsScript = SettingsScript.new()
	made.config_path = CONFIG_PATH
	made.joy_mappings_path = "user://test_no_such_gamecontrollerdb.txt"
	add_child_autofree(made)
	return made


func _make_node() -> ControlProfilesScript:
	var made: ControlProfilesScript = ControlProfilesScript.new()
	made.store = ControlProfileStore.new(ControlProfileStore.DEFAULT_BUILTIN_DIR, USER_DIR)
	made.settings = settings
	made.registry = registry
	made.resync_input = func() -> void:
		resyncs += 1
		adapter.resync_edges(source)
	add_child_autofree(made)
	return made


func _free_node() -> void:
	if is_instance_valid(node):
		if node.get_parent() != null:
			node.get_parent().remove_child(node)
		node.free()


func _run(line: String) -> ConsoleResult:
	var results: Array[ConsoleResult] = registry.execute(line)
	return results[0]


# `set settings.control_profile <value>` through the settings provider; the refusal text, or "" when it worked.
func _setting_write(value: String) -> String:
	var result: ConsoleResult = _run("set settings.control_profile " + value)
	return "" if result.ok else result.error


func _stored_user_profiles() -> PackedStringArray:
	return ControlProfileStore.new(ControlProfileStore.DEFAULT_BUILTIN_DIR, USER_DIR).user_names()


func _descriptors(action: StringName) -> PackedStringArray:
	return ControlProfile.from_input_map().descriptors_for(action)


# The whole game part of the InputMap as text (descriptors and deadzones, in order).
func _snapshot() -> String:
	return ControlProfile.from_input_map("snapshot").to_config_text()


func _write_user_profile(profile_name: String, profile: ControlProfile) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(USER_DIR))
	var file := FileAccess.open(USER_DIR.path_join(profile_name + ".cfg"), FileAccess.WRITE)
	file.store_string(profile.to_config_text())
	file.close()


func _clean() -> void:
	if FileAccess.file_exists(CONFIG_PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(CONFIG_PATH))
	if not DirAccess.dir_exists_absolute(USER_DIR):
		return
	for file_name: String in DirAccess.get_files_at(USER_DIR):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(USER_DIR.path_join(file_name)))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(USER_DIR))


func _axis(axis: JoyAxis, value: float) -> void:
	var e := InputEventJoypadMotion.new()
	e.device = OnePadSource.DEVICE
	e.axis = axis
	e.axis_value = value
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _button(button: JoyButton, pressed: bool) -> void:
	var e := InputEventJoypadButton.new()
	e.device = OnePadSource.DEVICE
	e.button_index = button
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _key(key: Key, pressed: bool) -> void:
	var e := InputEventKey.new()
	e.physical_keycode = key
	e.keycode = key
	e.pressed = pressed
	Input.parse_input_event(e)
	Input.flush_buffered_events()


func _release_everything() -> void:
	for axis: int in 6:
		_axis(axis as JoyAxis, 0.0)
	for button: int in 15:
		_button(button as JoyButton, false)
	for key: Key in [KEY_K, KEY_Y]:
		_key(key, false)
	Input.flush_buffered_events()
