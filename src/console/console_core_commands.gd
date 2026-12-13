class_name ConsoleCoreCommands
extends RefCounted
## The console's own commands: help, state and values, settings, watches, the FPS counter and overlay, god mode, slow motion,
## command files, waits, screenshots and quit. Registered with the console node as the owner; the watch list lives here.

const SettingsScript := preload("res://src/autoload/settings.gd")

const MAX_WATCHES: int = 8
const TIMESCALE_MIN: float = 0.05
const TIMESCALE_MAX: float = 1.0  # above 1 each physics tick stretches; real warp is SimClock's
const TIMESCALE_RANGE: String = "0.05..1"

## The paths shown live under the FPS counter.
var watches: PackedStringArray = PackedStringArray()

var _registry: ConsoleRegistry
var _settings: SettingsScript
var _ui: ConsoleUI
var _fps_counter: FpsCounter
var _owner: Node = null


func _init(registry: ConsoleRegistry, settings: SettingsScript, ui: ConsoleUI, fps_counter: FpsCounter) -> void:
	_registry = registry
	_settings = settings
	_ui = ui
	_fps_counter = fps_counter


## Registers every core command under `owner`, the console node, whose viewport the screenshot reads.
func register(owner: Node) -> void:
	_owner = owner
	var value_arg: ConsoleArg = ConsoleArg.string_rest(&"value")
	value_arg.value_of = 0
	var commands: Array[Array] = [
		[ConsoleCommand.new(&"help", "List commands, or show one command's usage",
				[ConsoleArg.string_optional(&"command").with_suggestions(_command_name_list)]), _cmd_help],
		[ConsoleCommand.new(&"clear", "Clear the console log"), _cmd_clear],
		[ConsoleCommand.new(&"state", "List state providers, or every key = value of one (* = unsaved), or one key (state gate.shots)",
				[ConsoleArg.string_optional(&"provider").with_suggestions(_provider_name_list)]), _cmd_state],
		[ConsoleCommand.new(&"get", "Print one value, e.g. get ship.speed",
				[ConsoleArg.path_required(&"path")]), _cmd_get],
		[ConsoleCommand.new(&"set", "Type-checked write; settings.* apply now and stay session-only until save",
				[ConsoleArg.path_required(&"path", ConsoleArg.PathFilter.WRITABLE), value_arg]), _cmd_set],
		[ConsoleCommand.new(&"toggle", "Flip a writable bool",
				[ConsoleArg.path_required(&"path", ConsoleArg.PathFilter.WRITABLE_BOOL)]), _cmd_toggle],
		[ConsoleCommand.new(&"default", "Reset a setting to its default (session only until save)",
				[ConsoleArg.path_required(&"path", ConsoleArg.PathFilter.RESETTABLE)]), _cmd_default],
		[ConsoleCommand.new(&"save", "Persist all settings to user://settings.cfg"), _cmd_save],
		[ConsoleCommand.new(&"revert", "Reload settings from user://settings.cfg, dropping unsaved changes"),
				_cmd_revert],
		[ConsoleCommand.new(&"watch", "Show a live value under the FPS counter (max %d, session)" % MAX_WATCHES,
				[ConsoleArg.path_required(&"path")]), _cmd_watch],
		[ConsoleCommand.new(&"unwatch", "Stop watching a path, or all of them",
				[ConsoleArg.string_required(&"path").with_hint("path|all").with_suggestions(_unwatch_list)]),
				_cmd_unwatch],
		[ConsoleCommand.new(&"fps", "Show or hide the FPS counter (toggle settings.show_fps)",
				[ConsoleArg.bool_optional(&"state")]), _cmd_fps],
		[ConsoleCommand.new(&"overlay", "Show or hide the debug overlay (toggle settings.show_overlay, as F3 does)",
				[ConsoleArg.bool_optional(&"state")]), _cmd_overlay],
		[ConsoleCommand.new(&"god", "Toggle invulnerability (debug.invulnerable); session only, never saved",
				[ConsoleArg.bool_optional(&"state")]), _cmd_god],
		[ConsoleCommand.new(&"timescale", "Debug slow motion via Engine.time_scale, clamped to " + TIMESCALE_RANGE,
				[ConsoleArg.float_required(&"scale").with_hint(TIMESCALE_RANGE)]), _cmd_timescale],
		[ConsoleCommand.new(&"exec", "Run commands from a res:// or user:// file, one or more per line",
				[ConsoleArg.string_required(&"file")]), _cmd_exec],
		[ConsoleCommand.new(&"wait", "Delay the rest of the queue by N physics frames",
				[ConsoleArg.int_required(&"frames", 0, 1000000)]), _cmd_wait],
		[ConsoleCommand.new(&"screenshot", "Save the last rendered frame as a PNG (default user://screenshots/)",
				[ConsoleArg.string_optional(&"path")]), _cmd_screenshot],
		[ConsoleCommand.new(&"quit", "Quit with an exit code (default 0)",
				[ConsoleArg.int_optional(&"code", 0, 0, 255)]), _cmd_quit],
	]
	for pair: Array in commands:
		_registry.register_command(pair[0], pair[1], owner)


