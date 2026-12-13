extends Node
## DebugConsole autoload: the always-on ` console (architecture §6.4). Owns the ConsoleRegistry, the ConsoleUI and
## FpsCounter canvas layers, the ConsoleLogger and the session-only DebugFlags. Runs while the tree is paused.
##
## Subsystems extend it only by registering, in `_ready`, with themselves as owner (and `unregister_owner(self)` in
## `_exit_tree`); this script imports no gameplay subsystem:
##
##     DebugConsole.registry.register_command(ConsoleCommand.new(&"assist", "Toggle or set flight assist",
##         [ConsoleArg.bool_optional(&"state")]), _cmd_assist, self)
##     DebugConsole.registry.register_provider(&"ship", ConsoleVars.new({...}), self)
##
## Every statement and its output go to the log and to stdout as `[console] > cmd` / `[console] output`; errors go to
## stderr as `[console] error: ...`. Startup scripts (user://autoexec.cfg, then `--console-file=<path>`, then
## `--console-exec="cmd; cmd"`, all after `--` on the command line) run one physics frame after the current scene is
## ready; with `--console-strict` the first error quits with exit code 1.

signal opened
signal closed
## The startup scripts have been queued and run up to their first `wait` (or to the end).
signal startup_completed

const ConsoleUIScene: PackedScene = preload("res://src/console/console_ui.tscn")
const FpsCounterScene: PackedScene = preload("res://src/console/fps_counter.tscn")
const SettingsScript := preload("res://src/autoload/settings.gd")
const SimClockScript := preload("res://src/autoload/sim_clock.gd")

## Physical key, so it is the same key on every layout. Never an InputMap action (tests/unit/test_input_map.gd).
const CONSOLE_KEY: Key = KEY_QUOTELEFT
## The same key position on an ISO keyboard, where it sits left of 1 and Wayland reports it as the section sign (167) even
## when the layout types a backtick on it (M7-T39).
const CONSOLE_KEY_ISO: Key = KEY_SECTION
const DEFAULT_AUTOEXEC_PATH: String = "user://autoexec.cfg"
const MAX_WATCHES: int = ConsoleCoreCommands.MAX_WATCHES
const MAX_STATEMENTS_PER_PUMP: int = 10000
const OUTPUT_PREFIX: String = "[console] "

var registry: ConsoleRegistry = ConsoleRegistry.new()
## Session-only cheats (`debug` provider). Gameplay reads e.g. `DebugConsole.flags.invulnerable`.
var flags: DebugFlags = DebugFlags.new()
var history: ConsoleHistory = ConsoleHistory.new()
var ui: ConsoleUI = null
var fps_counter: FpsCounter = null
## Set by `--console-strict` (or a test): the first error quits with exit code 1.
var strict: bool = false

# Injection points, read when the node enters the tree. The defaults are what the autoload uses; tests point them
# at scratch instances and files.
var settings: SettingsScript = null  ## null: /root/Settings
var sim_clock: SimClockScript = null  ## null: /root/SimClock
var autoexec_path: String = DEFAULT_AUTOEXEC_PATH
var user_args: PackedStringArray = OS.get_cmdline_user_args()
var run_startup: bool = true
var mirror_stdout: bool = true
## Wall-clock seconds between silencing every sound and quitting (several audio mixes).
const QUIT_SETTLE_S: float = 0.5
## Callable(code: int); defaults to `get_tree().quit(code)`.
var quit_handler: Callable = Callable()

var _logger: ConsoleLogger = ConsoleLogger.new()
var _logger_added: bool = false
var _open: bool = false
var _paused_by_console: bool = false
var _queue: Array[PackedStringArray] = []
var _wait_frames: int = 0
var _halted: bool = false
var _core: ConsoleCoreCommands = null
var _input_source_ref: WeakRef = null
var _input_adapter_ref: WeakRef = null


func _init() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS


func _enter_tree() -> void:
	if not _logger_added:
		OS.add_logger(_logger)
		_logger_added = true


