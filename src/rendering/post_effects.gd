class_name PostEffects
extends Node
## Switches and feeds the two screen effects on the WorldEnvironment's Compositor (architecture §7.5): the lens flare from the
## vendored add-on (`addons/lens_effects/`, untouched) and our `MotionBlurEffect`. The add-on expects its own script on the
## WorldEnvironment to tell it where the star is; this node does that job instead, so the add-on stays as vendored.
##
## `settings.lens_flare`, `settings.motion_blur` and `settings.motion_blur_strength` apply live. A disabled effect does no work
## (and the blur then asks the renderer for no motion vectors). A rebase and a camera cut blank the blur for the frames around
## them (`MotionBlurGate`).
##
## A jump flash gets a flare too (M7-T23): the brightest one showing (`FlashFlare`) drives a second pass of the same effect, added
## the first time a flash needs it and off whenever none does.
##
## Console (§6.4): provider `post` and commands `flare [on|off]`, `blur [on|off]`.

## The environment whose Compositor holds the effects.
@export var world_environment: WorldEnvironment
## The key star: the flare follows its direction.
@export var sun: DirectionalLight3D

## How bright the flare's tint is, the add-on's own default level.
const FLARE_LEVEL: float = 0.39

var _flare: LensFlareEffect
var _flash_flare: LensFlareEffect
var _flash_weight: float = 0.0
var _blur: MotionBlurEffect
var _gate: MotionBlurGate = MotionBlurGate.new()
var _world: WorldFrame
var _sun_uv: Vector2 = Vector2(0.5, 0.5)
var _sun_facing: float = 1.0
var _star_color: Color = Color.WHITE
var _flare_strength: float = 1.0
var _edge_weight: float = 1.0  # the flare's share for where the star sits against the picture's edge (M8-T29)


func _init() -> void:
	# After the cameras have moved and the key star has turned to the sun this frame, so the flare's core sits on the drawn
	# disc even while the view turns (M7-T72).
	process_priority = ScaledSpace.LATE_PRIORITY + 2


