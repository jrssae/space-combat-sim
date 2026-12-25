extends Node
## Photographs the Shadow ships (battlecrab, fighter, scout) for their look sheets in the game's own renderer: the main scene
## with its sky, star and post-processing, the scenario's ships hidden, and for each shot a stage of hulls, a camera and the
## star's direction read from a JSON file. The hulls wear the game's own skin (`ShadowSkinMaterial`); a shot may set a hull's
## `vein_glow`, `phase` and `shot`. The sheets are laid out from the shots afterwards.
##
## Arguments after `--`: out=<dir> settle=<frames> shots=<json file> scenario=<name> (for a shot with a planet: one whose
## system has one, such as station_showcase)
## The file: [{"name", "camera": {"eye", "target", "up", "fov", "near"}, "sun": [x, y, z] (the way the light travels), "planet": true
## (the camera's frame is turned so the scenario's planet stands behind the target), "toward": [x, y, z] (or so the camera
## looks this way in the scenario's sky), "ambient": level,
## "ships": [{"asset", "at", "turn_deg" (yaw, pitch, roll), "vein_glow", "phase", "skin": {numbers that replace the build's},
## "plain": true (the hull without the skin), "far": true (its far mesh), "shot", "inside": true (as its pilot sees
## it), "soup": <file of raw float32 triangle corners> in place of "asset" (the model a build is compared with)}], "balls": [{"at", "radius_m", "halo_m", "colour"}] (the fighter's shot), "lines": [{"points": [[x, y, z]],
## "colour": [r, g, b]}] (drawn over everything, such as a gun's arc)}]

var main: Main
var options: Dictionary = {"out": "", "settle": "40", "shots": "", "scenario": ""}
var shots: Array = []
var _index: int = -1
var _frame: int = 0
var _camera: Camera3D
var _stage: Node3D
var _look: LookScene
var _origin: Vector3 = Vector3.ZERO


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(String(options["shots"])))
	if data is Array:
		shots = data
	if not String(options["scenario"]).is_empty():
		Settings.set_value(&"scenario", StringName(String(options["scenario"])))
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	var tree: SceneTree = get_tree()
	tree.root.add_child.call_deferred(main)
	tree.set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in ["god on", "wave stop", "despawn all", "camera chase", "flare off", "fps off"]:
		_run(line)
	var hud: Node = main.get_node_or_null(^"Hud")
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = false
	if main.overlay != null:
		main.overlay.visible = false
	if main.letterbox != null:
		# The cinematic's black bars: a sheet shows the whole frame.
		main.letterbox.process_mode = Node.PROCESS_MODE_DISABLED
		main.letterbox.visible = false
	for child: Node in main.world.get_children():
		if child is Node3D:
			(child as Node3D).visible = false
	_look = main.find_child("LookScene", true, false) as LookScene
	if _look != null:
		_look.call(&"_resolve")  # it finds the star and the environment the first time it is used
	if _look != null and _look.environment != null:
		_look.environment.hold_key_star(true)
	if get_viewport().get_camera_3d() != null:
		_origin = get_viewport().get_camera_3d().global_position  # where the scenario put the player: every shot's stage
	_camera = Camera3D.new()
	_camera.near = 1.0
	_camera.far = 400000.0
	main.world.add_child(_camera)  # under the world, so the far layer places the planets for it
	_stage = Node3D.new()
	main.world.add_child(_stage)
	get_tree().process_frame.connect(_on_frame)
	_next()


func _run(line: String) -> void:
	for result: ConsoleResult in DebugConsole.registry.execute(line):
		print("[crab sheet] %s%s: %s" % ["" if result.ok else "console error on ", line, "; ".join(result.lines)])


static func _vec(value: Variant, fallback: Vector3) -> Vector3:
	if value is Array and (value as Array).size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


func _next() -> void:
	_index += 1
	_frame = 0
	if _index >= shots.size():
		print("[crab sheet] renderer %s, gpu %s" % [DebugConsole.registry.read("render.renderer")["value"],
				DebugConsole.registry.read("render.gpu")["value"]])
		get_tree().quit()
		return
	_set_up(shots[_index] as Dictionary)


