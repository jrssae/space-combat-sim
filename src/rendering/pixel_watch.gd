class_name PixelWatch
extends Node
## Names the render pass that first draws a broken pixel: one that is no number (NaN) or infinite, which the glow turns into a round
## white flash with a black middle, or one far brighter than anything in the scene. The console's `pixelwatch on` puts a `PixelWatchEffect` after
## each pass of the frame, `pixelwatch` alone says what was found so far. A child of `PostEffects`; it costs nothing until it is switched on.

## The passes watched, in the order they are drawn: name, callback, and whether the watch goes before the game's own effects there.
const STAGES: Array[Array] = [
	[&"opaque", CompositorEffect.EFFECT_CALLBACK_TYPE_POST_OPAQUE, true],
	[&"sky", CompositorEffect.EFFECT_CALLBACK_TYPE_POST_SKY, true],
	[&"before_guard", CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT, true],
	[&"after_guard", CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT, false],
	[&"transparent", CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT, true],
	[&"post", CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT, false],
]
## A pixel brighter than this is told of too: the star itself is under it.
const BRIGHT: float = 1000.0
## How many findings are kept for the report.
const KEPT: int = 400

## Every frame's finding of every pass, clean or not (a probe listens).
signal looked(finding: Dictionary)

var environment: WorldEnvironment = null
var limit: float = BRIGHT

var _effects: Array[PixelWatchEffect] = []
var _findings: Array[Dictionary] = []
var _frames: int = 0
var _brightest: Dictionary = {}  # by pass


func _init(p_environment: WorldEnvironment = null) -> void:
	name = "PixelWatch"
	environment = p_environment


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"pixelwatch",
			"Look for broken pixels (white flashes with a black middle) after every render pass: on, off, or what was found so far",
			[ConsoleArg.bool_optional(&"state")]), _cmd_watch, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	stop()


func running() -> bool:
	return not _effects.is_empty()


## Starts watching, with nothing found yet.
func start() -> void:
	stop()
	_findings.clear()
	_brightest.clear()
	_frames = 0
	var all: Array[CompositorEffect] = environment.compositor.compositor_effects
	var first: Array[CompositorEffect] = []
	for stage: Array in STAGES:
		var effect := PixelWatchEffect.new(stage[0], stage[1])
		effect.limit = limit
		effect.on_found = _on_found
		_effects.append(effect)
		if stage[2]:
			first.append(effect)
		else:
			all.append(effect)
	first.append_array(all)
	environment.compositor.compositor_effects = first


## Takes the watch out of the frame; what it found stays.
func stop() -> void:
	if _effects.is_empty():
		return
	if is_instance_valid(environment):  # at the end of a scene it may be gone first
		var all: Array[CompositorEffect] = []
		for effect: CompositorEffect in environment.compositor.compositor_effects:
			if not effect is PixelWatchEffect:
				all.append(effect)
		environment.compositor.compositor_effects = all
	for effect: PixelWatchEffect in _effects:
		effect.on_found = Callable()
	_effects.clear()


func _on_found(finding: Dictionary) -> void:
	var stage: StringName = finding["stage"]
	_brightest[stage] = maxf(_brightest.get(stage, 0.0), finding["brightest"])
	_frames += 1 if stage == STAGES[0][0] else 0
	if finding["broken"] > 0 or finding["bright"] > 0:
		_findings.append(finding)
		if _findings.size() > KEPT:
			_findings.pop_front()
	looked.emit(finding)


## What was found: a line a pass, then the first finding of each pass that had any.
func report() -> PackedStringArray:
	var viewport: Viewport = get_viewport()
	var out := PackedStringArray(["%s, %d frames looked at, anti-aliasing %s, 3D scale %.2f" % ["watching" if running() else "not watching", _frames,
			AntiAliasingMode.read(viewport), viewport.scaling_3d_scale]])
	for stage: Array in STAGES:
		var own: Array[Dictionary] = _findings.filter(func(f: Dictionary) -> bool: return f["stage"] == stage[0])
		var broken: int = own.filter(func(f: Dictionary) -> bool: return f["broken"] > 0).size()
		out.append("%s: %d frames with a broken pixel, %d with one over %.0f, brightest %.1f" % [stage[0], broken, own.size() - broken, limit,
				_brightest.get(stage[0], 0.0)])
		if not own.is_empty():
			out.append("  first: %s" % line_of(own[0]))
	return out


## One finding as a line: the frame and its first pixels' places in the 3D picture.
static func line_of(finding: Dictionary) -> String:
	var pixels := PackedStringArray()
	for pixel: Dictionary in (finding["pixels"] as Array).slice(0, 4):
		var at: Vector2i = pixel["at"]
		pixels.append("%s at %d, %d" % [pixel["kind"], at.x, at.y])
	return "frame %d, %d broken, %d too bright, of %s: %s" % [finding["frame"], finding["broken"], finding["bright"], finding["size"], "; ".join(pixels)]


func _cmd_watch(args: Dictionary) -> ConsoleResult:
	if args[&"state"] != null:
		if environment == null or environment.compositor == null or RenderingServer.get_rendering_device() == null:
			return ConsoleResult.failure("no renderer to watch")
		if args[&"state"]:
			start()
		else:
			stop()
	return ConsoleResult.success(report())
