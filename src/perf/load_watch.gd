extends Node
## LoadWatch autoload (M9-T31, AC24): times the two loads a player waits through, the app's start up to the first scene that is
## ready (the menu, or space for a scripted run) and Play up to the first frame in flight, with the longest stall of the main
## thread in each, and writes them to the log. A scene that finishes loading over several frames says so with
## `loading_done() -> bool`; one without it is ready when it enters the tree.
##
## Console (§6.4): provider `load`.

const GameScript := preload("res://src/autoload/game.gd")

var timeline: LoadTimeline = LoadTimeline.new()

var _game: GameScript = null
var _was_loading: bool = false
var _ready_frames: int = 0  # frames the current scene has been ready for
var _ready_scene: Node = null
var _beacon_path: String = ""
var _beacon_info: String = ""
var _beacon_next_ms: float = 0.0


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	process_priority = -1000  # first in the frame, so the gap measured is the whole of the last one
	_game = get_node_or_null(^"/root/Game") as GameScript
	timeline.begin(&"start", 0.0)
	DebugConsole.registry.register_provider(&"load", ConsoleVars.new({
		&"start_ms": {"get": func() -> float: return timeline.ms(&"start"), "unit": "ms",
				"doc": "From the app's start to the menu (or space, for a scripted run) on screen; -1 before"},
		&"start_stall_ms": {"get": func() -> float: return timeline.stall_ms(&"start"), "unit": "ms",
				"doc": "The longest the main thread went without a frame meanwhile (over 2000 ms: a beach ball on macOS)"},
		&"play_ms": {"get": func() -> float: return timeline.ms(&"play"), "unit": "ms",
				"doc": "The last load from Play to the first frame in flight; -1 before"},
		&"play_stall_ms": {"get": func() -> float: return timeline.stall_ms(&"play"), "unit": "ms",
				"doc": "The longest the main thread went without a frame in that load"},
		&"beach_balls": {"get": func() -> int: return timeline.beach_balls,
				"doc": "Gaps between frames of 2 s or more since the start, at any time"},
	}), self)
	_write_frame_beacon()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


## A render script's watchdog (scripts/render_watch.sh) names a file in SCS_FRAME_BEACON. Once the GPU has really drawn a frame
## this writes the display, renderer and adapter plus the frame count, and again every second the main loop runs, so a window that
## never draws (hidden, or stalled on vsync) shows from outside as a file that never appears or stops changing: this process sleeps
## through that stall and cannot report it itself.
func _write_frame_beacon() -> void:
	_beacon_path = OS.get_environment("SCS_FRAME_BEACON")
	if _beacon_path.is_empty():
		return
	await RenderingServer.frame_post_draw
	_beacon_info = "display=%s renderer=%s adapter=%s" % [DisplayServer.get_name(),
			RenderingServer.get_current_rendering_method(), RenderingServer.get_video_adapter_name()]
	_beat()


func _beat() -> void:
	var beacon: FileAccess = FileAccess.open(_beacon_path, FileAccess.WRITE)
	if beacon == null:
		return
	beacon.store_line("%s frames=%d" % [_beacon_info, Engine.get_frames_drawn()])
	beacon.close()


## A frame drawn from inside a load (the shader warm-up), which the main loop's own frames do not show.
func drawn() -> void:
	timeline.frame(Time.get_ticks_usec() / 1000.0)


# Wall-clock time, a profiling readout only, never gameplay time.
func _process(_delta: float) -> void:
	var now_ms: float = Time.get_ticks_usec() / 1000.0
	timeline.frame(now_ms)
	if not _beacon_info.is_empty() and now_ms >= _beacon_next_ms:
		_beacon_next_ms = now_ms + 1000.0
		_beat()
	var loading: bool = _game != null and _game.flow.state == GameFlow.State.LOADING
	if loading and not _was_loading:
		timeline.begin(&"play", now_ms)
	_was_loading = loading
	if loading or not _scene_ready():
		return
	# The frame after the first one the scene was ready in: that one has been drawn.
	if _ready_frames < 2:
		return
	for wait: StringName in [&"start", &"play"]:
		if timeline.is_open(wait):
			print("[load] %s" % LoadTimeline.describe(wait, timeline.finish(wait, now_ms)))


func _scene_ready() -> bool:
	var scene: Node = get_tree().current_scene
	if scene == null or scene is Boot or (scene.has_method(&"loading_done") and not bool(scene.call(&"loading_done"))):
		_ready_scene = null
		_ready_frames = 0
		return false
	if scene != _ready_scene:
		_ready_scene = scene
		_ready_frames = 0
	_ready_frames += 1
	return true