func _set_up(shot: Dictionary) -> void:
	for child: Node in _stage.get_children():
		child.queue_free()
	# The shot's own frame: turned so the planet stands behind the target when the shot asks for it.
	var frame := Basis.IDENTITY
	var camera: Dictionary = shot.get("camera", {})
	var eye: Vector3 = _vec(camera.get("eye"), Vector3(0.0, 0.0, 1000.0))
	var target: Vector3 = _vec(camera.get("target"), Vector3.ZERO)
	var up: Vector3 = _vec(camera.get("up"), Vector3.UP)
	var origin: Vector3 = _origin
	var planet: bool = bool(shot.get("planet", false))
	_run("scaled %s" % ("show" if planet else "hide"))
	if planet or shot.has("toward"):
		# "toward": the way in the scenario's sky the camera looks (a nebula behind the ship).
		var behind: Vector3 = _planet_direction() if planet else _vec(shot.get("toward"), Vector3.ZERO).normalized()
		if behind != Vector3.ZERO:
			var view: Vector3 = (target - eye).normalized()
			frame = Basis(Quaternion(view, behind))
	_stage.global_transform = Transform3D(frame, origin)
	for entry: Dictionary in shot.get("ships", []):
		_add_ship(entry)
	for entry: Dictionary in shot.get("balls", []):
		_add_ball(entry)
	for entry: Dictionary in shot.get("lines", []):
		_add_line(entry)
	_camera.fov = float(camera.get("fov", 35.0))
	_camera.near = float(camera.get("near", 1.0))
	_camera.global_transform = Transform3D(Basis.IDENTITY, origin + frame * eye).looking_at(origin + frame * target, frame * up)
	_camera.make_current()
	if _look != null and _look.key_star != null:
		var way: Vector3 = (frame * _vec(shot.get("sun"), Vector3(-0.4, -0.5, -0.76))).normalized()
		if planet and _space() != null and _space().has_sun():
			way = -_space().sun_direction()  # the planet's own sun, so ship and planet are lit from one side
		var side: Vector3 = Vector3.UP if absf(way.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
		_look.key_star.global_transform = Transform3D(Basis.looking_at(way, side), _look.key_star.global_position)
		if _look.environment != null and shot.has("ambient"):
			_look.environment.hold_ambient(float(shot["ambient"]))
	if _look != null and _look.player != null:
		_look.player.visible = false


func _space() -> ScaledSpace:
	return _look.environment.scaled_space if _look != null and _look.environment != null else null


# The way to the planet that looks biggest from here; zero when the scenario's system has none.
func _planet_direction() -> Vector3:
	var space: ScaledSpace = _space()
	if space == null:
		return Vector3.ZERO
	_camera.make_current()
	space.refresh(_camera)
	var best := Vector3.ZERO
	var widest: float = 0.0
	for id: String in space.mapped_bodies():
		var placed: ScaledPlacement = space.placement_of(StringName(id))
		if placed != null and placed.angular_size_deg() > widest:
			widest = placed.angular_size_deg()
			best = placed.direction.normalized()
	print("[crab sheet] planet %.2f degrees wide" % widest)
	return best


func _add_ship(entry: Dictionary) -> void:
	var asset: String = String(entry.get("asset", ""))
	var mesh: Mesh = MeshAssets.for_asset(asset)
	if bool(entry.get("far", false)):
		mesh = MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(asset), FarMeshRange.lod_of(MeshAssets.read_manifest(asset)["mesh"]))
	if entry.has("soup"):
		mesh = _soup(String(entry["soup"]))
	if mesh == null:
		print("[crab sheet] %s is not generated or not imported" % asset)
		return
	var ship := MeshInstance3D.new()
	ship.mesh = mesh
	var turn: Vector3 = _vec(entry.get("turn_deg"), Vector3.ZERO)
	var basis := Basis.from_euler(Vector3(deg_to_rad(turn.y), deg_to_rad(turn.x), deg_to_rad(turn.z)), EULER_ORDER_YXZ)
	_stage.add_child(ship)
	ship.transform = Transform3D(basis, _vec(entry.get("at"), Vector3.ZERO))
	var numbers: Dictionary = entry.get("skin", {})  # a shot may try other numbers than the build's
	for i: int in mesh.get_surface_count():
		var skin := mesh.surface_get_material(i) as ShaderMaterial
		if skin == null or skin.shader != ShadowSkinMaterial.SHADER:
			continue
		if not numbers.is_empty():
			skin = skin.duplicate() as ShaderMaterial
			for key: String in numbers:
				skin.set_shader_parameter(StringName(key), ShadowSkinMaterial.uniform_value(key, numbers[key]))
			ship.set_surface_override_material(i, ShadowSkinMaterial.fading_twin(skin) if float(entry.get("phase", 1.0)) < 1.0 else skin)
	if numbers.is_empty():
		ShadowSkinMaterial.set_phase(ship, float(entry.get("phase", 1.0)))
	else:
		ship.set_instance_shader_parameter(ShadowSkinMaterial.PHASE, float(entry.get("phase", 1.0)))
	if bool(entry.get("plain", false)):
		for i: int in mesh.get_surface_count():
			ship.set_surface_override_material(i, _plain())
	if bool(entry.get("inside", false)):
		for i: int in mesh.get_surface_count():
			var worn := ship.get_active_material(i) as ShaderMaterial
			if worn != null and worn.shader == ShadowSkinMaterial.SHADER:
				ship.set_surface_override_material(i, ShadowSkinMaterial.inside_twin(worn))
	ShadowSkinMaterial.set_vein_glow(ship, float(entry.get("vein_glow", 0.0)))
	ShadowSkinMaterial.set_shot(ship, float(entry.get("shot", 0.0)))


