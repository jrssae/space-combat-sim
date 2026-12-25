extends Node
## Photographs the Victory for its look sheet in the game's own renderer: the main scene with its sky, star and post-processing, the
## scenario's ships hidden, and for each shot a stage of hulls, a camera and the star's direction read from a JSON file. The sheets are
## laid out from the shots afterwards.
##
## Arguments after `--`: out=<dir> settle=<frames> shots=<json file> scenario=<name>
## The file: [{"name", "camera": {"eye", "target", "up", "fov"}, "sun": [x, y, z] (the way the light travels), "planet": true (the
## scenario's planet stands behind the target), "toward": [x, y, z] (or the camera looks this way in its sky), "ambient": level,
## "ships": [{"sheen": {} (sheen numbers to try in place of the build's), "maps": {"albedo": file} (maps to try), "asset", "at", "turn_deg" (yaw, pitch, roll), "far": true (its far mesh), "turrets": 0 to 1 (its turrets, that far
## raised), "aim": [azimuth, elevation], "arc_lines": true (a line from each), "engines": level, "beam_lines": true (the fixed beams' and
## the big gun's, and how far a beam swings), "centre": [x, y, z] (where the hull's own origin lies in the frame it was drawn in),
## "game": true (a capital as the game builds it, held still, with "doors": 0 to 1 (its bays' doors, that far open) and "aboard": how many of its
## fighters stand in their places), "inside": true (a craft in a hall, out of the sun's light), "folded": true (its wings folded)}]}]

## The level the engines keep while the ship coasts, and how long their tail is against another ship's.
const IDLE: float = 0.2
const TAIL: float = 0.6

var main: Main
var options: Dictionary = {"out": "", "settle": "40", "shots": "", "scenario": ""}
var shots: Array = []
var _index: int = -1
var _frame: int = 0
var _camera: Camera3D
var _stage: Node3D
var _look: LookScene
var _origin: Vector3 = Vector3.ZERO
var _tried_maps: Dictionary[String, ImageTexture] = {}
var _in_game: Dictionary[String, CapitalShip] = {}  # by type, kept from shot to shot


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
		print("[victory sheet] %s%s: %s" % ["" if result.ok else "console error on ", line, "; ".join(result.lines)])


static func _vec(value: Variant, fallback: Vector3) -> Vector3:
	if value is Array and (value as Array).size() == 3:
		return Vector3(float(value[0]), float(value[1]), float(value[2]))
	return fallback


func _next() -> void:
	_index += 1
	_frame = 0
	if _index >= shots.size():
		print("[victory sheet] renderer %s, gpu %s" % [DebugConsole.registry.read("render.renderer")["value"],
				DebugConsole.registry.read("render.gpu")["value"]])
		get_tree().quit()
		return
	_set_up(shots[_index] as Dictionary)


func _set_up(shot: Dictionary) -> void:
	for child: Node in _stage.get_children():
		child.queue_free()
	for cap: CapitalShip in _in_game.values():
		cap.visible = false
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
	_camera.fov = float(camera.get("fov", 35.0))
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
	print("[victory sheet] planet %.2f degrees wide" % widest)
	return best


