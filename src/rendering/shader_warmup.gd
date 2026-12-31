class_name ShaderWarmup
extends Node
## Builds the scene's shader pipelines behind the loading screen (M9-T22, AC18): without it the first frames in space compile
## them as each ship, the station and the effects first come into view, a freeze of hundreds of ms on Metal, every run.
##
## Main and the front end run it once their build is done. It is a queue: every item `WarmupGather` finds in the viewport goes
## before a camera of its own (`WarmupStage`) a few at a time, with the scene's own models held back meanwhile (`WarmupHold`), and
## the next few wait until those are built. Then the HUD's kinds of 2D shape (`WarmupCanvas`) and the scene as play first sees it.
## No game time passes. A node that builds what it draws when first needed (the scaled-space bodies, the far dots, the beams, the
## bolts) builds it first through `prepare_warmup()`.
##
## With the driver's shader cache filled it takes a blink and shows nothing. On an empty one (the first launch, a new driver) it
## takes long enough to need the `ShaderPlate`: how far it is, and why the player waits. The window stays alive meanwhile, and a quit
## ends the queue after the shaders being built at that moment.
##
## Console (§6.4): provider `warmup`.

## A node with this method builds what it will draw now, for the warm-up to find.
const PREPARE_METHOD: StringName = &"prepare_warmup"
## Items drawn at a time, to start with.
const FIRST_BATCH: int = 2
## Without a first build on record (`ShaderLedger`) the player is told what is going on at once; else only past this time, ms, and
## only when a shader takes this long on average, ms, which a shader read back from the driver's cache never does.
const SILENT_MS: float = 700.0
const BUILT_MS: float = 8.0
## The scene's own first frames are drawn until this many in a row compile nothing (the variants land a frame or two after they
## are asked for), and at most this many, however slow.
const QUIET_FRAMES: int = 2
const MAX_FRAMES: int = 30
## The longest wait for the engine to start what was asked for, ms: a stuck worker must not hold the load.
const WAIT_MS: float = 20000.0
## Where the bar stands once the sky and the post effects are built, then each queue, about as long as each takes.
const SKY_DONE: float = 0.1
const QUEUE_DONE: Dictionary = {WorkerMarker.Queue.SHADERS: 0.55, WorkerMarker.Queue.VARIANTS: 0.97}

## `done`, `stopped` (the player quit), `not run` (no loading screen: a scripted start, a test), or why it was skipped
## (`headless`: nothing is drawn).
var result: String = "not run"
## Items drawn, frames drawn, how long it took (ms) and the pipelines compiled meanwhile.
var items: int = 0
var frames: int = 0
var ms: float = 0.0
var compiled: int = 0
## Whether the player was shown the `ShaderPlate`.
var told: bool = false
## Whether the player has asked to quit: `() -> bool`.
var quitting: Callable = AppQuit.asked
## What the player is shown. `Game` hands on the one it put up for the first launch.
var plate: ShaderPlate = ShaderPlate.new()
## The stretch of the plate's bar that the next `run` fills, of 0 to 1. The plate stays up until a run has filled the last of it.
var bar := Vector2(0.0, 1.0)

var _viewport: Viewport = null
var _warmed: Dictionary = {}  # item key -> true
var _hold: WarmupHold = WarmupHold.new()
var _started_us: int = 0
var _before: int = 0  # the engine's count of pipelines when this began


