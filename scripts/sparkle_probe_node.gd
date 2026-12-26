extends Node
## Films hulls from a distance for the sparkle check (`scripts/sparkle_probe.sh`): each hull alone in the game's scene, light and tone
## mapping, drawn as the game draws it (`RenderPiece`), as large on screen as in a `SCREEN_LINES` line window at `FarMeshRange.VIEW_FOV_DEG`.
## Every view is taken `STEPS` times, moved by quarters of a pixel, and once `FINE` times finer: the true picture the steps should show.
## `tools/refview/sparkle.py` compares them. Passes tell the causes apart: the sun without its highlight, sharper mipmaps, the paint
## alone, and a black hull before a white sky, where light inside the outline is a crack.
##
## Arguments after `--`: out=<dir> ships=<asset,...> aa=<anti_aliasing> sizes=<pixels,...> asset_root=<res:// dir> passes=<name,...> glow=<on|off> guard=<on|off> lamps=<on|off>

const SCREEN_LINES: float = 1080.0
const FINE: int = 4
## The steps, in quarters of a pixel, right and down.
const STEPS: Array[Vector2i] = [Vector2i(0, 0), Vector2i(1, 2), Vector2i(2, 0), Vector2i(3, 1), Vector2i(0, 3), Vector2i(1, 1), Vector2i(2, 3), Vector2i(3, 2)]
## The ship's yaw and pitch to the camera, degrees.
const VIEWS: Array[Vector2] = [Vector2(38.0, 16.0), Vector2(98.0, -12.0), Vector2(205.0, 35.0)]
## The way the sunlight travels in the camera's frame: over the shoulder, from the side, from above, and from behind the ship.
const SUNS: Array[Vector3] = [Vector3(0.3, -0.35, -1.0), Vector3(1.0, -0.15, -0.25), Vector3(-0.1, -1.0, 0.1), Vector3(-0.5, -0.3, 0.8)]
const SETTLE: int = 12
## The wait at a new distance, s: the maps are streamed, and small ones stand in until the large ones are there.
const STREAM_S: float = 1.5

var options: Dictionary = {"out": "", "ships": "", "aa": "smaa", "sizes": "600,200,80,30", "asset_root": ShipSpec.ASSET_ROOT,
		"passes": "lit,matte,sharp,paint,sharp_paint,crack", "glow": "off", "guard": "on", "lamps": "off"}
var main: Main
var _view: SubViewport
var _camera: Camera3D
var _hull: Node3D
var _focal: float = 0.5 * SCREEN_LINES / tan(deg_to_rad(FarMeshRange.VIEW_FOV_DEG) * 0.5)
var _black: ShaderMaterial = null


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


func _start() -> void:
	for line: String in ["god on", "wave stop", "despawn all", "camera chase", "flare off", "fps off", "scaled hide", "sky stars off", "sky nebula off"]:
		DebugConsole.registry.execute(line)
	for child: Node in main.world.get_children():
		if child is Node3D:
			(child as Node3D).visible = false
	for layer: Node in main.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
	main.space_environment.hold_key_star(true)
	var root: Viewport = get_tree().root
	var environment: Environment = main.space_environment.world_environment.environment
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color.BLACK
	environment.glow_enabled = environment.glow_enabled and options["glow"] == "on"
	_view = SubViewport.new()
	_view.world_3d = root.world_3d
	_view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_view.anisotropic_filtering_level = root.anisotropic_filtering_level
	_view.mesh_lod_threshold = root.mesh_lod_threshold
	add_child(_view)
	_camera = Camera3D.new()
	_camera.cull_mask = root.get_camera_3d().cull_mask
	_view.add_child(_camera)
	_camera.make_current()
	root.disable_3d = true
	print("[sparkle] renderer %s, %s, lod threshold %.1f, aniso %d, limiter %s" % [RenderingServer.get_current_rendering_method(),
			RenderingServer.get_video_adapter_name(), root.mesh_lod_threshold, root.anisotropic_filtering_level,
			ProjectSettings.get_setting("rendering/anti_aliasing/screen_space_roughness_limiter/enabled")])
	for asset: String in String(options["ships"]).split(",", false):
		var began: int = Time.get_ticks_msec()
		var frames: int = await _film(asset)
		print("[sparkle] %s: %d frames in %.0f s" % [asset, frames, (Time.get_ticks_msec() - began) * 0.001])
	get_tree().quit()


