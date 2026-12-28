extends Node
## AppQuit autoload: the one way out of the game, for the menus' Quit, the console's `quit`, the window's close button and Cmd+Q.
##
## Godot 4.8 can hang for good when it shuts down while shaders still wait to be compiled in the background
## (https://github.com/godotengine/godot/issues/126038), as they do on a first launch. So a quit first stops all drawing, which
## stops new shaders being asked for, then waits until none is left waiting, and only then shuts the engine down. A shader already
## being compiled is finished, never cut off. Both steps have a limit, and past it the process simply ends: settings and the career
## are saved when they change, so nothing is lost. Asking again while it waits ends it at once.
##
## Without a display nothing is drawn or compiled, and the quit is Godot's own.
##
## Console (§6.4): provider `app_quit`.

const PROCESS_EXIT: StringName = &"ScsProcessExit"
## The longest wait for the waiting shaders, and then for the engine's own shutdown, s.
const SHADERS_LIMIT_S: float = 4.0
const ENGINE_LIMIT_S: float = 8.0
## A pause between two looks at the queues, ms: nothing is drawn meanwhile, so nothing else slows the loop down.
const LOOK_EVERY_MS: int = 4

# What the tests replace: how the drawing stops, how the tree quits, how the process ends, how the engine's queues are watched, and
# the clock.
var stop_drawing: Callable = _stop_drawing
var quit_tree: Callable = func(code: int) -> void: get_tree().quit(code)
## `(code, after_s)`: after 0 s it does not return.
var end_process: Callable = _end_process
var make_marker: Callable = func(queue: WorkerMarker.Queue) -> WorkerMarker: return WorkerMarker.new(queue)
var clock_ms: Callable = Time.get_ticks_msec
var headless: bool = DisplayServer.get_name() == "headless"

var _asked: bool = false
var _code: int = 0
var _asked_at_ms: int = 0
var _markers: Array[RefCounted] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	get_tree().auto_accept_quit = false  # the close button and Cmd+Q come here instead
	DebugConsole.registry.register_provider(&"app_quit", ConsoleVars.new({
		&"asked": {"get": asked, "doc": "The game is on its way out: waiting for the shaders being compiled"},
		&"waited_ms": {"get": waited_ms, "unit": "ms", "doc": "How long it has waited; 0 before it was asked"},
		&"limit_s": {"get": func() -> float: return SHADERS_LIMIT_S, "unit": "s", "doc": "The longest it waits before it ends the process"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		request()


## Whether the player has asked to leave. A long build behind a loading screen looks here and stops.
func asked() -> bool:
	return _asked


func waited_ms() -> int:
	return int(clock_ms.call()) - _asked_at_ms if _asked else 0


## Leaves the game with the exit code `code`.
func request(code: int = 0) -> void:
	Settings.flush()
	if headless:
		quit_tree.call(code)
		return
	if _asked:
		end_process.call(_code, 0.0)
		return
	_asked = true
	_code = code
	_asked_at_ms = int(clock_ms.call())
	stop_drawing.call()
	set_process(true)


func _process(_delta: float) -> void:
	if _markers.is_empty():
		_markers = [make_marker.call(WorkerMarker.Queue.SHADERS), make_marker.call(WorkerMarker.Queue.VARIANTS)]
	# Both are asked every time: a marker lets go of its task when it is found passed.
	var waiting: int = 0
	for marker: RefCounted in _markers:
		waiting += 0 if bool(marker.call(&"passed")) else 1
	if waiting == 0:
		set_process(false)
		print("[quit] %d ms for the shaders being compiled" % waited_ms())
		end_process.call(_code, ENGINE_LIMIT_S)
		quit_tree.call(_code)
	elif waited_ms() > SHADERS_LIMIT_S * 1000.0:
		set_process(false)
		print("[quit] shaders still waiting after %d ms; ending the process" % waited_ms())
		end_process.call(_code, 0.0)
	else:
		OS.delay_msec(LOOK_EVERY_MS)


# The window keeps its last picture. The engine still draws a frame now and then to take in new resources, so no view may show a
# scene either: that is what asks for shaders.
func _stop_drawing() -> void:
	RenderingServer.render_loop_enabled = false
	var root: Window = get_tree().root
	root.disable_3d = true
	for view: Node in root.find_children("*", "SubViewport", true, false):
		(view as SubViewport).disable_3d = true


func _end_process(code: int, after_s: float) -> void:
	var native: Object = NativeLib.instantiate(PROCESS_EXIT)
	if native == null:
		quit_tree.call(code)  # the game refuses to run without the library; the engine's own quit is what is left
		return
	if after_s > 0.0:
		native.call(&"exit_after", after_s, code)
	else:
		native.call(&"exit_now", code)