func _cmd_help(args: Dictionary) -> ConsoleResult:
	if args[&"command"] == null:
		return ConsoleResult.success(_registry.help())
	var command_name := StringName(String(args[&"command"]).to_lower())
	if not _registry.has_command(command_name):
		return ConsoleResult.failure(_registry.help(command_name)[0])
	return ConsoleResult.success(_registry.help(command_name))


func _cmd_clear(_args: Dictionary) -> ConsoleResult:
	_ui.clear_log()
	return ConsoleResult.success()


func _cmd_state(args: Dictionary) -> ConsoleResult:
	if args[&"provider"] == null:
		return ConsoleResult.line("providers: " + ", ".join(_provider_name_list()))
	var provider_name := StringName(String(args[&"provider"]).to_lower())
	if String(provider_name).contains(".") and not _registry.has_provider(provider_name):
		return ConsoleResult.line(_registry.format_path(String(args[&"provider"])))  # one key, as the docs' `state gate.shots`
	if not _registry.has_provider(provider_name):
		return ConsoleResult.failure("unknown provider '%s'%s" % [provider_name,
				ConsoleFormat.did_you_mean(String(provider_name), _provider_name_list())])
	var out: PackedStringArray = _registry.describe_provider(provider_name)
	if out.is_empty():
		out.append("%s has no keys" % provider_name)
	return ConsoleResult.success(out)


func _cmd_get(args: Dictionary) -> ConsoleResult:
	return ConsoleResult.line(_registry.format_path(args[&"path"]))


func _cmd_set(args: Dictionary) -> ConsoleResult:
	return _registry.write_text(args[&"path"], args[&"value"])


func _cmd_toggle(args: Dictionary) -> ConsoleResult:
	return _registry.toggle(args[&"path"])


func _cmd_default(args: Dictionary) -> ConsoleResult:
	return _registry.reset(args[&"path"])


func _cmd_save(_args: Dictionary) -> ConsoleResult:
	if _settings == null:
		return ConsoleResult.failure("there is no Settings node to save")
	if _settings.save() != OK:
		return ConsoleResult.failure(_settings.get_last_error())
	return ConsoleResult.line("settings saved to %s" % _settings.config_path)


func _cmd_revert(_args: Dictionary) -> ConsoleResult:
	if _settings == null:
		return ConsoleResult.failure("there is no Settings node to revert")
	var err: Error = _settings.revert()
	if err != OK:
		return ConsoleResult.failure("could not read %s (%s); using defaults" % [_settings.config_path,
				error_string(err)])
	return ConsoleResult.line("settings reloaded from %s" % _settings.config_path)


func _cmd_watch(args: Dictionary) -> ConsoleResult:
	var path: String = args[&"path"]
	if watches.has(path):
		return ConsoleResult.line("already watching %s" % path)
	if watches.size() >= MAX_WATCHES:
		return ConsoleResult.failure("the watch list is full (%d); unwatch something first" % MAX_WATCHES)
	watches.append(path)
	_fps_counter.set_watches(watches)
	return ConsoleResult.line("watching %s" % path)


