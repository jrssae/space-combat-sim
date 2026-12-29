extends Node
## Starts a big ship's engines from rest over and over under the chase camera, the sun at another place each time, with `PixelWatch` on:
## prints every frame and pass with a pixel that is no number, infinite or too bright.
##
## Arguments after `--`: ship=<type> starts=<n> limit=<brightness> exec="<console statements>"
## off=<a,b,...> (parts left out: `_leave_out`) seed=<n> (the ship's places against the sun) settle=<s> shots=<dir> (saves the picture of the first broken frames,
## or of the frames in at=<n,...>, without the screen's texts) burn=<s> rest=<s> hold=<action,...>

var options: Dictionary = {"ship": "ea_hyperion", "starts": "12", "limit": "200", "exec": "", "burn": "0.8", "rest": "0.3",
		"hold": "main_left,main_right", "seed": "1", "settle": "4", "off": "", "shots": "", "at": ""}
var main: Main
var _pilot := FakeInputSource.new()
var _start_no: int = -1
var _frame_no: int = 0
var _totals: Dictionary = {}
var _lines: int = 0
var _pictures: Dictionary = {}  # the last frames' pictures, by the frame's number
var _saved: int = 0


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.scenario_path = "res://data/scenarios/free_flight.json"
	main.player_ship = StringName(options["ship"])
	main.input_source = _pilot
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_run.call_deferred, CONNECT_ONE_SHOT)


func _run() -> void:
	for line: String in ["god on", "wave stop", "camera chase", "fps off"] + Array(String(options["exec"]).split(";", false)):
		DebugConsole.registry.execute(line)
	var ship: Ship = main.ship
	ship.reset_to(Transform3D(ship.global_basis, ship.global_position + Vector3(0.0, 9000.0, 0.0)))
	await get_tree().create_timer(float(options["settle"])).timeout
	var watch := PixelWatch.new(main.space_environment.world_environment)
	watch.limit = float(options["limit"])
	add_child(watch)
	watch.looked.connect(_on_looked)
	watch.start()
	for part: String in String(options["off"]).split(",", false):
		_leave_out(part)
	if options["shots"] != "":
		for layer: Node in main.find_children("*", "CanvasLayer", true, false):
			(layer as CanvasLayer).visible = false
		RenderingServer.frame_post_draw.connect(_keep_picture)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(options["seed"])
	var began: int = Time.get_ticks_msec()
	for i: int in int(options["starts"]):
		_start_no = i
		_pilot.release_all()
		ship.reset_to(Transform3D(Basis.from_euler(Vector3(rng.randf_range(-1.2, 1.2), rng.randf_range(-PI, PI), rng.randf_range(-PI, PI))), ship.global_position))
		await _frames(float(options["rest"]))
		for action: String in String(options["hold"]).split(","):
			_pilot.hold(StringName(action), 1.0)
		await _frames(float(options["burn"]))
	_pilot.release_all()
	await _frames(0.5)
	print("[pixels] %s: %d starts in %.1f s at %s, camera %.0f m off, on %s" % [options["ship"], int(options["starts"]), (Time.get_ticks_msec() - began) * 0.001, get_tree().root.size,
			get_tree().root.get_camera_3d().global_position.distance_to(ship.global_position), RenderingServer.get_video_adapter_name()])
	for stage: StringName in _totals:
		print("[pixels] %-13s %s" % [stage, _totals[stage]])
	get_tree().quit()


# Holds on to the frame's picture until the watch has told whether it is broken, a few frames later.
func _keep_picture() -> void:
	var frame: int = Engine.get_frames_drawn()
	var wanted: PackedStringArray = String(options["at"]).split(",", false)
	if wanted.is_empty():
		_pictures[frame] = get_tree().root.get_texture().get_image()
		_pictures.erase(frame - 12)
	elif wanted.has(str(frame)):
		get_tree().root.get_texture().get_image().save_png("%s/frame_%d.png" % [options["shots"], frame])


# Leaves a part of the picture out, to tell the draws apart: `plumes`, `guard`, `lights` (the nozzles'), `sun`, `hull`, or a node's name.
func _leave_out(part: String) -> void:
	match part:
		"plumes":
			main.combatant.thrusters.visible = false
		"guard":
			main.space_environment.anti_aliasing.guard_effect().enabled = false
		"lights":
			(main.combatant.thrusters as CapitalPlumes)._nozzle_lights.leave()
		"sun":
			main.space_environment.key_star.light_energy = 0.0
		"specular":
			main.space_environment.key_star.light_specular = 0.0
		_:
			for node: Node in main.find_children(part, "GeometryInstance3D", true, false):
				(node as GeometryInstance3D).visible = false
				print("[pixels] left out %s" % node.get_path())


func _frames(seconds: float) -> void:
	for i: int in ceili(seconds * 60.0):
		await get_tree().process_frame


func _on_looked(finding: Dictionary) -> void:
	var total: Dictionary = _totals.get_or_add(finding["stage"], {"looked": 0, "frames_broken": 0, "frames_bright": 0, "brightest": 0.0})
	total["looked"] += 1
	total["frames_broken"] += 1 if finding["broken"] > 0 else 0
	total["frames_bright"] += 1 if finding["bright"] > 0 else 0
	total["brightest"] = maxf(total["brightest"], finding["brightest"])
	if finding["broken"] > 0 and finding["stage"] == &"post" and options["shots"] != "" and _saved < 4:
		_saved += 1
		for near: int in [-1, 0, 1]:
			if _pictures.has(finding["frame"] + near):
				(_pictures[finding["frame"] + near] as Image).save_png("%s/frame_%d.png" % [options["shots"], finding["frame"] + near])
	if (finding["broken"] > 0 or finding["bright"] > 0) and _lines < 12:
		_lines += 1
		print("[pixels] start %d, %s, %s" % [_start_no, finding["stage"], PixelWatch.line_of(finding)])
