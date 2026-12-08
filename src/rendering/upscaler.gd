class_name Upscaler
extends Node
## Applies `settings.upscaler`, `upscale_preset`, `upscale_custom_scale` and `fsr_sharpness` to the viewport the game is drawn
## in, live (M4-T40, architecture §7.7): the 3D renders at the preset's share of the window's height and is enlarged to it; the
## HUD and text draw at the window's own size. While FSR 2.2 is on it holds the anti-aliasing mode off (FSR 2.2 anti-aliases
## and Godot turns TAA off under it anyway) and keeps the motion vectors on. A preset is a share of the window's height, so a
## resize keeps it.
##
## With `settings.adaptive_resolution` (M9-T23) it feeds each frame's wall-clock time and the viewport's GPU time (where the
## driver measures it) to an `AdaptiveScale` and renders at its scale when that is below the preset's (FSR 1.0 under native),
## so frames stay inside the display's frame time. Nothing is drawn headless, so there it stays off.
##
## Console (§6.4): `upscale [upscaler] [preset|scale]` and provider `upscale`; the adaptive state is in `state render`.

const KEYS: Array[StringName] = [&"upscaler", &"upscale_preset", &"upscale_custom_scale", &"fsr_sharpness",
		&"adaptive_resolution"]
## The group RenderStatus finds this node by.
const GROUP: StringName = &"upscaler"

## The anti-aliasing node FSR 2.2 holds.
@export var anti_aliasing: AntiAliasing

## The adaptive scale's controller; its frame tally runs whether it is on or not.
var adaptive := AdaptiveScale.new()

var _plan: Dictionary = {}
var _drawn: bool = false
var _last_frame_us: int = 0