# Every view of one hull into <out>/<asset>.raw (RGB pictures one after another) and <asset>.json (what each is).
func _film(asset: String) -> int:
	var manifest: Dictionary = MeshAssets.read_manifest(asset, options["asset_root"])
	var dir: String = String(options["asset_root"]).path_join(asset)
	_hull = Node3D.new()
	main.world.add_child(_hull)
	var box: AABB
	var swaps: Dictionary = {}
	var pieces: Dictionary = manifest.get("pieces", {"hull": manifest})
	for piece_name: String in pieces:
		var piece := RenderPiece.new()
		piece.section_shadows = false
		piece.build(dir, pieces[piece_name])
		var pivot: Array = pieces[piece_name].get("pivot", [0.0, 0.0, 0.0])
		piece.position = Vector3(pivot[0], pivot[1], pivot[2])
		_hull.add_child(piece)
		var own := AABB(piece.position + piece.bounds().position, piece.bounds().size)
		box = own if box.size == Vector3.ZERO else box.merge(own)
		for lod: Dictionary in piece.far_levels:
			var margin: float = 1.03 * FarMeshRange.margin_m(lod, FarMeshRange.Mode.AUTO)
			swaps[float(lod["from_m"]) - margin] = true
			swaps[float(lod["from_m"]) + margin] = true
	if options["lamps"] == "off":
		_lamps_off(_hull)
	var length: float = box.size[box.size.max_axis_index()]
	var tall: float = box.size.length()
	var distances: PackedFloat64Array = []
	for px: String in String(options["sizes"]).split(",", false):
		distances.append(length * _focal / float(px))
	for swap: float in swaps:
		if length * _focal / swap >= 20.0 and length * _focal / swap <= 700.0:
			distances.append(swap)
	var file := FileAccess.open("%s/%s.raw" % [options["out"], asset], FileAccess.WRITE)
	var shots: Array[Dictionary] = []
	var first_pass: String = String(options["passes"]).get_slice(",", 0)
	for distance: float in distances:
		var size: int = clampi(ceili((tall * _focal / distance + 12.0) / 8.0) * 8, 32, 1024)
		for view_index: int in VIEWS.size():
			var turn := Vector3(deg_to_rad(VIEWS[view_index].y), deg_to_rad(VIEWS[view_index].x), 0.0)
			_hull.global_transform = Transform3D(Basis.from_euler(turn), Vector3.ZERO)
			_hull.global_position = -(_hull.global_basis * box.get_center())
			for pass_name: String in String(options["passes"]).split(",", false):
				_dress(pass_name)
				if view_index == 0 and pass_name == first_pass:
					await _shoot(distance, size, Vector3i(0, 0, 1), SETTLE)
					await get_tree().create_timer(STREAM_S).timeout
				for sun: int in (1 if pass_name in ["paint", "sharp_paint", "crack"] else SUNS.size()):
					var way: Vector3 = SUNS[sun].normalized()
					main.space_environment.key_star.global_basis = Basis.looking_at(way, Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT)
					var takes: Array[Vector3i] = []  # the step and how many times finer
					for step: Vector2i in STEPS:
						takes.append(Vector3i(step.x, step.y, 1))
					if pass_name in ["lit", "paint", "crack"]:
						takes.append(Vector3i(0, 0, FINE))
					for k: int in takes.size():
						var settle: int = SETTLE if k == 0 and sun == 0 else 2 if k == 0 else 0
						var image: Image = await _shoot(distance, size, takes[k], settle)
						shots.append({"at": file.get_position(), "px": image.get_width(), "distance_m": distance, "view": view_index, "sun": sun,
								"pass": pass_name, "step": [takes[k].x, takes[k].y], "fine": takes[k].z})
						file.store_buffer(image.get_data())
				_undress()
	file.close()
	var center: Vector3 = box.get_center()
	var note: Dictionary = {"asset": asset, "asset_root": options["asset_root"], "length_m": length, "focal_px": _focal, "center": [center.x, center.y, center.z],
			"views": VIEWS.map(func(v: Vector2) -> Array: return [v.x, v.y]), "swaps_m": swaps.keys(), "shots": shots}
	FileAccess.open("%s/%s.json" % [options["out"], asset], FileAccess.WRITE).store_string(JSON.stringify(note))
	_hull.queue_free()
	await get_tree().process_frame
	return shots.size()


