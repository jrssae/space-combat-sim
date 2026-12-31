extends Node
## Settings autoload: schema-driven typed values (architecture §6.4).
## `set_value` applies immediately, for this run: the key stays unsaved until `save()` writes every value to `config_path`
## (all but the entries the schema marks for one run only).
## What the player picks in a menu is kept with no button for it: `change` applies the value and writes that key alone `KEEP_DELAY_S`
## later (a slider's drag is one write), or at the latest when the page or the game is left (`flush`). A value the console or the
## command line set for the run is never written along with it.
## Pad calibration (`[pads]`, trigger rest per GUID) is data owned by the input layer, not a schema key.
## A test run never reads or writes the player's saved file (M7-T47): it starts from the schema's defaults, so the
## suite's results do not depend on what the player last saved.

signal changed(key: StringName, value: Variant)

const DEFAULT_CONFIG_PATH := "user://settings.cfg"
const DEFAULT_JOY_MAPPINGS_PATH := "user://gamecontrollerdb.txt"
## A change made in a menu is written this long after the last one, s.
const KEEP_DELAY_S: float = 0.5
const _SECTION := "settings"
const _PADS_SECTION := "pads"
## Which version of the defaults a file was saved with (`SettingsSchema.DEFAULTS_VERSION`).
const _FILE_SECTION := "file"
const _DEFAULTS_KEY := "defaults"
## Set by a test run so the Godot processes it starts keep the player's settings out too.
const TEST_RUN_ENV := "SCS_TEST_SETTINGS"

## Overridable before `_ready` (tests point these at scratch files).
var config_path: String = DEFAULT_CONFIG_PATH
var joy_mappings_path: String = DEFAULT_JOY_MAPPINGS_PATH
## The player's own files. While `test_run` is on they are never read or written, whatever `config_path` says.
var player_config_path: String = DEFAULT_CONFIG_PATH
var player_joy_mappings_path: String = DEFAULT_JOY_MAPPINGS_PATH
## On under GUT and in the processes a test run starts; tests that use a file of their own point `config_path` at it.
var test_run: bool = is_test_run(OS.get_cmdline_args(), OS.get_environment(TEST_RUN_ENV))

var schema := SettingsSchema.new()

## Extra checks a subsystem adds on top of the schema for writes through `set_value`: key -> Callable(value) -> String,
## empty when the value is fine, otherwise why not (ControlProfiles checks that `control_profile` names a valid
## profile). Not consulted when loading from disk or on `reset`, so a stale saved value never blocks start-up.
var validators: Dictionary = {}

var _values: Dictionary = {}
var _unsaved: Dictionary = {}
var _on_disk: Dictionary = {}  # key -> the value the file holds (the default where it holds none)
var _to_keep: Dictionary[StringName, bool] = {}  # changed in a menu, not written yet
var _keep_in_s: float = 0.0
var _pad_trigger_rest: Dictionary = {}
var _last_error: String = ""


func _init() -> void:
	_load_defaults()
	if test_run:
		OS.set_environment(TEST_RUN_ENV, "1")


## Whether this process is a test run: GUT's command-line runner, or a process started with the test-run variable set.
static func is_test_run(args: PackedStringArray, env_value: String) -> bool:
	if env_value == "1":
		return true
	for arg: String in args:
		if arg.ends_with("gut_cmdln.gd"):
			return true
	return false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	revert()
	apply_args(OS.get_cmdline_user_args())
	_apply_joy_mappings()


func _process(delta: float) -> void:
	_keep_in_s -= delta
	if _keep_in_s <= 0.0:
		flush()


func _exit_tree() -> void:
	flush()


## Sets what the command line's options ask for (`SettingsSchema.from_args`), for this run: unsaved, as a console `set` is.
func apply_args(args: PackedStringArray) -> void:
	var asked: Dictionary[StringName, String] = schema.from_args(args)
	for key: StringName in asked:
		if set_from_text(key, asked[key]) != OK:
			push_error("Settings: %s=%s: %s" % [schema.get_entry(key)["arg"], asked[key], get_last_error()])


func get_value(key: StringName) -> Variant:
	return _values.get(key)