func _add_ship(entry: Dictionary) -> void:
	var asset: String = String(entry.get("asset", ""))
	if bool(entry.get("game", false)):
		_show_in_game(asset, entry)
		return
	var mesh: Mesh = MeshAssets.for_asset(asset)
	var far: bool = bool(entry.get("far", false))
	if far:
		mesh = MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(asset), FarMeshRange.lod_of(MeshAssets.read_manifest(asset)["mesh"]))
	if mesh == null:
		print("[victory sheet] %s is not generated or not imported" % asset)
		return
	if bool(entry.get("folded", false)):
		var own: Hardpoints = Hardpoints.load_file(ShipSpec.ASSET_ROOT.path_join(asset).path_join("hardpoints.json"))
		mesh = WingFold.folded_mesh(mesh, own.collision, own.raw.get("chunks", []) as Array, WingFold.of_asset(asset))
	if entry.has("sheen") or entry.has("maps"):
		mesh = _tried(mesh, entry.get("sheen", {}), entry.get("maps", {}))
	var ship := MeshInstance3D.new()
	ship.mesh = mesh
	var turn: Vector3 = _vec(entry.get("turn_deg"), Vector3.ZERO)
	var basis := Basis.from_euler(Vector3(deg_to_rad(turn.y), deg_to_rad(turn.x), deg_to_rad(turn.z)), EULER_ORDER_YXZ)
	_stage.add_child(ship)
	var hall: MeshInstance3D = null if far else MeshAssets.interior_for_asset(asset, mesh)
	if hall != null:
		ship.add_child(hall)
	ship.transform = Transform3D(basis, _vec(entry.get("at"), Vector3.ZERO))
	var path: String = ShipSpec.ASSET_ROOT.path_join(asset).path_join("hardpoints.json")
	var points: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else {}
	if not far and entry.has("turrets"):
		for mount: Dictionary in points.get("weapons", []):
			if mount.has("rig"):
				_add_turret(ship, mount, float(entry["turrets"]), entry.get("aim", [0.0, 0.0]), entry.get("arc_lines", false))
	if bool(entry.get("inside", false)):
		InteriorLight.set_inside(ship, true)
	if entry.has("engines"):
		_add_engines(ship, points.get("engines", []), float(entry["engines"]))
	if bool(entry.get("beam_lines", false)):
		for mount: Dictionary in points.get("weapons", []):
			if not mount.has("rig"):
				var from: Vector3 = _vec(mount["position"], Vector3.ZERO)
				var way: Vector3 = _vec(mount["forward"], Vector3.FORWARD)
				_line(ship, from, from + 1500.0 * way, 3.0, Color(0.2, 1.0, 0.3))
				var swing: float = deg_to_rad(float(mount.get("arc_deg", 0.0)))
				var up: Vector3 = _vec(mount["up"], Vector3.UP)
				for axis: Vector3 in [up, -up, way.cross(up), -way.cross(up)] if swing > 0.0 else []:
					_line(ship, from, from + 500.0 * way.rotated(axis, swing), 1.0, Color(0.9, 1.0, 0.3))
		var meet := Vector3.ZERO
		for seat: Dictionary in points.get("seats", []):
			if seat.has("meet"):
				meet = _vec(seat["meet"], Vector3.ZERO) - _vec(entry.get("centre"), Vector3.ZERO)
				_line(ship, _vec(seat["position"], Vector3.ZERO), meet, 5.0, Color(1.0, 0.8, 0.3))
		_line(ship, meet, meet + Vector3(0.0, 0.0, -1500.0), 12.0, Color(1.0, 0.6, 0.2))


# A copy of the hull's mesh in another sheen and with other maps (image files read as they are), to try a look before it is built.
func _tried(mesh: Mesh, sheen: Dictionary, maps: Dictionary) -> Mesh:
	var out: Mesh = mesh.duplicate() as Mesh
	for i: int in out.get_surface_count():
		var material: ShaderMaterial = out.surface_get_material(i) as ShaderMaterial
		if material == null:
			continue
		material = material.duplicate() as ShaderMaterial
		if float(sheen.get("brush", 0.0)) > 0.0:
			material.shader = HullSheenMaterial.BRUSHED
		HullSheenMaterial.apply_sheen(material, sheen)
		if not bool(sheen.get("tile", true)):
			material.set_shader_parameter(&"detail_tile_m", 0.0)
		for key: String in maps:
			var file: String = String(maps[key])
			if not _tried_maps.has(file):
				var image: Image = Image.load_from_file(file)
				image.generate_mipmaps()
				_tried_maps[file] = ImageTexture.create_from_image(image)
			material.set_shader_parameter(StringName(key + "_map"), _tried_maps[file])
		out.surface_set_material(i, material)
	return out


