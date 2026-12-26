class_name AntiAliasing
extends Node
## Applies `settings.anti_aliasing` to the viewport the game is drawn in, live (M4-T38, architecture §7.6). Under TAA it
## also turns on what reprojection needs: the sky's motion vectors (`SkyVelocityEffect`) and bolts that write their own
## (`BoltMesh.set_motion_vectors`); any other mode turns them off, so they cost nothing. While FSR 2.2 is on (`Upscaler`, M4-T40)
## the mode is held off, since FSR 2.2 is its own temporal anti-aliasing, the motion vectors stay on, and the mode comes back
## when FSR 2.2 goes.
##
## It also switches the guard against sparkles on distant hulls (`SparkleGuardEffect`, `settings.sparkle_guard`), in every mode.
##
## Console (§6.4): `aa [mode]`, `sparkleguard [on|off]` and provider `aa`.

## The environment whose Compositor holds the two effects.
@export var world_environment: WorldEnvironment

var _sky: SkyVelocityEffect
var _guard: SparkleGuardEffect
var _mode: StringName = AntiAliasingMode.OFF
var _held: bool = false


func _ready() -> void:
	_find_effects()
	apply_mode(StringName(Settings.get_value(&"anti_aliasing")))
	Settings.changed.connect(_on_setting_changed)
	var viewport: Viewport = get_viewport()
	DebugConsole.registry.register_provider(&"aa", ConsoleVars.new({
		&"mode": {"get": func() -> StringName: return _mode, "doc": "The anti-aliasing mode applied (settings.anti_aliasing)"},
		&"viewport": {"get": func() -> StringName: return AntiAliasingMode.read(viewport),
				"doc": "The mode the viewport's own switches say, custom if something else changed them"},
		&"held": {"get": func() -> bool: return _held,
				"doc": "The mode is held off because FSR 2.2 does its own anti-aliasing (settings.upscaler, M4-T40)"},
		&"sky_vectors": {"get": func() -> bool: return _sky != null and _sky.enabled,
				"doc": "The sky's motion vectors are written (on under TAA)"},
		&"sparkle_guard": {"get": func() -> bool: return _guard != null and _guard.enabled,
				"doc": "Distant hulls are kept from sparkling (settings.sparkle_guard)"},
		&"bolts_opaque": {"get": func() -> bool: return BoltMesh.motion_vectors(),
				"doc": "Bolts draw opaque and write their motion (on under TAA)"},
		&"bolts_collapsed": {"get": func() -> int: return BoltMesh.collapsed_last_frame,
				"doc": "Bolts drawn collapsed last frame because they were new to their draw slot (under TAA)"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"aa",
			"Show or set the anti-aliasing mode (%s)" % ", ".join(PackedStringArray(AntiAliasingMode.MODES)),
			[ConsoleArg.enum_optional(&"mode", AntiAliasingMode.MODES)]), _cmd_aa, self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"sparkleguard",
			"Toggle or set the guard against sparkles on distant hulls", [ConsoleArg.bool_optional(&"state")]), _cmd_guard, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	BoltMesh.set_motion_vectors(false)  # the bolt materials are shared resources: leave them as approved
	if Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.disconnect(_on_setting_changed)


func sky_effect() -> SkyVelocityEffect:
	return _sky


func guard_effect() -> SparkleGuardEffect:
	return _guard


## Whether the mode is held off for a temporal upscaler.
func held() -> bool:
	return _held


## Holds the mode off while a temporal upscaler (FSR 2.2) anti-aliases instead, and gives it back after.
func set_held(on: bool) -> void:
	if on != _held:
		_held = on
		if is_inside_tree():
			apply_mode(_mode)


## Sets the viewport and the motion-vector switches up for `mode`.
func apply_mode(mode: StringName) -> void:
	_mode = mode if AntiAliasingMode.MODES.has(mode) else AntiAliasingMode.OFF
	AntiAliasingMode.apply(get_viewport(), AntiAliasingMode.OFF if _held else _mode)
	var vectors: bool = _held or AntiAliasingMode.wants_motion_vectors(_mode)
	if _sky != null:
		_sky.enabled = vectors
	if _guard != null:
		_guard.enabled = bool(Settings.get_value(&"sparkle_guard"))
		_guard.set_msaa(not _held and AntiAliasingMode.msaa(_mode) != Viewport.MSAA_DISABLED)
	BoltMesh.set_motion_vectors(vectors)


func _find_effects() -> void:
	var compositor: Compositor = world_environment.compositor if world_environment != null else null
	for effect: CompositorEffect in compositor.compositor_effects if compositor != null else []:
		if effect is SkyVelocityEffect and _sky == null:
			_sky = effect as SkyVelocityEffect
		elif effect is SparkleGuardEffect and _guard == null:
			_guard = effect as SparkleGuardEffect


func _on_setting_changed(key: StringName, value: Variant) -> void:
	if key == &"anti_aliasing":
		apply_mode(StringName(value))
	elif key == &"sparkle_guard":
		apply_mode(_mode)


func _cmd_aa(args: Dictionary) -> ConsoleResult:
	var mode: Variant = args[&"mode"]
	if mode == null:
		return ConsoleResult.line("anti_aliasing = %s%s (%s)" % [_mode, _held_note(), ", ".join(PackedStringArray(AntiAliasingMode.MODES))])
	if Settings.set_value(&"anti_aliasing", StringName(mode)) != OK:
		return ConsoleResult.failure(Settings.get_last_error())
	return ConsoleResult.line("anti_aliasing = %s%s" % [_mode, _held_note()])


func _cmd_guard(args: Dictionary) -> ConsoleResult:
	return DebugConsole.registry.toggle("settings.sparkle_guard", args[&"state"])


func _held_note() -> String:
	return ", held off while FSR 2.2 anti-aliases" if _held else ""