func _ready() -> void:
	if settings == null:
		settings = get_node_or_null(^"/root/Settings") as SettingsScript
	if sim_clock == null:
		sim_clock = get_node_or_null(^"/root/SimClock") as SimClockScript
	history.load_file()

	ui = ConsoleUIScene.instantiate() as ConsoleUI
	ui.history = history
	ui.completer = registry.complete
	ui.logger = _logger
	ui.submitted.connect(_on_ui_submitted)
	add_child(ui)
	fps_counter = FpsCounterScene.instantiate() as FpsCounter
	fps_counter.formatter = registry.format_path
	add_child(fps_counter)

	_core = ConsoleCoreCommands.new(registry, settings, ui, fps_counter)
	_core.register(self)
	_register_providers()
	if settings != null:
		settings.changed.connect(_on_setting_changed)
		fps_counter.show_fps = bool(settings.get_value(&"show_fps"))
	if run_startup:
		_run_startup_when_ready()


func _exit_tree() -> void:
	if _logger_added:
		OS.remove_logger(_logger)
		_logger_added = false
	if _open:
		# Leaving while open: hand the keyboard back and undo our pause. The UI nodes have already left the tree.
		_open = false
		_apply_input_mask()
		if _paused_by_console:
			_paused_by_console = false
			get_tree().paused = false


func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null:
		return
	if _is_console_key(key):
		if not _open and not _console_enabled():
			return  # console_enabled = false: the key does nothing (it is bound to no action either)
		get_viewport().set_input_as_handled()  # never reaches the prompt as a character
		if key.pressed and not key.echo:
			toggle()
		return
	if _open and key.pressed and not key.echo and _is_key(key, KEY_ESCAPE):
		get_viewport().set_input_as_handled()
		close()


func _physics_process(_delta: float) -> void:
	if _wait_frames > 0:
		_wait_frames -= 1
		if _wait_frames == 0:
			_pump()


# --- Opening and input -------------------------------------------------------------------------------------------


func is_open() -> bool:
	return _open


## True while the console has the keyboard: GodotInputSource then drops key and mouse bindings (§6.1).
func captures_keyboard() -> bool:
	return _open


func open() -> void:
	if _open:
		return
	_open = true
	_apply_input_mask()
	ui.set_open(true)
	if settings != null and bool(settings.get_value(&"console_pause_on_open")) and not get_tree().paused:
		get_tree().paused = true
		_paused_by_console = true
	opened.emit()


func close() -> void:
	if not _open:
		return
	_open = false
	_apply_input_mask()
	ui.set_open(false)
	if _paused_by_console:
		_paused_by_console = false
		if is_inside_tree():
			get_tree().paused = false
	closed.emit()


func toggle() -> void:
	if _open:
		close()
	else:
		open()


## The gameplay input source (and the adapter that samples it) the console masks while open and exposes as the
## `input` provider. Both are held weakly: the scene that owns them keeps them alive. Pass null to detach.
func set_input_source(source: InputSource, adapter: InputAdapter = null) -> void:
	var previous: InputSource = _input_source()
	if previous != null and previous != source:
		previous.keyboard_mouse_enabled = true
	_input_source_ref = (weakref(source) as WeakRef) if source != null else null
	_input_adapter_ref = (weakref(adapter) as WeakRef) if adapter != null else null
	registry.unregister_provider(&"input")
	if source == null:
		return
	source.keyboard_mouse_enabled = not _open
	registry.register_provider(&"input", ConsoleProviders.input_vars(adapter != null, _input_source, _input_adapter), source)


## Re-seeds the input adapter's edge state from what is held now. Call it after the bindings changed under the
## adapter (a control profile was applied), so a button that now means something else cannot fire an edge.
func resync_input_edges() -> void:
	var source: InputSource = _input_source()
	var adapter: InputAdapter = _input_adapter()
	if source != null and adapter != null:
		adapter.resync_edges(source)


# --- Running commands --------------------------------------------------------------------------------------------


## Runs a line as if it had been typed at the prompt (it is not added to history).
func submit(line: String) -> void:
	var tokenizer := ConsoleTokenizer.new()
	var statements: Array[PackedStringArray] = tokenizer.split(line)
	if not tokenizer.error.is_empty():
		_output("> " + line.strip_edges(), ConsoleUI.LineKind.ECHO)
		_report_error(tokenizer.error)
		return
	enqueue(statements)