func _cmd_unwatch(args: Dictionary) -> ConsoleResult:
	var target: String = args[&"path"]
	if target == "all":
		var count: int = watches.size()
		watches.clear()
		_fps_counter.set_watches(watches)
		return ConsoleResult.line("unwatched %d" % count)
	if not watches.has(target):
		return ConsoleResult.failure("not watching '%s'%s" % [target, ConsoleFormat.did_you_mean(target, watches)])
	watches.remove_at(watches.find(target))
	_fps_counter.set_watches(watches)
	return ConsoleResult.line("unwatched %s" % target)


func _cmd_fps(args: Dictionary) -> ConsoleResult:
	return _registry.toggle("settings.show_fps", args[&"state"])


func _cmd_overlay(args: Dictionary) -> ConsoleResult:
	return _registry.toggle("settings.show_overlay", args[&"state"])


func _cmd_god(args: Dictionary) -> ConsoleResult:
	return _registry.toggle("debug.invulnerable", args[&"state"])


func _cmd_timescale(args: Dictionary) -> ConsoleResult:
	var requested: float = args[&"scale"]
	var applied: float = clampf(requested, TIMESCALE_MIN, TIMESCALE_MAX)
	Engine.time_scale = applied
	var text: String = "timescale = %s" % ConsoleFormat.number(applied)
	if applied != requested:
		text += " (clamped to %s)" % TIMESCALE_RANGE
	return ConsoleResult.line(text)


func _cmd_exec(args: Dictionary) -> ConsoleResult:
	var requested: String = args[&"file"]
	var path: String = ConsoleScripts.resolve_script_path(requested)
	if not FileAccess.file_exists(path) and not requested.is_absolute_path():
		return ConsoleResult.failure("no such file '%s' in user:// or res://" % requested)
	var loaded: Dictionary = ConsoleScripts.load_script_file(path)
	if not loaded["ok"]:
		return ConsoleResult.failure(loaded["error"])
	var statements: Array[PackedStringArray] = loaded["statements"]
	var result := ConsoleResult.line("exec %s: %d commands" % [path, statements.size()])
	result.inject = statements
	return result


func _cmd_wait(args: Dictionary) -> ConsoleResult:
	var result := ConsoleResult.success()
	result.wait_frames = int(args[&"frames"])
	return result


# Bug reports and software-Vulkan checks in CI-like containers both want a picture of what the renderer drew.
# The timestamp only names the file; it never feeds gameplay.
func _cmd_screenshot(args: Dictionary) -> ConsoleResult:
	if DisplayServer.get_name() == "headless":
		return ConsoleResult.failure("screenshot needs a rendering display (this run is --headless)")
	var path: String = "" if args[&"path"] == null else String(args[&"path"])
	if path.is_empty():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("user://screenshots"))
		path = "user://screenshots/shot_%s.png" % Time.get_datetime_string_from_system().replace(":", "-")
	var image: Image = _owner.get_viewport().get_texture().get_image()
	if image == null or image.is_empty():
		return ConsoleResult.failure("no rendered frame to capture yet")
	var err: Error = image.save_png(path)
	if err != OK:
		return ConsoleResult.failure("could not write %s (%s)" % [path, error_string(err)])
	return ConsoleResult.success(PackedStringArray(["saved %s (%dx%d)" % [ProjectSettings.globalize_path(path), image.get_width(),
			image.get_height()]]))


func _cmd_quit(args: Dictionary) -> ConsoleResult:
	var result := ConsoleResult.success()
	result.quit_code = int(args[&"code"])
	return result


func _command_name_list() -> PackedStringArray:
	var out := PackedStringArray()
	for command_name: StringName in _registry.command_names():
		out.append(String(command_name))
	return out


func _provider_name_list() -> PackedStringArray:
	var out := PackedStringArray()
	for provider_name: StringName in _registry.provider_names():
		out.append(String(provider_name))
	return out


func _unwatch_list() -> PackedStringArray:
	var out: PackedStringArray = watches.duplicate()
	out.append("all")
	return out
