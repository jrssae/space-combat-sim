extends Node
## Flies one ship by hand through turns, rolls, side thrust, burns and braking in free flight, chase camera behind it, and films every
## frame for the flash check (`scripts/flash_probe.sh`): `tools/refview/flashes.py` finds what is bright for a few frames only.
##
## Arguments after `--`: out=<dir> ship=<type> name=<of the film> turn=<start heading, degrees> plan=<all|short|turn|thrust|sun> exec="<console statements>"
## speed=<m/s at the start> shift=<n> (moves the world's origin every n frames) circles=<8|4|2|1> (how many of plan=sun's)
## film=0 (no pictures, only the numbers of every frame: works without a screen)
## crop=1 (only the part of the picture round the ship)
## off=<a,b,...> (parts of the picture left out, to tell the causes apart: `_leave_out`; "name:value" sets a parameter of the hull's shaders)
## arc=<circle:from:to> (degrees: only that part of one of plan=sun's circles, filmed once whole and once without each part of `off`)

## What the pilot holds, one after another: seconds, then the actions.
const PLANS: Dictionary = {"turn": [[4.0, "yaw_right"], [3.0, "yaw_left"]], "all": [
	[4.0, "main_left", "main_right"],
	[5.0, "yaw_right"],
	[5.0, "yaw_left", "roll_right"],
	[4.0, "roll_left"],
	[4.0, "pitch_up"],
	[4.0, "pitch_down", "roll_left", "main_left", "main_right"],
	[2.0, "strafe_right"],
	[2.0, "strafe_left"],
	[2.0, "strafe_up"],
	[2.0, "strafe_down", "yaw_right"],
	[2.0, "retro_left", "retro_right"],
	[4.0, "brake"],
], "thrust": [
	[2.0, "main_left", "main_right"], [1.0],
	[2.0, "main_left", "main_right", "yaw_right"], [1.0, "main_left", "main_right"], [1.5, "main_left", "main_right", "yaw_left"], [1.0, "yaw_left"],
	[1.5, "main_left", "main_right", "pitch_up"], [1.5, "main_left", "main_right", "roll_left"],
	[0.05, "main_left", "main_right"], [0.5], [0.1, "main_left", "main_right"], [0.5], [0.2, "main_left", "main_right"], [0.8],
	[1.0, "main_left"], [0.5], [1.0, "main_right"], [0.5],
	[1.0, "retro_left", "retro_right"], [0.5],
	[0.5, "strafe_right"], [0.5, "strafe_left"], [0.5, "strafe_up"], [0.5, "strafe_down"],
	[0.2, "yaw_right"], [0.3], [0.2, "yaw_left"], [0.3], [0.2, "pitch_up"], [0.5],
	[2.0, "main_left", "main_right"], [3.0, "brake"], [0.5], [0.3, "brake"], [0.5], [2.0, "brake", "yaw_right"], [1.0],
]}
## The sun's circles round a ship held still, for `plan=sun`: the camera is fixed to the ship, so every maneuver shows it under one of the
## sun's places, and the circles pass near them all. The steps are as large as a fast turn's in a frame.
const CIRCLES: int = 8
const CIRCLE_STEPS: int = 240
## What is filmed round the ship then, pixels.
const ROUND_SHIP := Vector2i(480, 440)
## The wait before the film, s: the streamed maps come in.
const SETTLE_S: float = 4.0

var options: Dictionary = {"out": "", "ship": "isa_victory", "name": "", "turn": "0", "plan": "all", "exec": "", "off": "",
		"speed": "0", "arc": "", "circles": "8", "shift": "0", "film": "1", "crop": "0"}