## Appends statements to the queue and runs it (up to the next `wait`).
func enqueue(statements: Array[PackedStringArray]) -> void:
	if _halted:
		return
	_queue.append_array(statements)
	_pump()


## True while a `wait` holds statements back.
func is_waiting() -> bool:
	return _wait_frames > 0


## Ends a wait early, so the rest of the queue runs on the next physics frame: a command that holds the queue until it is done
## (`bench`, M4-T01) asks for a long wait and releases it when it finishes.
func release_wait() -> void:
	if _wait_frames > 1:
		_wait_frames = 1


func watches() -> PackedStringArray:
	return _core.watches.duplicate() if _core != null else PackedStringArray()


## The log as plain text, oldest first.
func log_lines() -> PackedStringArray:
	return ui.lines()


## Runs the startup scripts now: user://autoexec.cfg, every `--console-file`, then every `--console-exec`.
func run_startup_scripts() -> void:
	var parsed: Dictionary = parse_user_args(user_args)
	strict = strict or bool(parsed["strict"])
	var statements: Array[PackedStringArray] = []
	if FileAccess.file_exists(autoexec_path):
		if not _collect(load_script_file(autoexec_path), statements):
			return
	for path: String in parsed["files"]:
		if not _collect(load_script_file(resolve_script_path(path)), statements):
			return
	var tokenizer := ConsoleTokenizer.new()
	for line: String in parsed["execs"]:
		var exec_statements: Array[PackedStringArray] = tokenizer.split(line)
		if not tokenizer.error.is_empty():
			_report_error("%s: %s" % [ConsoleScripts.ARG_EXEC, tokenizer.error])
			if _halted:
				return
			continue
		statements.append_array(exec_statements)
	enqueue(statements)


## Forwards to `ConsoleScripts.parse_user_args`.
static func parse_user_args(args: PackedStringArray) -> Dictionary:
	return ConsoleScripts.parse_user_args(args)


## Forwards to `ConsoleScripts.load_script_file`.
static func load_script_file(path: String) -> Dictionary:
	return ConsoleScripts.load_script_file(path)


## Forwards to `ConsoleScripts.resolve_script_path`.
static func resolve_script_path(path: String) -> String:
	return ConsoleScripts.resolve_script_path(path)


func _run_startup_when_ready() -> void:
	await get_tree().process_frame  # the current scene has been added and is ready
	if not is_inside_tree():
		return
	await get_tree().physics_frame  # ...and one physics frame later its deferred setup has run
	if not is_inside_tree():
		return
	run_startup_scripts()
	startup_completed.emit()


func _collect(loaded: Dictionary, into: Array[PackedStringArray]) -> bool:
	if not loaded["ok"]:
		_report_error(loaded["error"])
		return not _halted
	var found: Array[PackedStringArray] = loaded["statements"]
	into.append_array(found)
	return true


func _pump() -> void:
	var budget: int = MAX_STATEMENTS_PER_PUMP
	while not _queue.is_empty() and _wait_frames == 0 and not _halted:
		budget -= 1
		if budget < 0:
			_queue.clear()
			_report_error("too many commands in one frame (recursive exec?)")
			return
		var tokens: PackedStringArray = _queue.pop_front()
		_output("> " + ConsoleFormat.join_tokens(tokens), ConsoleUI.LineKind.ECHO)
		var result: ConsoleResult = registry.execute_tokens(tokens)
		for text: String in result.lines:
			_output(text, ConsoleUI.LineKind.OUTPUT)
		if not result.ok:
			_report_error(result.error)
			continue
		if not result.inject.is_empty():
			var merged: Array[PackedStringArray] = result.inject.duplicate()
			merged.append_array(_queue)
			_queue = merged
		if result.quit_code >= 0:
			_quit(result.quit_code)
			return
		if result.wait_frames > 0:
			_wait_frames = result.wait_frames