func _ready() -> void:
	var viewport: Viewport = get_viewport()
	add_to_group(GROUP)
	# The tree may pause (a menu) while frames are still drawn.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_drawn = RenderStatus.renderer() != RenderStatus.RENDERER_HEADLESS
	if _drawn:
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	apply()
	Settings.changed.connect(_on_setting_changed)
	DebugConsole.registry.register_provider(&"upscale", ConsoleVars.new({
		&"upscaler": {"get": func() -> StringName: return StringName(Settings.get_value(&"upscaler")),
				"doc": "The upscaler setting (settings.upscaler)"},
		&"preset": {"get": func() -> StringName: return StringName(Settings.get_value(&"upscale_preset")),
				"doc": "The internal-resolution preset setting (settings.upscale_preset)"},
		&"applied": {"get": func() -> StringName: return _plan.get("upscaler", &""),
				"doc": "The upscaler in use"},
		&"applied_preset": {"get": func() -> StringName: return _plan.get("preset", &""),
				"doc": "The preset in use (native whatever the setting when the upscaler is native)"},
		&"scale": {"get": func() -> float: return snappedf(viewport.scaling_3d_scale, 0.0001),
				"doc": "The viewport's 3D scale, a share of the window's height"},
		&"mode": {"get": func() -> int: return viewport.scaling_3d_mode,
				"doc": "The viewport's scaling_3d_mode (0 bilinear, 1 FSR 1.0, 2 FSR 2.2)"},
		&"sharpness": {"get": func() -> float: return viewport.fsr_sharpness, "doc": "The viewport's fsr_sharpness"},
		&"window_lines": {"get": func() -> int: return _window_lines(), "doc": "The window's height in pixels"},
		&"internal_lines": {"get": func() -> int: return internal_lines(), "doc": "The lines the 3D renders"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"upscale",
			"Show or set the upscaler (%s) and the preset (%s) or a custom scale (%.2f to 1)" % [
				", ".join(PackedStringArray(Upscaling.UPSCALERS)), ", ".join(PackedStringArray(Upscaling.PRESETS)), Upscaling.MIN_SCALE],
			[ConsoleArg.enum_optional(&"upscaler", Upscaling.UPSCALERS), ConsoleArg.string_optional(&"preset")]), _cmd_upscale, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.disconnect(_on_setting_changed)
	if anti_aliasing != null and is_instance_valid(anti_aliasing):
		anti_aliasing.set_held(false)


## The lines the 3D renders in this window.
func internal_lines() -> int:
	return Upscaling.internal_lines(_window_lines(), get_viewport().scaling_3d_scale)


## Sets the viewport up for the settings.
func apply() -> void:
	_plan = Upscaling.plan(StringName(Settings.get_value(&"upscaler")), StringName(Settings.get_value(&"upscale_preset")),
			float(Settings.get_value(&"upscale_custom_scale")))
	adaptive.enabled = _drawn and bool(Settings.get_value(&"adaptive_resolution")) and Upscaling.adaptive_allowed(_plan)
	adaptive.configure(_target_ms(), _plan["scale"])
	Upscaling.apply(get_viewport(), _plan, float(Settings.get_value(&"fsr_sharpness")))
	if anti_aliasing != null:
		anti_aliasing.set_held(Upscaling.temporal(_plan["upscaler"]))


## `on`, `off`, or why it is held (`fsr2`, `preset`: the preset is at the floor already, `headless`).
func adaptive_state() -> String:
	if adaptive.enabled:
		return "on"
	if not bool(Settings.get_value(&"adaptive_resolution")):
		return "off"
	if not _drawn:
		return "headless"
	return "fsr2" if Upscaling.temporal(_plan.get("upscaler", &"")) else "preset"


# Frames are timed by the wall clock: `delta` is capped by the physics step limit, so a slow frame would read short.
func _process(_delta: float) -> void:
	var now: int = Time.get_ticks_usec()  # profiling readout only, never gameplay time
	if _last_frame_us > 0 and _drawn and adaptive.sample((now - _last_frame_us) / 1000.0,
			RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())):
		Upscaling.apply(get_viewport(), Upscaling.adaptive_plan(_plan, adaptive.scale), float(Settings.get_value(&"fsr_sharpness")))
	_last_frame_us = now


# The display's frame time, the window's screen's refresh rate (60 Hz when unknown) capped at 60 Hz (AdaptiveScale).
func _target_ms() -> float:
	var refresh: float = DisplayServer.screen_get_refresh_rate(DisplayServer.window_get_current_screen()) if _drawn else -1.0
	return AdaptiveScale.target_ms_for(refresh, Engine.max_fps)


func _window_lines() -> int:
	return roundi(get_viewport().get_visible_rect().size.y)


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if KEYS.has(key):
		apply()


func _cmd_upscale(args: Dictionary) -> ConsoleResult:
	var upscaler: Variant = args[&"upscaler"]
	var preset: Variant = args[&"preset"]
	if upscaler == null:
		return ConsoleResult.line(_describe())
	var custom: float = -1.0
	if preset != null:
		var text: String = String(preset)
		if text.is_valid_float():
			custom = text.to_float()
			if custom < Upscaling.MIN_SCALE or custom > 1.0:
				return ConsoleResult.failure("a custom scale is %.2f to 1, got %s" % [Upscaling.MIN_SCALE, text])
		elif not Upscaling.PRESETS.has(StringName(text)):
			return ConsoleResult.failure("unknown preset '%s' (%s, or a scale)" % [text, ", ".join(PackedStringArray(Upscaling.PRESETS))])
	if custom > 0.0:
		Settings.set_value(&"upscale_custom_scale", custom)
		Settings.set_value(&"upscale_preset", Upscaling.CUSTOM)
	elif preset != null:
		Settings.set_value(&"upscale_preset", StringName(preset))
	if Settings.set_value(&"upscaler", StringName(upscaler)) != OK:
		return ConsoleResult.failure(Settings.get_last_error())
	return ConsoleResult.line(_describe())


func _describe() -> String:
	return "upscaler = %s, preset = %s (applied: %s at %s, scale %.4f, %d of %d lines, sharpness %.2f)" % [
			Settings.get_value(&"upscaler"), Settings.get_value(&"upscale_preset"), _plan.get("upscaler", &""),
			_plan.get("preset", &""), get_viewport().scaling_3d_scale, internal_lines(), _window_lines(), get_viewport().fsr_sharpness]