func _ready() -> void:
	DebugConsole.registry.register_provider(&"warmup", ConsoleVars.new({
		&"result": {"get": func() -> String: return result,
				"doc": "done; stopped (the player quit meanwhile); not run (no loading screen: a scripted start); or why it was skipped (headless)"},
		&"items": {"get": func() -> int: return items, "doc": "Distinct meshes and materials drawn"},
		&"frames": {"get": func() -> int: return frames, "doc": "Frames drawn behind the loading screen"},
		&"ms": {"get": func() -> float: return ms, "unit": "ms", "doc": "The loading screen's added time"},
		&"compiled": {"get": func() -> int: return compiled, "doc": "Pipelines compiled during the warm-up"},
		&"told": {"get": func() -> bool: return told, "doc": "The player was shown the screen that says the shaders are being built"},
		&"missed": {"get": missed, "doc": "What the viewport draws now that the warm-up did not, by node name (a gap to close)"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	plate.close()


## Draws everything in `scene`'s viewport, a few items at a time, until it is all built or the player quits. `part` names the
## scene in the `ShaderLedger`. Returns `result`.
func run(scene: Node, part: StringName) -> String:
	if RenderStatus.renderer() == RenderStatus.RENDERER_HEADLESS:
		result = "headless"
		return result
	var viewport: Viewport = scene.get_viewport()
	var world: World3D = viewport.find_world_3d() if viewport != null else null
	if world == null:
		result = "no world"
		return result
	_before = _total()
	_viewport = viewport
	_started_us = Time.get_ticks_usec()  # a readout and the pace of the queue, never gameplay time
	frames = 0
	if ShaderLedger.is_first(part):
		told = true
		plate.draw(viewport, bar.x, ShaderPlate.STARTING if bar.x <= 0.0 else ShaderPlate.status(bar.x))
	_answer_the_system()  # building the scene took a while
	_prepare(viewport)
	# The whole viewport, not only the scene: pools kept by the autoloads (the hit flashes) draw in the same world.
	var gathered: Array[Dictionary] = WarmupGather.gather(viewport, world)
	items = gathered.size()
	result = "done" if _build(gathered, world.scenario) and _draw_scene() else "stopped"
	if result == "done":
		if bar.y >= 1.0:
			plate.close()
		ShaderLedger.mark_built(part)
	else:
		if told:
			plate.say(ShaderPlate.CLOSING)  # stays up until the game has closed
			_present()
		_hold.release()  # after the last frame: their shaders are only asked for when a scene is drawn
	compiled = _total() - _before
	ms = _elapsed_ms()
	print("[warmup] %s: %d items, %d frames, %d pipelines, %.0f ms%s" % [result, items, frames, compiled, ms,
			", the player was told" if told else ""])
	return result


## The viewport's items now that the warm-up did not draw, by node name; "none" when it drew them all.
func missed() -> String:
	if _viewport == null or not is_instance_valid(_viewport):
		return "none"
	var names := PackedStringArray()
	for item: Dictionary in WarmupGather.gather(_viewport, _viewport.find_world_3d()):
		if not _warmed.has(WarmupGather.key_of(item)):
			names.append(item["source"])
	return "none" if names.is_empty() else " ".join(names)


## How many items to draw next, after `size` of them asked for `asked` shaders: about one shader per core at a time, so every core
## is busy and little is left to finish when the player quits.
static func next_batch(size: int, asked: int, cores: int) -> int:
	if asked > cores:
		return maxi(1, size / 2)
	return size * 2 if asked > cores / 2 - 1 else size * 4


# First the sky and the post effects, then the shader each item cannot be drawn without, then the variants for its lights and
# passes, which the engine asks for once it has drawn the item. False when the player quit.
func _build(gathered: Array[Dictionary], scenario: RID) -> bool:
	_hold.take(_viewport)
	var stage := WarmupStage.new()
	stage.open(_viewport, scenario)
	_present()
	var input_off: bool = _viewport.gui_disable_input
	_viewport.gui_disable_input = true  # clicks and keys made meanwhile are not for the scene behind
	_frame()
	_report(SKY_DONE)
	_run_queue(WorkerMarker.Queue.SHADERS, gathered, stage, SKY_DONE)
	_run_queue(WorkerMarker.Queue.VARIANTS, gathered, stage, QUEUE_DONE[WorkerMarker.Queue.SHADERS])
	stage.close()
	_viewport.gui_disable_input = input_off
	if _quit_asked():
		return false
	_hold.release()
	return true


# Draws the items a few at a time and waits after each few until the engine has none left waiting. `from` is where the bar stands.
func _run_queue(queue: WorkerMarker.Queue, gathered: Array[Dictionary], stage: WarmupStage, from: float) -> void:
	var shown: bool = queue == WorkerMarker.Queue.VARIANTS
	var at: int = 0
	var size: int = FIRST_BATCH
	while at < gathered.size() and not _quit_asked():
		var batch: Array[Dictionary] = gathered.slice(at, at + size)
		var before: int = _total()
		stage.enter(batch, shown)
		for lit: bool in [true, false] if shown else [false]:
			stage.light(lit)
			_frame()
		stage.clear()
		size = next_batch(size, _total() - before, OS.get_processor_count())
		at += batch.size()
		_wait_for(WorkerMarker.new(queue))
		_report(lerpf(from, QUEUE_DONE[queue], bar_share(float(at) / float(gathered.size()))))
	if shown:
		for item: Dictionary in gathered.slice(0, at):
			_warmed[WarmupGather.key_of(item)] = true


## How much of a queue's time has passed once `share` (0 to 1) of its items are built: the first of each kind take the longest,
## as the later ones reuse their shaders.
static func bar_share(share: float) -> float:
	return pow(clampf(share, 0.0, 1.0), 0.6)


# The 2D shapes, and the scene through its own camera: on an empty cache this takes the sky's and the post effects' first frame
# off play's. False when the player quit.
func _draw_scene() -> bool:
	var shapes: RID = RenderingServer.canvas_item_create()
	RenderingServer.canvas_item_set_parent(shapes, _viewport.find_world_2d().canvas)
	var kept: Array[Resource] = WarmupCanvas.fill(shapes)
	_frame()
	RenderingServer.free_rid(shapes)
	kept.clear()
	var quiet: int = 0
	var last: int = _total()
	for _drawn: int in MAX_FRAMES:
		_frame()
		var now: int = _total()
		quiet = quiet + 1 if now == last else 0
		last = now
		if quiet >= QUIET_FRAMES or _quit_asked():
			break
	_wait_for(WorkerMarker.new(WorkerMarker.Queue.VARIANTS))
	return not _quit_asked()


# Draws one frame, shown only when the plate is up: else the loading screen stays the picture on the window.
func _frame() -> void:
	RenderingServer.force_draw(plate.is_open(), 0.0)
	frames += 1
	_answer_the_system()


# Shows the plate, when it is up, without the scene: a scene's first frame takes seconds.
func _present() -> void:
	if not plate.is_open():
		return
	RenderingServer.viewport_set_disable_3d(_viewport.get_viewport_rid(), true)
	RenderingServer.force_draw(true, 0.0)
	RenderingServer.viewport_set_disable_3d(_viewport.get_viewport_rid(), _viewport.disable_3d)


# The window's events, so the system does not take the game for hung and a quit is heard.
func _answer_the_system() -> void:
	DisplayServer.process_events()
	LoadWatch.drawn()


# Waits until the engine has started everything asked for before `marker`. Not once the player quits: `AppQuit` does that wait.
func _wait_for(marker: WorkerMarker) -> void:
	var from_ms: float = _elapsed_ms()
	while not marker.passed() and not _quit_asked() and _elapsed_ms() - from_ms < WAIT_MS:
		OS.delay_msec(2)
		if plate.add_explanation():
			_present()
		_answer_the_system()


# The plate at `done` (0 to 1) when there is something to tell. The next frame shows it.
func _report(done: float) -> void:
	told = told or worth_telling(_elapsed_ms(), _total() - _before)
	if told:
		var share: float = lerpf(bar.x, bar.y, done)
		plate.draw(_viewport, share, ShaderPlate.status(share))


## Whether `asked` shaders in `elapsed_ms` is a build the player should hear about, and not a filled cache on a slow computer.
static func worth_telling(elapsed_ms: float, asked: int) -> bool:
	return elapsed_ms >= SILENT_MS and elapsed_ms >= asked * BUILT_MS


func _quit_asked() -> bool:
	return quitting.is_valid() and bool(quitting.call())


func _elapsed_ms() -> float:
	return (Time.get_ticks_usec() - _started_us) / 1000.0


# Calls `PREPARE_METHOD` on every node under `root` that has it, after the walk: one may add children.
static func _prepare(root: Node) -> void:
	var found: Array[Node] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		if node.has_method(PREPARE_METHOD):
			found.append(node)
		stack.append_array(node.get_children(true))
	for node: Node in found:
		node.call(PREPARE_METHOD)


# Every pipeline the engine was asked for since it started.
static func _total() -> int:
	var counts: Dictionary = PipelineTally.read_monitors()
	var sum: int = 0
	for source: StringName in PipelineTally.SOURCES:
		sum += int(counts[source])
	return sum