## Validated write. Applies now, marks the key unsaved, emits `changed`. Never touches the disk.
func set_value(key: StringName, value: Variant) -> Error:
	var result: Dictionary = schema.validate(key, value)
	if not result["ok"]:
		_last_error = result["error"]
		return ERR_INVALID_PARAMETER
	var check: Callable = validators.get(key, Callable())
	if check.is_valid():
		var problem: String = String(check.call(result["value"]))
		if not problem.is_empty():
			_last_error = problem
			return ERR_INVALID_PARAMETER
	_last_error = ""
	_store(key, result["value"], true)
	return OK


## `set_value` for a change the player makes in a menu: it is written to the file by itself.
func change(key: StringName, value: Variant) -> Error:
	var err: Error = set_value(key, value)
	if err == OK:
		_keep(key)
	return err


## `reset` for a menu: the default is written to the file by itself.
func change_to_default(key: StringName) -> Error:
	var err: Error = reset(key)
	if err == OK:
		_keep(key)
	return err


func _keep(key: StringName) -> void:
	_to_keep[key] = true
	_keep_in_s = KEEP_DELAY_S
	set_process(true)


## Writes one setting to the file now, as it stands, and nothing else that is unsaved.
func keep_now(key: StringName) -> Error:
	_to_keep[key] = true
	return flush()


## Writes the menu changes that still wait, and nothing else that is unsaved.
func flush() -> Error:
	set_process(false)
	if _to_keep.is_empty():
		return OK
	var values: Dictionary = _on_disk.duplicate()
	for key: StringName in _to_keep:
		values[key] = _values[key]
	var err: Error = _write(values)
	if err == OK:
		for key: StringName in _to_keep:
			_unsaved.erase(key)
		_to_keep.clear()  # else the next flush tries again
	return err


## Like `set_value`, but from text (console, config files): "on", "0.2", "cockpit".
func set_from_text(key: StringName, text: String) -> Error:
	var result: Dictionary = schema.parse(key, text)
	if not result["ok"]:
		_last_error = result["error"]
		return ERR_INVALID_PARAMETER
	return set_value(key, result["value"])


## Back to the schema default for this session (unsaved until `save`).
func reset(key: StringName) -> Error:
	if not schema.has_key(key):
		_last_error = "unknown setting '%s'" % key
		return ERR_INVALID_PARAMETER
	_last_error = ""
	_store(key, schema.get_default(key), true)
	return OK


func is_unsaved(key: StringName) -> bool:
	return _unsaved.has(key)


func has_unsaved() -> bool:
	return not _unsaved.is_empty()


## Message for the last rejected write, empty after a successful one.
func get_last_error() -> String:
	return _last_error


func keys() -> Array[StringName]:
	return schema.keys()


## Writes `config_path`; in a test run pointed at the player's file it keeps the values in memory and writes nothing.
func save() -> Error:
	var err: Error = _write(_values)
	if err == OK:
		_unsaved.clear()
		_to_keep.clear()
		set_process(false)
	return err


# Writes `values`, one for every key, with the pads' calibration; nothing in a test run pointed at the player's file.
func _write(values: Dictionary) -> Error:
	if not _is_player_file(config_path):
		var cfg := ConfigFile.new()
		for key: StringName in schema.keys():
			if schema.is_saved(key):
				cfg.set_value(_SECTION, String(key), _to_config(key, values[key]))
		cfg.set_value(_FILE_SECTION, _DEFAULTS_KEY, SettingsSchema.DEFAULTS_VERSION)
		for guid: String in _pad_trigger_rest.keys():
			cfg.set_value(_PADS_SECTION, guid, _pad_trigger_rest[guid])
		var err: Error = cfg.save(config_path)
		if err != OK:
			_last_error = "could not write %s (%s)" % [config_path, error_string(err)]
			return err
	_on_disk = values.duplicate()
	return OK


