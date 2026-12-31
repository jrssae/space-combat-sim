class_name Hud
extends CanvasLayer
## The combat HUD (architecture §15.9, D26): a green-line display drawn from the `HudFrame` that the pure `HudLayout` computes
## every frame. Layer 40, below the debug overlay (50). This node only runs it: `Main` sets `input_provider`, a Callable
## returning this frame's `HudInput`; `settings.show_hud` shows or hides it, and a cinematic hides it while it plays (`cinematic`).
## `HudPainter` does the drawing, on this layer and, in the cockpit view, on the console's `screens` (M3-T29). Console provider `hud`.

## A Callable returning a `HudInput`; unset = nothing drawn.
var input_provider: Callable = Callable()
## Called with each frame's `HudInput` after `input_provider` (M5-T05: the running mission adds its objectives, waypoint and
## result line); unset outside a mission.
var extra_input: Callable = Callable()
## Called last with each frame's `HudInput` (M5-T25): the target menu settles whose waypoint shows, the pilot's or a script's.
var final_input: Callable = Callable()
## The frame drawn last (for tests and the console).
var frame: HudFrame = HudFrame.new()
## The YOU panel's and the target box's damage wireframes, fed by `HudFeed`.
var wires: HudWires = null
## The player ship's console screens (M3-T29), or null: they get the frame while the cockpit view shows them, and go dark with the HUD.
var screens: CockpitScreens = null:
	set(value):
		screens = value
		if screens != null:
			screens.set_powered(visible)
## A cinematic is playing (M5-T08): the HUD is hidden whatever `show_hud` says, and comes back as the setting has it.
var cinematic: bool = false:
	set(value):
		cinematic = value
		_apply_visibility()

# The marks, texts and plates at full strength, and over the plates the gauges, fainter in the chase view.
var _canvas: HudCanvas = null
var _gauges: HudCanvas = null
# Smoothed over about twenty frames, us (readouts).
var _radar_plot_us: float = 0.0
var _radar_paint_us: float = 0.0


func _ready() -> void:
	layer = 40
	_canvas = _add_canvas("HudCanvas", HudPainter.Part.MARKS)
	_gauges = _add_canvas("GaugeCanvas", HudPainter.Part.GAUGES)
	wires = HudWires.new()
	wires.name = "Wires"
	add_child(wires)
	_apply_visibility()
	Settings.changed.connect(_on_setting_changed)
	DebugConsole.registry.register_provider(&"hud", ConsoleVars.new({
		&"visible": {"get": func() -> bool: return visible, "doc": "The HUD is shown (settings.show_hud, and no cinematic playing)"},
		&"lead_tof_s": {"get": func() -> Variant: return frame.lead_tof_s if frame.lead_visible else null, "unit": "s",
				"doc": "Time of flight to the lead point, while the lead reticle shows"},
		&"lead_on_screen": {"get": func() -> bool: return frame.lead_visible, "doc": "The lead reticle is on screen"},
		&"prograde_on_screen": {"get": func() -> bool: return frame.velocity_visible and not frame.retrograde,
				"doc": "The prograde marker is on screen"},
		&"target_box": {"get": func() -> Variant: return frame.target_box if frame.target_on_screen else null,
				"doc": "Screen rectangle of the target box, while the target is on screen"},
		&"radar_plot_us": {"get": func() -> int: return int(_radar_plot_us), "unit": "us", "doc": "What the radar's plot (RadarModel.plot) costs a frame, smoothed over about twenty frames; wall clock"},
		&"radar_paint_us": {"get": func() -> int: return int(_radar_paint_us), "unit": "us", "doc": "What painting the radar costs a frame (the dot buffers and draws), smoothed over about twenty frames; wall clock"},
		&"window_items": {"get": func() -> String: return ",".join(frame.items), "doc": "What the 2D layer draws this frame"},
		&"capital_marks": {"get": func() -> String: return capital_marks_text(frame),
				"doc": "Far capitals' markers (M8-T08): label, range and on screen or edge, nearest first; off unless the scenario enables them"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _process(_delta: float) -> void:
	if not visible or not input_provider.is_valid():
		return
	var input: HudInput = input_provider.call() as HudInput
	if input == null or input.viewport_size.x < 1.0 or input.viewport_size.y < 1.0:
		return
	if extra_input.is_valid():
		extra_input.call(input)
	if final_input.is_valid():
		final_input.call(input)
	frame = HudLayout.compute(input)
	_radar_plot_us = lerpf(_radar_plot_us, float(RadarModel.plot_us), 0.05)
	_gauges.modulate.a = gauge_strength(frame)
	_redraw()
	if screens != null and not frame.screens.is_empty():
		screens.show_frame(frame)


## How solid the gauges are drawn: fainter in the chase view, but not while the hull is nearly lost.
static func gauge_strength(f: HudFrame) -> float:
	return 1.0 if f.cockpit or f.hull_low else float(Settings.get_value(&"hud_chase_opacity"))


func note_radar_paint(us: int) -> void:
	_radar_paint_us = lerpf(_radar_paint_us, float(us), 0.05)


## Draws `f` now (tests set a frame directly).
func show_frame(f: HudFrame) -> void:
	frame = f
	if _canvas != null:
		_redraw()


func _redraw() -> void:
	_canvas.queue_redraw()
	_gauges.queue_redraw()


func _add_canvas(canvas_name: String, part: HudPainter.Part) -> HudCanvas:
	var canvas := HudCanvas.new()
	canvas.name = canvas_name
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.hud = self
	canvas.part = part
	add_child(canvas)
	return canvas


## The far capitals' markers of `f` as the console reads them: `LABEL 8.52 km screen; ...`, `none`, or `off`.
static func capital_marks_text(f: HudFrame) -> String:
	if not f.capital_marks_enabled:
		return "off"
	var parts: PackedStringArray = []
	for mark: Dictionary in f.capital_marks:
		parts.append("%s %.2f km %s" % [mark["label"], float(mark["range_m"]) / 1000.0, "screen" if bool(mark["on_screen"]) else "edge"])
	return "; ".join(parts) if not parts.is_empty() else "none"


## What the 2D layer drew last, in the frame's order (tests read it).
func painted_items() -> Array[StringName]:
	var drawn: Array[StringName] = _canvas.painter.painted + _gauges.painter.painted
	return frame.items.filter(func(item: StringName) -> bool: return drawn.has(item))


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"show_hud":
		_apply_visibility()


func _apply_visibility() -> void:
	visible = bool(Settings.get_value(&"show_hud")) and not cinematic
	if screens != null:
		screens.set_powered(visible)


## A control that holds a painter of the 2D layer; it paints its part of the HUD's last frame.
class HudCanvas extends Control:
	var hud: Hud = null
	var painter: HudPainter = null
	var part: HudPainter.Part = HudPainter.Part.WHOLE

	func _ready() -> void:
		painter = HudPainter.new(self)

	func _draw() -> void:
		if hud == null or painter == null:
			return
		painter.paint(hud.frame, hud.frame, part)
		if part == HudPainter.Part.GAUGES:
			hud.note_radar_paint(HudPainter.radar_paint_us)
