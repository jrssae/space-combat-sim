class_name MenuViews
extends Node3D
## What stands behind the main menu: one `MenuView` at a time, a walk through one of the four Cobra bays or a flyby after the titles
## of season 3 or 4 (`MenuViewPick.IDS`), in the order of `MenuViewTurns`. After one time through its camera's way the picture fades to black, the
## next view takes over in the dark, and the picture fades in again; a view that cannot be built is passed over, and one that was asked
## for by name starts itself again instead. Without the views' assets the front end keeps its drifting sky.
##
## The menu runs on through all of it: the next view's files are read beforehand and it is built a little a frame (`MenuViewLoader`),
## and the light comes back only once its shaders are built.
##
## Console (§6.4): `backdrop [time_s]` puts the camera that far into its way, `menuview [id]` says which view is shown or keeps to
## another; provider `backdrop`.

## The view changed or its camera went to another place: the picture before has nothing to do with the next one.
signal cut

## A view's last moments fade out over this long, and its first ones in, s.
const FADE_OUT_S: float = 1.5
const FADE_IN_S: float = 1.0
## The next view's files are read this long before it is due, s: many times what a slow disk needs.
const READ_AHEAD_S: float = 20.0
## A new view is drawn this long in the dark, s: the engine streams its textures in at full detail once it sees them. A slow frame
## counts for no more than `DARK_FRAME_S`.
const DARK_S: float = 0.3
const DARK_FRAME_S: float = 0.05
## The longest wait for a view's shaders, s.
const SHADERS_S: float = 20.0

## What `drive` does next: move the camera; clear away the view that has gone dark; build the next; wait for its shaders; draw it unseen.
enum Stage { SHOWN, OVER, BUILDING, SHADERS, UNSEEN }

## Where the generated assets are read from (tests point it elsewhere).
var asset_root: String = ShipSpec.ASSET_ROOT
var environment: SpaceEnvironment = null