func _ready() -> void:
	_find_effects()
	add_child(PixelWatch.new(world_environment))
	apply_settings()
	Settings.changed.connect(_on_setting_changed)
	DebugConsole.registry.register_provider(&"post", ConsoleVars.new({
		&"flare": {"get": func() -> bool: return _flare != null and _flare.enabled,
				"doc": "The lens flare effect is on (settings.lens_flare)"},
		&"blur": {"get": func() -> bool: return _blur != null and _blur.enabled,
				"doc": "The motion blur effect is on (settings.motion_blur)"},
		&"blur_strength": {"get": func() -> float: return _blur.strength if _blur != null else 0.0,
				"doc": "Strength the blur was last given: 0 while the frames of a rebase or a camera cut are blanked"},
		&"blur_skipping": {"get": _gate.skipping, "doc": "Frames the blur is still blanked after a rebase or a camera cut"},
		&"sun_uv": {"get": func() -> Vector2: return _sun_uv, "doc": "Where the star is in the picture, 0-1 (y down)"},
		&"sun_facing": {"get": func() -> float: return _sun_facing, "doc": "1 looking at the star, -1 looking away"},
		&"flash_flare": {"get": func() -> float: return _flash_weight,
				"doc": "Strength of the jump flash's lens flare now (the brightest flash in view; 0 with none)"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"flare",
			"Toggle or set the star's lens flare", [ConsoleArg.bool_optional(&"state")]), _cmd_flare, self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"blur",
			"Toggle or set motion blur on fast turns", [ConsoleArg.bool_optional(&"state")]), _cmd_blur, self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if Settings.changed.is_connected(_on_setting_changed):
		Settings.changed.disconnect(_on_setting_changed)
	if _world != null and _world.rebased.is_connected(_on_rebased):
		_world.rebased.disconnect(_on_rebased)
	_remove_flash_flare()


func _process(delta: float) -> void:
	_update_blur(delta)
	_update_flare()
	_update_flash_flare()


## Blanks the blur around the rebases of `world`.
func watch_world(world: WorldFrame) -> void:
	if _world != null and _world.rebased.is_connected(_on_rebased):
		_world.rebased.disconnect(_on_rebased)
	_world = world
	if _world != null:
		_world.rebased.connect(_on_rebased)


## The drawn view jumped (`CameraRig.view_cut`): no blur on the frame about to be drawn, nor on the next.
func note_cut() -> void:
	_gate.note_cut()
	if _blur != null:
		_blur.strength = 0.0  # a cut made after this node's `_process` is drawn this frame too


## Tints the flare to the star. `color` is linear, as the picture the flare is added to.
func set_star_color(color: Color) -> void:
	_star_color = color
	_apply_flare_color()


## Scales the flare from 0 to 1 (a planet covering the star dims it, M6-T12).
func set_flare_strength(strength: float) -> void:
	_flare_strength = clampf(strength, 0.0, 1.0)
	_apply_flare_color()


func flare_strength() -> float:
	return _flare_strength


func _apply_flare_color() -> void:
	if _flare != null:
		var level: float = FLARE_LEVEL * _flare_strength * _edge_weight
		_flare.sun_color = Color(_star_color.r * level, _star_color.g * level, _star_color.b * level)


func flare_effect() -> LensFlareEffect:
	return _flare


## The jump flashes' flare pass; null until a flash first needed it.
func flash_flare_effect() -> LensFlareEffect:
	return _flash_flare


func blur_effect() -> MotionBlurEffect:
	return _blur


func blur_gate() -> MotionBlurGate:
	return _gate


## Pushes the three settings into the effects; a flare whose shader failed stays off.
func apply_settings() -> void:
	if _flare != null:
		var usable: bool = not (_flare is SceneLensFlareEffect) or (_flare as SceneLensFlareEffect).usable
		_flare.enabled = usable and bool(Settings.get_value(&"lens_flare"))
	if _blur != null:
		_blur.enabled = bool(Settings.get_value(&"motion_blur"))
		_blur.strength = float(Settings.get_value(&"motion_blur_strength"))


func _find_effects() -> void:
	_flare = null
	_blur = null
	var compositor: Compositor = world_environment.compositor if world_environment != null else null
	if compositor == null:
		return
	for effect: CompositorEffect in compositor.compositor_effects:
		if effect is LensFlareEffect and _flare == null:
			_flare = effect as LensFlareEffect
		elif effect is MotionBlurEffect and _blur == null:
			_blur = effect as MotionBlurEffect


## Tells the flare where the star is, so it follows the star and fades looking away from it.
func _update_flare() -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	if _flare == null or not _flare.enabled or sun == null or camera == null:
		return
	var to_sun: Vector3 = sun.global_basis.z
	_sun_uv = LensFlareAim.sun_uv(camera, to_sun)
	_sun_facing = LensFlareAim.facing(-camera.global_basis.z, to_sun)
	_flare.sun_position = _sun_uv
	_flare.sun_dir_sign = _sun_facing
	# Off the picture the flare fades out instead of drawing its ghosts with no star (M8-T29).
	var weight: float = LensFlareAim.screen_weight(_sun_uv) if _sun_facing > 0.0 else 0.0
	if not is_equal_approx(weight, _edge_weight):
		_edge_weight = weight
		_apply_flare_color()


## Gives the brightest jump flash in view its lens flare, and switches the pass off when there is none.
func _update_flash_flare() -> void:
	var flash: Array = FlashFlare.brightest()
	var camera: Camera3D = get_viewport().get_camera_3d()
	var weight: float = float(flash[0])
	var at: Vector3 = flash[1]
	var shown: bool = _flare != null and _flare.enabled and camera != null and weight >= FlashFlare.MIN_WEIGHT \
			and not camera.is_position_behind(at)
	_flash_weight = weight if shown else 0.0
	if not shown:
		if _flash_flare != null:
			_flash_flare.enabled = false
		return
	if _flash_flare == null:
		_flash_flare = _add_flash_flare()
	var colour: Color = flash[2]
	_flash_flare.sun_position = camera.unproject_position(at) / camera.get_viewport().get_visible_rect().size
	_flash_flare.sun_dir_sign = 1.0
	_flash_flare.sun_color = Color(colour.r * weight, colour.g * weight, colour.b * weight)
	_flash_flare.enabled = true


# A second pass of the star's flare with its settings, last on the Compositor.
func _add_flash_flare() -> LensFlareEffect:
	var effect := _flare.duplicate() as LensFlareEffect
	var effects: Array[CompositorEffect] = world_environment.compositor.compositor_effects
	effects.append(effect)
	world_environment.compositor.compositor_effects = effects
	return effect


# The Compositor is the scene's shared resource, so the next environment would inherit this pass (and draw it stuck on).
func _remove_flash_flare() -> void:
	if _flash_flare == null:
		return
	var compositor: Compositor = world_environment.compositor if is_instance_valid(world_environment) else null
	if compositor != null:
		var effects: Array[CompositorEffect] = compositor.compositor_effects
		effects.erase(_flash_flare)
		compositor.compositor_effects = effects
	_flash_flare = null


## The gate ages every frame, blur on or off, so the blank frames of a rebase or a cut never outlast it.
func _update_blur(delta: float) -> void:
	if _blur == null:
		return
	var camera: Camera3D = get_viewport().get_camera_3d()
	if camera != null:
		_gate.see_view(camera.get_instance_id(), camera.global_position, delta)
	var wanted: float = float(Settings.get_value(&"motion_blur_strength")) if _blur.enabled else 0.0
	_blur.strength = _gate.take(wanted)


func _on_rebased(_offset: Vector3) -> void:
	_gate.note_rebase()


func _on_setting_changed(key: StringName, _value: Variant) -> void:
	if key == &"lens_flare" or key == &"motion_blur" or key == &"motion_blur_strength":
		apply_settings()


func _cmd_flare(args: Dictionary) -> ConsoleResult:
	return DebugConsole.registry.toggle("settings.lens_flare", args[&"state"])


func _cmd_blur(args: Dictionary) -> ConsoleResult:
	return DebugConsole.registry.toggle("settings.motion_blur", args[&"state"])
