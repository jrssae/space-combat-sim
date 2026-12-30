class_name MenuViews
extends Node3D
## What stands behind the main menu: one `MenuView` at a time, the Cobra hall or the flyby after the fourth season's titles
## (`MenuViewPick.IDS`). `Game` draws the view at launch; without its assets the front end keeps its drifting sky.
##
## Console (§6.4): `backdrop [time_s]` puts the camera that far into its way, `menuview [id]` says which view is shown or changes
## to another; provider `backdrop`.

## The view changed or its camera cut to another place: the picture before has nothing to do with the next one.
signal cut
## The console asked for the view `id`, which the menu keeps from now on.
signal chosen(id: StringName)

## The shade behind the menu's column (`MenuView.shade`) is full to the first of these shares of the window's width and gone at
## the second; the band behind the line at the window's bottom likewise, in shares of its height from the bottom.
const SHADE_WIDTH := Vector2(0.3, 0.62)
const BAND_HEIGHT := Vector2(0.14, 0.27)

## Where the generated assets are read from (tests point it elsewhere).
var asset_root: String = ShipSpec.ASSET_ROOT
var environment: SpaceEnvironment = null

var _id: StringName = &""
var _view: MenuView = null
var _shade: Control = null


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"backdrop",
			"Put the menu's camera this far into its way through the view behind the menu",
			[ConsoleArg.float_optional(&"time_s", 0.0, 0.0, 100000.0)]), _cmd_backdrop, self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"menuview",
			"Show the main menu's other view until the game quits; with no id, say which one is shown",
			[ConsoleArg.enum_optional(&"id", MenuViewPick.IDS)]), _cmd_menuview, self)
	DebugConsole.registry.register_provider(&"backdrop", ConsoleVars.new({
		&"view": {"get": func() -> String: return String(_id), "doc": "The view behind the menu: hall (the Cobra hall) or season4 (the station flyby)"},
		&"views": {"get": func() -> String: return ", ".join(PackedStringArray(MenuViewPick.IDS)), "doc": "The views a launch draws from"},
		&"loaded": {"get": is_loaded, "doc": "The view is built (else the drifting sky)"},
		&"fighters": {"get": func() -> int: return _view.fighters().size() if _view != null else 0, "doc": "Starfuries hung in the hall"},
		&"lights": {"get": func() -> int: return _view.emitters().size() if _view != null else 0, "doc": "Lamps entered into the light rig"},
		&"time_s": {"get": func() -> float: return snappedf(_view.time_s(), 0.01) if _view != null else 0.0, "unit": "s",
				"doc": "How far into the camera's way"},
		&"loop_s": {"get": func() -> float: return snappedf(_view.period(), 0.01) if _view != null else 0.0, "unit": "s",
				"doc": "One time through the camera's way"},
		&"leg": {"get": func() -> String: return _view.leg_name() if _view != null else "",
				"doc": "The part of the way: catwalk, pan down, floor or pan up in the hall; reactor, spine, flank or bow on the flyby"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _view != null:
		_view.release()


## Builds the view `id` in place of the one shown; false when it cannot be built, and then nothing is shown.
func show_view(id: StringName) -> bool:
	if _view != null:
		_view.release()
		_view.queue_free()
		remove_child(_view)
		_view = null
	_put_shade(0.0)
	_id = id
	var made: MenuView = make(id)
	made.name = "View"
	made.asset_root = asset_root
	made.environment = environment
	add_child(made)
	cut.emit()
	if not made.load_view():
		made.queue_free()
		remove_child(made)
		return false
	_view = made
	_put_shade(made.shade())
	return true


## A new, unbuilt view of kind `id`.
static func make(id: StringName) -> MenuView:
	match id:
		MenuViewPick.SEASON_4:
			return StationFlyby.new()
	return HangarBackdrop.new()


## The view shown, or null.
func view() -> MenuView:
	return _view


func id() -> StringName:
	return _id


func is_loaded() -> bool:
	return _view != null


## Moves the shown view on by `delta` seconds and puts `camera` where it says.
func drive(camera: Camera3D, delta: float) -> void:
	var before: int = _view.shot()
	camera.transform = _view.advance(delta)
	camera.fov = _view.fov_deg()
	if _view.shot() != before:
		cut.emit()


# Darkens the picture's left side and bottom by `depth`, over the 3D view and under the menu.
func _put_shade(depth: float) -> void:
	if _shade == null:
		if depth <= 0.0:
			return
		var layer := CanvasLayer.new()
		layer.name = "Shade"
		layer.layer = -1
		add_child(layer)
		_shade = Control.new()
		_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(_shade)
		_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		_add_ramp(SHADE_WIDTH, Vector2.ZERO, Vector2.RIGHT)
		_add_ramp(BAND_HEIGHT, Vector2.DOWN, Vector2.ZERO)
	_shade.modulate.a = depth
	_shade.visible = depth > 0.0


# A black ramp over the whole window, along the line between two of its corners.
func _add_ramp(reach: Vector2, from: Vector2, to: Vector2) -> void:
	var ramp := Gradient.new()
	ramp.interpolation_mode = Gradient.GRADIENT_INTERPOLATE_CUBIC
	ramp.offsets = PackedFloat32Array([reach.x, reach.y])
	ramp.colors = PackedColorArray([Color.BLACK, Color(0.0, 0.0, 0.0, 0.0)])
	var texture := GradientTexture2D.new()
	texture.gradient = ramp
	texture.fill_from = from
	texture.fill_to = to
	var rect := TextureRect.new()
	rect.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_SCALE
	rect.texture = texture
	_shade.add_child(rect)
	rect.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _cmd_backdrop(args: Dictionary) -> ConsoleResult:
	if not is_loaded():
		return ConsoleResult.failure("no view is loaded (run scripts/gen_assets.sh, then import)")
	_view.set_time(float(args[&"time_s"]))
	cut.emit()
	return ConsoleResult.line("%s at %.1f s of %.1f s (%s)" % [_id, _view.time_s(), _view.period(), _view.leg_name()])


func _cmd_menuview(args: Dictionary) -> ConsoleResult:
	if args[&"id"] != null:
		var wanted := StringName(args[&"id"])
		chosen.emit(wanted)
		if wanted != _id and not show_view(wanted):
			return ConsoleResult.failure("%s cannot be built (run scripts/gen_assets.sh, then import)" % wanted)
	return ConsoleResult.line("menu view: %s of %s" % [_id, ", ".join(PackedStringArray(MenuViewPick.IDS))])