# The picture `take.x`, `take.y` quarter pixels aside, `take.z` times as many pixels across; `settle` frames are drawn before it.
func _shoot(distance: float, size: int, take: Vector3i, settle: int) -> Image:
	if _view.size.x != size * take.z:
		_view.size = Vector2i.ONE * size * take.z
		settle = maxi(settle, 2)
	AntiAliasingMode.apply(_view, StringName(options["aa"]) if take.z == 1 else AntiAliasingMode.OFF)
	if main.space_environment.anti_aliasing.guard_effect() != null:
		main.space_environment.anti_aliasing.guard_effect().enabled = take.z == 1 and options["guard"] == "on"
	_view.mesh_lod_threshold = get_tree().root.mesh_lod_threshold * take.z  # the finer picture draws the same level of detail
	_camera.fov = rad_to_deg(2.0 * atan(0.5 * size / _focal))
	_camera.near = distance * 0.2
	_camera.far = distance * 3.0
	var quarter: float = 0.25 * distance / _focal
	_camera.global_transform = Transform3D(Basis.IDENTITY, Vector3(-take.x * quarter, take.y * quarter, distance))
	for i: int in settle + 1:
		await RenderingServer.frame_post_draw
	var image: Image = _view.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	return image


# No lamps, windows or drives: their light is no sparkle.
func _lamps_off(root: Node) -> void:
	var dark := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGB8))
	for material: Material in _materials(root):
		if material is BaseMaterial3D:
			(material as BaseMaterial3D).emission_enabled = false
		elif material is ShaderMaterial:
			for uniform: Dictionary in (material as ShaderMaterial).shader.get_shader_uniform_list():
				if uniform["name"] in ["emission_energy", "glow_energy"]:
					(material as ShaderMaterial).set_shader_parameter(uniform["name"], 0.0)
				elif uniform["name"] == "emissive_map":
					(material as ShaderMaterial).set_shader_parameter(uniform["name"], dark)


func _nodes(root: Node) -> Array[Node]:
	return root.find_children("*", "GeometryInstance3D", true, false)


func _materials(root: Node) -> Array[Material]:
	var out: Array[Material] = []
	for node: Node in _nodes(root):
		var mesh: Mesh = null
		if node is MeshInstance3D:
			mesh = (node as MeshInstance3D).mesh
		elif node is MultiMeshInstance3D:
			mesh = (node as MultiMeshInstance3D).multimesh.mesh
		for i: int in mesh.get_surface_count() if mesh != null else 0:
			var material: Material = (node as MeshInstance3D).get_active_material(i) if node is MeshInstance3D else mesh.surface_get_material(i)
			if material != null and not out.has(material):
				out.append(material)
	return out


func _dress(pass_name: String) -> void:
	match pass_name:
		"matte":
			main.space_environment.key_star.light_specular = 0.0
		"sharp":
			_view.texture_mipmap_bias = -2.0
		"sharp_paint":
			_view.texture_mipmap_bias = -2.0
			_view.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		"paint":
			_view.debug_draw = Viewport.DEBUG_DRAW_UNSHADED
		"crack":
			if _black == null:
				_black = ShaderMaterial.new()
				_black.shader = Shader.new()
				_black.shader.code = "shader_type spatial;\nrender_mode unshaded;\nvoid fragment() { ALBEDO = vec3(0.0); }\n"
			main.space_environment.world_environment.environment.background_color = Color.WHITE
			for node: Node in _nodes(_hull):
				(node as GeometryInstance3D).material_override = _black


func _undress() -> void:
	main.space_environment.key_star.light_specular = 1.0
	main.space_environment.world_environment.environment.background_color = Color.BLACK
	_view.texture_mipmap_bias = 0.0
	_view.debug_draw = Viewport.DEBUG_DRAW_DISABLED
	for node: Node in _nodes(_hull):
		(node as GeometryInstance3D).material_override = null