# One turret of the ship's model, `up` of the way raised (0 folded, 1 up), turned by `aim` (azimuth, elevation; degrees) from its rest.
func _add_turret(ship: Node3D, mount: Dictionary, up: float, aim: Array, lines: bool) -> void:
	var asset: String = String(mount["rig"])
	var rig: Dictionary = TurretRig.entry_of(asset)
	var turning: Dictionary = CapitalGunArcs.of_entry(mount)
	var axis: Vector3 = turning["axis"]
	var azimuth: float = deg_to_rad(float((turning["arc"] as Dictionary)["rest_deg"]) + float(aim[0]))
	var base := Node3D.new()
	ship.add_child(base)
	base.transform = Transform3D(CapitalGunArcs.turned(axis, turning["zero"], azimuth), _vec(mount["position"], Vector3.ZERO))
	var placed: Dictionary[String, Node3D] = {TurretRig.MOUNT: base}
	for node: Dictionary in rig["rig"]:
		var holder := Node3D.new()
		(placed[String(node["parent"])] as Node3D).add_child(holder)
		holder.position = _vec(node.get("origin"), Vector3.ZERO)
		if node.get("motion") is Dictionary:
			var motion: Dictionary = node["motion"]
			holder.basis = Basis(_vec(motion["axis"], Vector3.RIGHT), deg_to_rad(lerpf(float(motion["from_deg"]), float(motion["to_deg"]), TurretRig.share_of(motion, up))))
		if String(node["name"]) == TurretRig.PITCH:
			holder.rotation = Vector3(deg_to_rad(float(aim[1])), 0.0, 0.0)
			if lines:
				var from: Vector3 = _vec((rig["pitch_muzzles"] as Array)[0], Vector3.ZERO)
				_line(holder, from, from + Vector3(0.0, 0.0, -450.0), 5.0, Color(1.0, 0.9, 0.2))
		var part := MeshInstance3D.new()
		part.mesh = MeshAssets.section_mesh(ShipSpec.ASSET_ROOT.path_join(asset), rig.get("mesh", {}), String(node.get("file", "")))
		holder.add_child(part)
		placed[String(node["name"])] = holder


# The capital `type` as the game builds it, held where the shot wants it.
func _show_in_game(type: String, entry: Dictionary) -> void:
	if not _in_game.has(type):
		var made: CapitalShip = CapitalShip.create(StringName(type), &"isa", type, Vector3.ZERO)
		if made == null:
			print("[victory sheet] %s is not generated or not imported" % type)
			return
		main.world.spawn(made, main.world.to_universe(_origin), Basis.IDENTITY)
		made.freeze = true
		made.process_mode = Node.PROCESS_MODE_DISABLED
		made.hangar.auto = false
		_in_game[type] = made
	var cap: CapitalShip = _in_game[type]
	var turn: Vector3 = _vec(entry.get("turn_deg"), Vector3.ZERO)
	var basis := Basis.from_euler(Vector3(deg_to_rad(turn.y), deg_to_rad(turn.x), deg_to_rad(turn.z)), EULER_ORDER_YXZ)
	cap.visible = true
	cap.global_transform = _stage.global_transform * Transform3D(basis, _vec(entry.get("at"), Vector3.ZERO))
	cap.reset_physics_interpolation()
	for door: BayDoorNode in cap.bay_doors.values():
		door.hold(float(entry.get("doors", 0.0)))
	if cap.hangar.stands != null:
		cap.hangar.stands.match_stock({&"starfury_ally": int(entry.get("aboard", 12))}, {})


# The engines' light as `CapitalPlumes` draws it, all at one `level`: the idle glow with no tail, or full thrust.
func _add_engines(ship: Node3D, engines: Array, level: float) -> void:
	var lights: MultiMeshInstance3D = CapitalPlumes.stand_in()
	lights.visible = true
	lights.material_override = PlumeMeshes.capital_material(Color(0.7, 0.9, 1.8))
	lights.multimesh.instance_count = engines.size()
	lights.multimesh.visible_instance_count = engines.size()
	for i: int in engines.size():
		var engine: Dictionary = engines[i]
		var throat: Dictionary = engine["throat"]
		var length: float = float(engine["radius_m"]) * CapitalPlumes.LENGTH_PER_RADIUS * TAIL
		var basis: Basis = CapitalPlumes.seat_basis(_vec(engine["exhaust"], Vector3.BACK), _vec(engine.get("mouth_up"), Vector3.UP))
		basis = basis * Basis.from_scale(Vector3(float(throat["half_m"][0]), length, float(throat["half_m"][1])))
		lights.multimesh.set_instance_transform(i, Transform3D(basis, _vec(engine["position"], Vector3.ZERO)))
		lights.multimesh.set_instance_color(i, Color(CapitalPlumes.bell_floor(throat), float(throat["depth_m"]) / length, IDLE, level))
	lights.custom_aabb = AABB(Vector3.ONE * -4000.0, Vector3.ONE * 8000.0)
	ship.add_child(lights)


func _line(parent: Node3D, from: Vector3, to: Vector3, width: float, color: Color) -> void:
	var bar := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(width, width, from.distance_to(to))
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = color
	bar.mesh = box
	bar.material_override = paint
	bar.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(bar)
	var way: Vector3 = (to - from).normalized()
	bar.transform = Transform3D(Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.99 else Vector3.RIGHT), 0.5 * (from + to))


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
	print("[victory sheet] %s -> %s" % [shot.get("name", ""), path])
	_next()