var main: Main
var _pilot := FakeInputSource.new()
var _changed: Array[Array] = []  # material, parameter and what it was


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
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in ["god on", "wave stop", "camera chase", "fps off"]:
		DebugConsole.registry.execute(line)
	if not String(options["exec"]).is_empty():
		DebugConsole.registry.execute(options["exec"])
	for layer: Node in main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	var ship: Ship = main.ship
	var facing := Basis.from_euler(Vector3(0.0, deg_to_rad(float(options["turn"])), 0.0)) * ship.global_basis
	ship.reset_to(Transform3D(facing, ship.global_position + Vector3(0.0, 9000.0, 0.0)))
	if String(options["arc"]).is_empty():
		for part: String in String(options["off"]).split(",", false):
			_leave_out(part)
	else:
		_leave_out("space")
	await get_tree().create_timer(SETTLE_S).timeout
	var root: Viewport = get_tree().root
	print("[flash] %s in %s, %d x %d, %s, camera %.0f m off, fov %.0f, near %.2f" % [ship, options["ship"], root.size.x, root.size.y,
			RenderingServer.get_video_adapter_name(), root.get_camera_3d().global_position.distance_to(ship.global_position),
			root.get_camera_3d().fov, root.get_camera_3d().near])
	ship.linear_velocity += -ship.global_basis.z * float(options["speed"])
	var file := FileAccess.open("%s/%s.raw" % [options["out"], options["name"]], FileAccess.WRITE)
	if options["plan"] == "sun":
		await _circle(file)
		get_tree().quit()
		return
	var notes: Array[Dictionary] = []
	var window: Rect2i = _round_ship()
	var shifts: Array[int] = [0, 0]  # of the place and of the velocity the world is drawn about
	main.world.rebased.connect(func(_offset: Vector3) -> void: shifts[0] += 1)
	main.world.boosted.connect(func(_dv: Vector3) -> void: shifts[1] += 1)
	for step: Array in PLANS[options["plan"] if PLANS.has(options["plan"]) else "all"]:
		_pilot.release_all()
		for action: String in step.slice(1):
			_pilot.hold(StringName(action), 1.0)
		var seconds: float = float(step[0]) * (0.5 if options["plan"] == "short" else 1.0)
		for i: int in roundi(seconds * 60.0):
			if int(options["shift"]) > 0 and i % int(options["shift"]) == 7:
				DebugConsole.registry.execute("rebase 5000 -3000 4000")
			if options["film"] == "0":
				await get_tree().process_frame
			else:
				await RenderingServer.frame_post_draw
				var image: Image = root.get_texture().get_image()
				if options["crop"] == "1":
					image = image.get_region(window)
				image.convert(Image.FORMAT_RGB8)
				file.store_buffer(image.get_data())
			var camera: Camera3D = root.get_camera_3d()
			var to_camera: Transform3D = camera.global_transform.affine_inverse() * ship.get_global_transform_interpolated()
			notes.append({"thrust": _thrust(), "shifts": shifts.duplicate(), "speed": main.ship.linear_velocity.length(), "ms": Time.get_ticks_msec(),
					"doing": "+".join(PackedStringArray(step.slice(1))), "spin": var_to_str(ship.angular_velocity),
					"ship_in_camera": var_to_str(to_camera), "sun_in_camera": var_to_str(camera.global_basis.inverse() * main.space_environment.key_star.global_basis.z)})
	file.close()
	var at: Vector2 = root.get_camera_3d().unproject_position(ship.global_position)
	var size := Vector2i(root.get_texture().get_size())
	if options["crop"] == "1":
		at -= Vector2(window.position)
		size = window.size
	FileAccess.open("%s/%s.json" % [options["out"], options["name"]], FileAccess.WRITE).store_string(JSON.stringify({
			"ship": options["ship"], "ship_at": [at.x, at.y],
			"width": size.x, "height": size.y, "fov": root.get_camera_3d().fov, "frames": notes}))
	print("[flash] %d frames" % notes.size())
	get_tree().quit()


# The part of the picture round the ship.
func _round_ship() -> Rect2i:
	var root: Viewport = get_tree().root
	var at := Vector2i(root.get_camera_3d().unproject_position(main.ship.global_position))
	return Rect2i(at - ROUND_SHIP / 2, ROUND_SHIP).intersection(Rect2i(Vector2i.ZERO, root.size))


# The ship held still while the sun goes round it.
func _circle(file: FileAccess) -> void:
	var root: Viewport = get_tree().root
	var camera: Camera3D = root.get_camera_3d()
	var key: DirectionalLight3D = main.space_environment.key_star
	main.space_environment.hold_key_star(true)
	var at := Vector2i(camera.unproject_position(main.ship.global_position))
	var window: Rect2i = _round_ship()
	var notes: Array[Dictionary] = []
	var arc: PackedStringArray = String(options["arc"]).split(":", false)
	var takes: PackedStringArray = ("whole," + String(options["off"])).split(",", false) if not arc.is_empty() else PackedStringArray(["whole"])
	for take: String in takes:
		_restore()
		if take != "whole":
			_leave_out(take)
		for circle: int in CIRCLES:
			if (not arc.is_empty() and circle != int(arc[0])) or circle % (CIRCLES / int(options["circles"])) != 0:
				continue
			await _one_circle(file, notes, take, circle, window, arc)
	FileAccess.open("%s/%s.json" % [options["out"], options["name"]], FileAccess.WRITE).store_string(JSON.stringify({"ship": options["ship"],
			"ship_at": [at.x - window.position.x, at.y - window.position.y], "width": window.size.x, "height": window.size.y, "fov": camera.fov, "frames": notes}))
	print("[flash] %d frames" % notes.size())