## Reload from disk (defaults for anything missing or invalid). Drops unsaved changes.
func revert() -> Error:
	var loaded: Dictionary = {}
	for key: StringName in schema.keys():
		loaded[key] = schema.get_default(key)
	var pads: Dictionary = {}
	var cfg := ConfigFile.new()
	var err: Error = OK
	if not _is_player_file(config_path) and FileAccess.file_exists(config_path):
		err = cfg.load(config_path)
		if err == OK:
			var saved: Dictionary = {}
			if cfg.has_section(_SECTION):
				for file_key: String in cfg.get_section_keys(_SECTION):
					saved[StringName(file_key)] = cfg.get_value(_SECTION, file_key)
			loaded.merge(schema.converted(saved), true)
			for key: StringName in schema.keys():
				var file_key: String = _file_key(cfg, key) if schema.is_saved(key) else ""
				if not file_key.is_empty():
					var raw: Variant = schema.retired_value(key, cfg.get_value(_SECTION, file_key))
					raw = schema.current_default(key, raw, int(cfg.get_value(_FILE_SECTION, _DEFAULTS_KEY, 0)))
					var result: Dictionary = schema.validate(key, _from_config(key, raw))
					if result["ok"]:
						loaded[key] = result["value"]
					else:
						push_warning("Settings: ignoring %s in %s: %s" % [file_key, config_path, result["error"]])
			if cfg.has_section(_PADS_SECTION):
				for guid: String in cfg.get_section_keys(_PADS_SECTION):
					pads[guid] = float(cfg.get_value(_PADS_SECTION, guid))
		else:
			push_warning("Settings: could not read %s (%s); using defaults" % [config_path, error_string(err)])
	_unsaved.clear()
	_to_keep.clear()
	set_process(false)
	_on_disk = loaded.duplicate()
	_pad_trigger_rest = pads
	for key: StringName in schema.keys():
		_store(key, loaded[key], false)
	return err


## Trigger rest value (0 or -1) last calibrated for a pad GUID, or `fallback` if unknown.
func get_trigger_rest(guid: String, fallback: float = 0.0) -> float:
	return float(_pad_trigger_rest.get(guid, fallback))


func set_trigger_rest(guid: String, rest: float) -> void:
	_pad_trigger_rest[guid] = rest


func get_pad_calibration() -> Dictionary:
	return _pad_trigger_rest.duplicate()


# True when `path` is one of the player's files and this is a test run, which must leave them alone.
func _is_player_file(path: String) -> bool:
	if not test_run:
		return false
	var target: String = ProjectSettings.globalize_path(path).simplify_path()
	for own: String in [player_config_path, player_joy_mappings_path]:
		if target == ProjectSettings.globalize_path(own).simplify_path():
			return true
	return false


func _load_defaults() -> void:
	for key: StringName in schema.keys():
		_values[key] = schema.get_default(key)
	_on_disk = _values.duplicate()


func _store(key: StringName, value: Variant, mark_unsaved: bool) -> void:
	var previous: Variant = _values.get(key)
	_values[key] = value
	if mark_unsaved:
		_unsaved[key] = true
	if previous != value:
		changed.emit(key, value)


# The name `key` is stored under in a loaded file: its current name, else a former one (SettingsSchema.RENAMED),
# else "" when the file has neither.
func _file_key(cfg: ConfigFile, key: StringName) -> String:
	if cfg.has_section_key(_SECTION, String(key)):
		return String(key)
	for old: StringName in schema.old_names(key):
		if cfg.has_section_key(_SECTION, String(old)):
			return String(old)
	return ""


# Enums are stored as plain strings so the file stays readable and hand-editable.
func _to_config(key: StringName, value: Variant) -> Variant:
	if schema.get_type(key) == SettingsSchema.TYPE_ENUM:
		return String(value)
	return value


func _from_config(key: StringName, value: Variant) -> Variant:
	if schema.get_type(key) == SettingsSchema.TYPE_ENUM and typeof(value) == TYPE_STRING:
		return StringName(value)
	return value


# SDL mapping lines for pads that land on the wrong JOY_* indices (architecture §6.1).
func _apply_joy_mappings() -> void:
	if _is_player_file(joy_mappings_path) or not FileAccess.file_exists(joy_mappings_path):
		return
	var text: String = FileAccess.get_file_as_string(joy_mappings_path)
	for raw_line: String in text.split("\n"):
		var line := raw_line.strip_edges()
		if line.is_empty() or line.begins_with("#"):
			continue
		Input.add_joy_mapping(line, true)