func _report_error(message: String) -> void:
	_output("error: " + message, ConsoleUI.LineKind.ERROR)
	if strict:
		_quit(1)


func _quit(code: int) -> void:
	_halted = true
	_queue.clear()
	_wait_frames = 0
	if quit_handler.is_valid():
		quit_handler.call(code)
	elif is_inside_tree():
		# A sound playing at quit keeps its stream alive ("resources still in use at exit"), so silence everything and quit once
		# the audio thread has let the stopped sounds go (a frame alone can come before its next mix).
		get_tree().paused = true  # nothing starts a new sound meanwhile
		_silence(get_tree().root)
		await get_tree().create_timer(QUIT_SETTLE_S, true, false, true).timeout
		get_tree().quit(code)


static func _silence(node: Node) -> void:
	if node is AudioStreamPlayer:
		(node as AudioStreamPlayer).stop()
		(node as AudioStreamPlayer).stream = null
	elif node is AudioStreamPlayer3D:
		(node as AudioStreamPlayer3D).stop()
		(node as AudioStreamPlayer3D).stream = null
	elif node is AudioStreamPlayer2D:
		(node as AudioStreamPlayer2D).stop()
		(node as AudioStreamPlayer2D).stream = null
	for child: Node in node.get_children():
		_silence(child)


func _output(text: String, kind: ConsoleUI.LineKind) -> void:
	if ui != null:
		ui.append(text, kind)
	if mirror_stdout:
		if kind == ConsoleUI.LineKind.ERROR:
			printerr(OUTPUT_PREFIX + text)
		else:
			print(OUTPUT_PREFIX + text)


func _on_ui_submitted(line: String) -> void:
	submit(line)


func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key == &"show_fps":
		fps_counter.show_fps = bool(value)


func _console_enabled() -> bool:
	return settings == null or bool(settings.get_value(&"console_enabled"))


## True for the console key at either keyboard shape (ANSI backquote, ISO section sign).
static func is_console_physical(code: Key) -> bool:
	return code == CONSOLE_KEY or code == CONSOLE_KEY_ISO


static func _is_console_key(key: InputEventKey) -> bool:
	# Synthetic events (tests, remapping tools) may carry only the logical keycode.
	return is_console_physical(key.physical_keycode) or (key.physical_keycode == KEY_NONE and key.keycode == CONSOLE_KEY)


static func _is_key(key: InputEventKey, which: Key) -> bool:
	return key.physical_keycode == which or key.keycode == which


func _apply_input_mask() -> void:
	var source: InputSource = _input_source()
	if source == null:
		return
	source.keyboard_mouse_enabled = not _open
	var adapter: InputAdapter = _input_adapter()
	if adapter != null:
		adapter.resync_edges(source)  # a key held across the transition must not fire an edge


func _input_source() -> InputSource:
	if _input_source_ref == null:
		return null
	return _input_source_ref.get_ref() as InputSource


func _input_adapter() -> InputAdapter:
	if _input_adapter_ref == null:
		return null
	return _input_adapter_ref.get_ref() as InputAdapter


# --- Providers ---------------------------------------------------------------------------------------------------


func _register_providers() -> void:
	if settings != null:
		registry.register_provider(&"settings", settings_vars(settings), settings)
	registry.register_provider(&"debug", ConsoleVars.new({
		&"invulnerable": {
			"get": func() -> bool: return flags.invulnerable,
			"set": func(value: bool) -> void: flags.invulnerable = value,
			"type": TYPE_BOOL, "doc": "Player takes no damage (god); session only, never saved",
		},
	}), self)
	if sim_clock != null:
		var clock: SimClockScript = sim_clock
		registry.register_provider(&"time", ConsoleVars.new({
			&"sim_time_s": {"get": func() -> float: return clock.sim_time_s, "unit": "s"},
			&"warp": {"get": func() -> float: return clock.warp},
			&"timescale": {"get": func() -> float: return Engine.time_scale},
		}), clock)


## Forwards to `ConsoleProviders.settings_vars`.
static func settings_vars(source: SettingsScript) -> ConsoleVars:
	return ConsoleProviders.settings_vars(source)