var _id: StringName = &""
var _view: MenuView = null
var _turns := MenuViewTurns.new(MenuViewPick.HALL_ALPHA)
var _stage: Stage = Stage.SHOWN
var _lit_s: float = INF  # since the picture came back
var _next: MenuViewLoader = null
var _passed_over: int = 0
var _marker: WorkerMarker = null
var _waited: float = 0.0


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"backdrop",
			"Put the menu's camera this far into its way through the view behind the menu",
			[ConsoleArg.float_optional(&"time_s", 0.0, 0.0, 100000.0)]), _cmd_backdrop, self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"menuview",
			"Keep to one view behind the main menu until the game quits: it fades to black at the end of its way and starts again; "
			+ "with no id, say which one is shown",
			[ConsoleArg.enum_optional(&"id", MenuViewPick.IDS + ([MenuViewPick.HALL] as Array[StringName]))]), _cmd_menuview, self)
	DebugConsole.registry.register_provider(&"backdrop", ConsoleVars.new({
		&"view": {"get": func() -> String: return String(_id),
				"doc": "The view behind the menu: hall_ and a wing (its Cobra bay), season3 or season4 (the station flybys)"},
		&"views": {"get": func() -> String: return ", ".join(PackedStringArray(MenuViewPick.IDS)), "doc": "Every view; a launch draws the first"},
		&"next": {"get": func() -> String: return String(_turns.following()[0]), "doc": "The view that comes after this one"},
		&"kept": {"get": func() -> bool: return _turns.kept, "doc": "The view was asked for by name and starts itself again; else the next one follows"},
		&"dark": {"get": func() -> float: return snappedf(darkness(), 0.01), "doc": "How far the picture has faded to black, 0 to 1"},
		&"stage": {"get": func() -> String: return String(Stage.find_key(_stage)).to_lower(),
				"doc": "shown; or where the change to the next view is, in the dark: over, building, shaders, unseen"},
		&"loaded": {"get": is_loaded, "doc": "The view is built (else the drifting sky)"},
		&"fighters": {"get": func() -> int: return _view.fighters().size() if _view != null else 0, "doc": "Starfuries hung in the hall"},
		&"lights": {"get": func() -> int: return _view.emitters().size() if _view != null else 0, "doc": "Lamps entered into the light rig"},
		&"time_s": {"get": func() -> float: return snappedf(_view.time_s(), 0.01) if _view != null else 0.0, "unit": "s",
				"doc": "How far into the camera's way"},
		&"loop_s": {"get": func() -> float: return snappedf(_view.period(), 0.01) if _view != null else 0.0, "unit": "s",
				"doc": "One time through the camera's way"},
		&"leg": {"get": func() -> String: return _view.leg_name() if _view != null else "",
				"doc": "The part of the way: catwalk, pan down, floor or pan up in the hall; reactor, spine, flank or bow on the "
				+ "third season's flyby; dive, bow, spine, fins, truss or reactor on the fourth's"},
	}), self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	_drop_next()
	if _view != null:
		_view.release()


## Shows the first view of `turns`' that can be built, and keeps to them from then on; false when none can.
func open(turns: MenuViewTurns) -> bool:
	_turns = turns
	for wanted: StringName in turns.opening():
		if show_view(wanted):
			turns.show(wanted)
			return true
	return false


## Builds the view `id` at once in place of the one shown; false when it cannot be built, and then nothing is shown.
func show_view(id: StringName) -> bool:
	_drop_next()
	_drop_view()
	_id = id
	_stage = Stage.SHOWN
	_lit_s = INF
	_next = _loader(id)
	add_child(_next.view)
	cut.emit()
	if not _next.finish():
		_drop_next()
		return false
	_view = _next.view
	_next = null
	return true


func _loader(id: StringName) -> MenuViewLoader:
	var made: MenuView = make(id)
	made.name = "View"
	made.asset_root = asset_root
	made.environment = environment
	return MenuViewLoader.new(id, made)


func _drop_view() -> void:
	if _view == null:
		return
	_view.release()
	remove_child(_view)
	_view.queue_free()
	_view = null


# The view that is on its way, built or not.
func _drop_next() -> void:
	if _next == null:
		return
	_next.wait_for_files()
	_next.view.release()
	if _next.view.get_parent() == self:
		remove_child(_next.view)
	_next.view.queue_free()
	_next = null


## A new, unbuilt view `id`.
static func make(id: StringName) -> MenuView:
	if MenuViewPick.is_bay(id):
		var bay := HangarBackdrop.new()
		bay.wing = MenuViewPick.wing_of(id)
		return bay
	match id:
		MenuViewPick.SEASON_3:
			return StationFlyby.new()
		MenuViewPick.SEASON_4:
			return StationDive.new()
	return MenuView.new()


## The view shown, or null.
func view() -> MenuView:
	return _view


func id() -> StringName:
	return _id


func is_loaded() -> bool:
	return _view != null


## Whether a view is shown or on its way: else there is nothing to `drive`.
func is_running() -> bool:
	return _view != null or _next != null


## How dark the picture is now, 0 to 1 (black).
func darkness() -> float:
	if not is_running():
		return 0.0
	if _stage != Stage.SHOWN or _view == null:
		return 1.0
	return dark_at(_lit_s, _view.period() - _view.time_s())


## How dark the picture is `lit_s` after it came back and `left_s` before the camera's way ends. Pure.
static func dark_at(lit_s: float, left_s: float) -> float:
	return 1.0 - minf(smoothstep(0.0, FADE_IN_S, lit_s), smoothstep(0.0, FADE_OUT_S, left_s))


## Moves the shown view on by `delta` seconds and puts `camera` where it says, or takes the next step of a change.
func drive(camera: Camera3D, delta: float) -> void:
	match _stage:
		Stage.SHOWN:
			_lit_s += delta
			_place(camera, _view.advance(delta))
			var left_s: float = _view.period() - _view.time_s()
			if left_s <= 0.0:
				_stage = Stage.OVER  # this frame is the first all black one
			elif left_s <= READ_AHEAD_S and _next == null and not _turns.kept:
				_next = _loader(_turns.following()[0])
		Stage.OVER:
			_end_view(camera)
		Stage.BUILDING:
			_build_next()
		Stage.SHADERS:
			_waited += delta
			if _marker.passed() or _waited >= SHADERS_S:
				_view.visible = true
				_light_up(camera)
		Stage.UNSEEN:
			_waited += minf(delta, DARK_FRAME_S)
			if _waited >= DARK_S:
				_stage = Stage.SHOWN
				_lit_s = 0.0


func _place(camera: Camera3D, pose: Transform3D) -> void:
	camera.transform = pose
	camera.fov = _view.fov_deg()


# The picture is black: a view that is kept starts again, any other makes way.
func _end_view(camera: Camera3D) -> void:
	if _turns.kept:
		_drop_next()
		_light_up(camera)
		return
	_drop_view()
	_passed_over = 0
	_stage = Stage.BUILDING


func _build_next() -> void:
	if _next == null:
		_next = _loader(_turns.following()[0])
	if _next.view.get_parent() == null:
		# Out of sight, but in the scene, where the engine starts on its shaders.
		_next.view.visible = false
		add_child(_next.view)
	match _next.build():
		MenuViewLoader.Progress.FAILED:
			_drop_next()
			_passed_over += 1
			if _passed_over < _turns.following().size():
				_next = _loader(_turns.following()[_passed_over])
		MenuViewLoader.Progress.DONE:
			_id = _next.id
			_view = _next.view
			_next = null
			_stage = Stage.SHADERS
			_waited = 0.0
			_marker = WorkerMarker.new(WorkerMarker.Queue.SHADERS)
			_turns.show(_id)


# Puts the camera at the start of the view's way, still in the dark.
func _light_up(camera: Camera3D) -> void:
	_view.set_time(0.0)
	_place(camera, _view.camera_pose())
	_stage = Stage.UNSEEN
	_waited = 0.0
	cut.emit()


func _cmd_backdrop(args: Dictionary) -> ConsoleResult:
	if not is_loaded():
		return ConsoleResult.failure("no view is loaded (one is being built, or run scripts/gen_assets.sh, then import)")
	_view.set_time(fposmod(float(args[&"time_s"]), _view.period()))
	_stage = Stage.SHOWN
	_view.visible = true
	cut.emit()
	return ConsoleResult.line("%s at %.1f s of %.1f s (%s)" % [_id, _view.time_s(), _view.period(), _view.leg_name()])


func _cmd_menuview(args: Dictionary) -> ConsoleResult:
	if args[&"id"] != null:
		var wanted: StringName = MenuViewPick.named(StringName(args[&"id"]))
		_turns.kept = true
		if (wanted != _id or not is_loaded()) and not show_view(wanted):
			return ConsoleResult.failure("%s cannot be built (run scripts/gen_assets.sh, then import)" % wanted)
		_turns.show(wanted)
	return ConsoleResult.line("menu view: %s of %s%s" % [_id, ", ".join(PackedStringArray(MenuViewPick.IDS)), ", kept" if _turns.kept else ""])