func _one_circle(file: FileAccess, notes: Array[Dictionary], take: String, circle: int, window: Rect2i, arc: PackedStringArray) -> void:
	var root: Viewport = get_tree().root
	var camera: Camera3D = root.get_camera_3d()
	var key: DirectionalLight3D = main.space_environment.key_star
	var pole := Vector3(sin(PI * circle / CIRCLES), 0.0, cos(PI * circle / CIRCLES))  # in the camera's frame, all through its up axis
	for i: int in CIRCLE_STEPS:
		var degrees: float = 360.0 * i / CIRCLE_STEPS
		if not arc.is_empty() and (degrees < float(arc[1]) or degrees > float(arc[2])):
			continue
		var way: Vector3 = Vector3.UP.rotated(pole, deg_to_rad(degrees))
		key.global_basis = camera.global_basis * Basis.looking_at(-way, pole)
		await RenderingServer.frame_post_draw
		var image: Image = root.get_texture().get_image().get_region(window)
		image.convert(Image.FORMAT_RGB8)
		file.store_buffer(image.get_data())
		notes.append({"doing": "circle %d, %.1f degrees" % [circle, degrees], "take": take, "sun_in_camera": var_to_str(way)})


# The hull's materials whose shader has the parameter.
func _hull_materials(parameter: StringName) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = []
	var capital: Node = (main.ship as FlownCapital).capital if main.ship is FlownCapital else main.ship
	for node: Node in capital.find_children("*", "MeshInstance3D", true, false):
		for i: int in (node as MeshInstance3D).get_surface_override_material_count():
			var material := (node as MeshInstance3D).get_active_material(i) as ShaderMaterial
			if material != null and not out.has(material) and material.shader.get_shader_uniform_list().any(func(u: Dictionary) -> bool: return u["name"] == parameter):
				out.append(material)
	return out


# Undoes what a take of an arc left out.
func _restore() -> void:
	main.space_environment.key_star.light_specular = 1.0
	main.space_environment.key_star.shadow_enabled = true
	for entry: Array in _changed:
		(entry[0] as ShaderMaterial).set_shader_parameter(entry[1], entry[2])
	_changed.clear()


# "a=b" sets a shader parameter on the hull.
func _set_parameter(text: String) -> void:
	if text.contains("+"):
		for part: String in text.split("+"):
			_set_parameter(part)
		return
	var parameter := StringName(text.get_slice(":", 0))
	for material: ShaderMaterial in _hull_materials(parameter):
		_changed.append([material, parameter, material.get_shader_parameter(parameter)])
		material.set_shader_parameter(parameter, float(text.get_slice(":", 1)))
	print("[flash] %s on %d materials" % [text, _changed.size()])


func _leave_out(part: String) -> void:
	if part.contains(":"):
		_set_parameter(part)
		return
	var environment: Environment = main.space_environment.world_environment.environment
	match part:
		"glow":
			environment.glow_enabled = false
		"glint":
			main.space_environment.key_star.light_specular = 0.0
		"shadow":
			main.space_environment.key_star.shadow_enabled = false
		"guard":
			main.space_environment.anti_aliasing.guard_effect().enabled = false
		"blur":
			Settings.set_value(&"motion_blur", false)
		"stars":
			DebugConsole.registry.execute("sky stars off")
		"space":  # the sky, the planets, the station and the other ships
			for line: String in ["sky stars off", "sky nebula off", "flare off", "despawn all", "scaled hide"]:
				DebugConsole.registry.execute(line)
			environment.background_mode = Environment.BG_COLOR
			environment.background_color = Color.BLACK
			var own: Array[Node] = [main.ship, (main.ship as FlownCapital).capital if main.ship is FlownCapital else null]
			for child: Node in main.world.get_children():
				if child is Node3D and not own.has(child):
					(child as Node3D).visible = false
		"sun":
			main.space_environment.key_star.visible = false


# What the drive is asked for, what its engines show and which lights shine, to hold against the picture.
func _thrust() -> Dictionary:
	var out: FlightOutput = main.ship.get_flight_output()
	var visuals: ThrusterVisuals = main.combatant.thrusters if main.combatant != null else null
	var shown := PackedFloat64Array()
	for i: int in visuals.glow_count() if visuals != null else 0:
		shown.append(snappedf(visuals.glow_level(i), 0.001))
	var lights: Array[String] = []
	var rig: LightRig = LightRig.of(main)
	for emitter: LightEmitter in rig.picked() if rig != null else []:
		if emitter != null:
			lights.append("%s %.2f" % [emitter.label, emitter.energy])
	return {"asked": Array(out.group_levels).map(func(v: float) -> float: return snappedf(v, 0.001)), "shown": shown, "lights": lights}
