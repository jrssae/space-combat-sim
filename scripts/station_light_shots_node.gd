extends Node
## Frames of the station's lights from set camera poses (scripts/station_light_shots.sh runs it), to lay beside the lighting
## references: the game's main scene with no waves, traffic, bots, HUD or overlay, the drum held at one angle and the sun held
## from a set side. The views come from a JSON file: a list of {name, at, aim (station frame, m), fov, sun (the way the light
## travels, station frame; [0, 0, 0] puts the station in shadow), drum_deg, roll, time_s (the
## sim time the blinking lights are held at)}.
##
## Arguments after `--`: out=<dir> views=<json file> model=<a StationModel name> settle=<frames> only=<name,...>.

const QUIET: Array[String] = ["god on", "wave stop", "despawn all", "camera chase", "flare off", "fps off", "overlay off",
		"traffic auto off", "traffic clear", "bots hide", "pods hide"]

var main: Main
var options: Dictionary = {"out": "", "views": "", "model": "reference", "settle": "45", "only": ""}
var _station: Station = null
var _views: Array = []
var _index: int = -1
var _frame: int = 0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(String(options["views"])))
	var only: PackedStringArray = String(options["only"]).split(",", false)
	for view: Variant in parsed if parsed is Array else []:
		if only.is_empty() or only.has(String((view as Dictionary)["name"])):
			_views.append(view)
	Settings.set_value(StationModel.SETTING, StringName(options["model"]))
	Settings.set_value(&"adaptive_resolution", false)
	Settings.set_value(&"upscaler", &"native")
	Settings.set_value(&"scenario", &"combat_sandbox")
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in QUIET:
		DebugConsole.registry.execute(line)
	var hud: Node = main.get_node_or_null(^"Hud")
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = false
	if main.overlay != null:
		main.overlay.visible = false
	main.ship.visible = false
	if main.far_props.station == null:
		main.far_props.toggle_station()
	_station = main.far_props.station
	if _station == null:
		print("[light_shots] no station")
		get_tree().quit(1)
		return
	_station.set_spinning(false)
	if main.space_environment != null:
		main.space_environment.hold_key_star(true)
	main.world.return_home()
	print("[light_shots] %s: %s" % [_station.asset_id, "; ".join(DebugConsole.registry.execute("station_lights status")[0].lines)])
	for section: Dictionary in _station.station_lights.sections if _station.station_lights != null else []:
		var n: int = (section["fixed"] as PackedInt32Array).size() + (section["turning"] as PackedInt32Array).size()
		print("[light_shots] %s%s: %d floods" % [(section["node"] as Node).get_parent().name if section.get("inside", false) else "",
				(section["node"] as Node).name, n])
	get_tree().process_frame.connect(_on_frame)
	_next()


func _next() -> void:
	_index += 1
	_frame = 0
	if _index >= _views.size():
		get_tree().quit()
		return
	var view: Dictionary = _views[_index]
	# A held drum is set back to its held angle every tick: stopping it again holds it at the view's angle.
	_station.set_spinning(true)
	_station.set_drum_angle(deg_to_rad(float(view.get("drum_deg", 0.0))))
	_station.set_spinning(false)
	var at: Vector3 = _vec(view["at"])
	var aim: Vector3 = _vec(view["aim"])
	var key: Dictionary = {"position": {"actor": "station", "offset": [at.x, at.y, at.z]},
			"look_at": {"actor": "station", "offset": [aim.x, aim.y, aim.z]}, "fov": float(view.get("fov", 50.0))}
	if view.has("roll"):
		key["roll"] = float(view["roll"])
	var made: Dictionary = CinematicShot.from_dict(&"light_shots", {"keys": [key.merged({"t": 0.0}), key.merged({"t": 36000.0})]})
	main.camera_rig.play_shot(made["shot"], _pose, _origin_to_local)
	main.letterbox.shown = false


func _pose(actor: String) -> Variant:
	return _station.global_transform if actor == "station" and is_instance_valid(_station) else null


func _origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return main.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], main.world.origin.system_id))


func _on_frame() -> void:
	if _index < 0 or _index >= _views.size():
		return
	var view: Dictionary = _views[_index]
	# The beacons' and strobes' beat held where the view asks: their levels follow the system's sim time.
	if view.has("time_s") and _station.station_lights != null:
		_station.station_lights.held_time_s = float(view["time_s"])
	if main.space_environment != null:
		var star: DirectionalLight3D = main.space_environment.key_star
		var sun: Vector3 = _vec(view.get("sun", [-0.7, -0.45, 0.6]))
		star.visible = sun.length() > 0.0
		if star.visible:
			star.global_basis = Basis.looking_at((_station.global_basis * sun).normalized(), _station.global_basis.y)
		var space: ScaledSpace = main.space_environment.scaled_space
		var disc: MeshInstance3D = space.sphere_of(space.star_id())
		if disc != null:
			disc.layers = 0
	_frame += 1
	if _frame >= int(options["settle"]):
		var file: String = String(options["out"]).path_join("%s.png" % view["name"])
		get_viewport().get_texture().get_image().save_png(file)
		print("[light_shots] %s" % file)
		_next()


static func _vec(v: Variant) -> Vector3:
	var a: Array = v
	return Vector3(float(a[0]), float(a[1]), float(a[2]))