# Matte gray, to compare shapes in.
static func _plain() -> StandardMaterial3D:
	var gray := StandardMaterial3D.new()
	gray.albedo_color = Color(0.3, 0.3, 0.32)
	gray.roughness = 0.9
	gray.metallic_specular = 0.1
	return gray


# A model's triangles, each corner with its face's normal.
func _soup(path: String) -> Mesh:
	var corners: PackedVector3Array = FileAccess.get_file_as_bytes(path).to_vector3_array()
	var normals := PackedVector3Array()
	normals.resize(corners.size())
	for i: int in range(0, corners.size(), 3):
		var normal: Vector3 = (corners[i + 2] - corners[i]).cross(corners[i + 1] - corners[i]).normalized()
		for k: int in 3:
			normals[i + k] = normal
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = corners
	arrays[Mesh.ARRAY_NORMAL] = normals
	var made := ArrayMesh.new()
	made.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	made.surface_set_material(0, _plain())
	return made


# The fighter's shot: a white ball in a soft round glow.
func _add_ball(entry: Dictionary) -> void:
	var tint: Vector3 = _vec(entry.get("colour"), Vector3(0.38, 0.49, 0.69))
	var colour := Color(tint.x, tint.y, tint.z)
	var core := SphereMesh.new()
	core.radius = float(entry.get("radius_m", 1.3))
	core.height = 2.0 * core.radius
	var fire := StandardMaterial3D.new()
	fire.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	fire.albedo_color = colour.lerp(Color.WHITE, 0.6)
	core.material = fire
	var glow := QuadMesh.new()
	glow.size = Vector2.ONE * 2.0 * float(entry.get("halo_m", 3.5))
	var fall := Gradient.new()
	fall.set_color(0, colour)
	fall.set_color(1, Color.BLACK)
	fall.add_point(0.4, colour * 0.45)
	fall.add_point(0.7, colour * 0.12)
	var disc := GradientTexture2D.new()
	disc.gradient = fall
	disc.fill = GradientTexture2D.FILL_RADIAL
	disc.fill_from = Vector2(0.5, 0.5)
	disc.fill_to = Vector2(1.0, 0.5)
	var light := StandardMaterial3D.new()
	light.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	light.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	light.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	light.albedo_texture = disc
	glow.material = light
	for mesh: Mesh in [core, glow]:
		var drawn := MeshInstance3D.new()
		drawn.mesh = mesh
		drawn.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_stage.add_child(drawn)
		drawn.position = _vec(entry.get("at"), Vector3.ZERO)


func _add_line(entry: Dictionary) -> void:
	var tint: Vector3 = _vec(entry.get("colour"), Vector3(1.0, 0.7, 0.2))
	var ink := StandardMaterial3D.new()
	ink.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ink.no_depth_test = true
	ink.albedo_color = Color(tint.x, tint.y, tint.z)
	var line := ImmediateMesh.new()
	line.surface_begin(Mesh.PRIMITIVE_LINE_STRIP, ink)
	for point: Variant in entry.get("points", []):
		line.surface_add_vertex(_vec(point, Vector3.ZERO))
	line.surface_end()
	var drawn := MeshInstance3D.new()
	drawn.mesh = line
	_stage.add_child(drawn)


func _on_frame() -> void:
	if _index < 0 or _index >= shots.size():
		return
	_frame += 1
	_camera.make_current()
	if _frame < int(options["settle"]):
		return
	var shot: Dictionary = shots[_index]
	var path: String = "%s/%s.png" % [options["out"], String(shot.get("name", "shot_%d" % _index))]
	get_viewport().get_texture().get_image().save_png(path)
	print("[crab sheet] %s -> %s" % [shot.get("name", ""), path])
	_next()
