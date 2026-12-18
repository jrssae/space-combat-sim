extends Node
## Photographs the Babylon 5 station for the maintainer's look sheet (M7-T04): the game's main scene with the station at its
## place, the drum held still so the Cobra arms stay where the shots expect them, the key star turned to light the hull from over
## the camera's shoulder; one shot per view (`StationSheetViews.VIEWS`: 50 m off a Cobra bay and off the docking aperture, 200 m off
## a band, 1 km, then 10 and 100 km by `far view`). Each shot saves its frame and prints the `render` provider's numbers. Before the
## game loads, the station's two pieces are loaded alone to read what their maps take on the GPU (the card's VRAM before and after,
## and the textures' own bytes).
##
## Arguments after `--`: out=<dir> settle=<frames>. Run by scripts/station_sheet.sh on the real renderer.

const SYSFS_VRAM: String = "/sys/class/drm/card1/device/mem_info_vram_used"
const LIT_LIGHT: Vector3 = Vector3(0.3, -0.35, -1.0)  # camera frame: over the camera's left shoulder, as the look sheets
## The marker colours (M7-T05), by what a hardpoint is: the grid's kinds as T02's sheet drew them, then the rest.
const MARKER_COLOURS: Dictionary = {
	"light_pulse": Color("#FF8C1A"), "heavy_cannon": Color("#E02020"), "interceptor": Color("#20C8F0"),
	"bay_release": Color("#FFE040"), "bay_rail": Color("#A08020"), "approach": Color("#FF40FF"),
	"cargo_hold": Color("#00E0A0"), "cargo_path": Color("#B0FFE8"), "cargo_bay": Color("#E0281A"), "main_docking_bay": Color("#FF2A1A"),
	"beacon": Color("#FF60C0"), "running": Color("#FFFFFF"), "ring": Color("#C0C0FF"), "bay": Color("#FFA860"),
	"aperture": Color("#FF2A1A"), "tour": Color("#40FF60"),
}

var main: Main
var options: Dictionary = {"out": "user://", "settle": "90", "views": "", "detail": ""}
var _views: Array = StationSheetViews.VIEWS
var _index: int = -1
var _frame: int = 0
var _station: Station = null
var _door_leaves: StationDoorLeaves = null
var _origin_z: float = 4000.0
var _timed_us: int = 0  # when the timed frames of this shot began
var _markers: Array[Dictionary] = []  # each marker node and its size against the view's marker radius
const TIMED_FRAMES: int = 60  # the last frames before each capture, timed for a steady frame rate
## The live sequence (`t25seq`): where its camera stands, the time scale it runs at, and the most frames a stage may wait.
const LIVE_SHOT: Dictionary = {"at": Vector3(150.0, 55.0, 150.0), "aim": Vector3(0.0, 0.0, 470.0), "fov": 48.0}
const LIVE_SPEED: float = 4.0
const LIVE_LIMIT_FRAMES: int = 6000
var _live: bool = false


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	_views = StationSheetViews.VIEW_SETS.get(String(options["views"]), StationSheetViews.VIEWS)
	if not String(options["detail"]).is_empty():  # the texture set to shoot (M7-T24), before any map loads
		Settings.set_value(&"texture_detail", StringName(options["detail"]))
	await _measure_maps()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_start.call_deferred, CONNECT_ONE_SHOT)


# What the station's maps take: the card's VRAM before and after the two pieces load (textures upload on load), and the bytes of
# every map as imported (compressed, with mipmaps).
func _measure_maps() -> void:
	var before: int = _vram_bytes()
	var manifest: Dictionary = MeshAssets.read_manifest(StationStandin.ASSET_ID)
	var dir: String = ShipSpec.ASSET_ROOT.path_join(StationStandin.ASSET_ID)
	var held: Array[Mesh] = []
	var bytes: int = 0
	var seen: Dictionary = {}
	# Loaded by path, so the sheet also runs on a build from before the station hull material (a before-and-after copy).
	var hull_path: String = "res://src/rendering/station_hull_material.gd"
	var hull: GDScript = load(hull_path) as GDScript if ResourceLoader.exists(hull_path) else null
	for piece: String in ["drum", "frame"]:
		var entry: Dictionary = (manifest.get("pieces", {}) as Dictionary).get(piece, {})
		held.append(MeshAssets.load_textured(dir, entry.get("mesh", {})))
		for surface: Dictionary in (entry.get("mesh", {}) as Dictionary).get("surfaces", []):
			var files: Array = [surface.get("albedo"), surface.get("normal"), surface.get("orm"), surface.get("emissive")]
			var detail: Dictionary = surface.get("world_detail", {})
			if hull != null and hull.wants(surface):  # the station hull's maps in the set in use (M7-T24)
				files = []
				for key: String in hull.ATLAS_KEYS + hull.TILE_KEYS:
					files.append(hull.map_file(surface, key))
				files.append(surface.get("emissive"))
			else:
				files += [detail.get("albedo"), detail.get("normal")]
			for file: Variant in files:
				if file == null or seen.has(file):
					continue
				seen[file] = true
				var texture: Texture2D = load(dir.path_join(String(file))) as Texture2D
				if texture != null:
					var image: Image = texture.get_image()
					bytes += image.get_data().size()
					print("[station_sheet] map %s: %dx%d format %d mipmaps %s, %.1f MB" % [file, image.get_width(), image.get_height(),
							image.get_format(), image.has_mipmaps(), image.get_data().size() / 1048576.0])
	await get_tree().process_frame
	await get_tree().process_frame
	var after: int = _vram_bytes()
	print("[station_sheet] maps %.1f MB as imported; card VRAM %.1f -> %.1f MB (+%.1f MB) loading both pieces" % [bytes / 1048576.0,
			before / 1048576.0, after / 1048576.0, (after - before) / 1048576.0])
	held.clear()


func _vram_bytes() -> int:
	var file: FileAccess = FileAccess.open(SYSFS_VRAM, FileAccess.READ)
	return int(file.get_line().strip_edges()) if file != null else -1  # sysfs gives no length, so a line, not the whole text


func _start() -> void:
	for line: String in ["god on", "wave stop", "despawn all", "flare off", "fps off"]:
		_run(line)
	var hud: Node = main.get_node_or_null(^"Hud")
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = false
	if main.overlay != null:
		main.overlay.visible = false
	main.ship.visible = false
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	if main.far_props.station == null:
		_run("far station")
	_station = main.far_props.station
	if _station == null:
		print("[station_sheet] the station is not generated")
		get_tree().quit(1)
		return
	_origin_z = float((MeshAssets.read_manifest(StationStandin.ASSET_ID).get("centroid_offset", [0.0, 0.0, 4000.0]) as Array)[2])
	_station.set_spinning(false)  # the arms stay where the shots expect them
	_station.set_drum_angle(0.0)
	_station.set_process(false)
	if String(options["views"]) == "markers":
		_build_markers()
	if main.space_environment != null:
		main.space_environment.hold_key_star(true)
	get_tree().process_frame.connect(_on_frame)
	_next()


func _run(line: String) -> void:
	for result: ConsoleResult in DebugConsole.registry.execute(line):
		if not result.ok:
			print("[station_sheet] console error on '%s': %s" % [line, "; ".join(result.lines)])


# The station frame's point as an offset in the station node's own frame (the asset's origin sits `_origin_z` aft of the bow).
func _local(p: Vector3) -> Array[float]:
	return [p.x, p.y, p.z - _origin_z]


func _next() -> void:
	_index += 1
	_frame = 0
	if _index >= _views.size():
		get_tree().quit(0)
		return
	var view: Dictionary = _views[_index]
	for marker: Dictionary in _markers:
		(marker["node"] as Node3D).scale = Vector3.ONE * float(marker["size"]) * float(view.get("markers", 1.0))
	if view.has("lights"):  # M7-T18's A/B: the station's exterior lights off (today) or on
		_run("station_lights %s" % view["lights"])
	if view.has("doors"):
		_set_doors(view["doors"] as Array)
	else:
		_open_door(int(view.get("open_door", 0)))
	_set_airlock(String(view.get("airlock", "")))
	if bool(view.get("live", false)):
		_go_live(view)
		return
	if view.has("far"):
		_run("far view station %s" % view["far"])
		return
	var key: Dictionary = {"position": {"actor": "station", "offset": _local(view["at"])},
			"look_at": {"actor": "station", "offset": _local(view["aim"])}, "fov": view["fov"]}
	if view.has("up"):  # a view rolled to match a reference's framing (M7-T24)
		var up: Vector3 = view["up"]
		key["up"] = {"actor": "station", "direction": [up.x, up.y, up.z]}
	var made: Dictionary = CinematicShot.from_dict(StringName(view["name"]), {"keys": [key.merged({"t": 0.0}), key.merged({"t": 3600.0})]})
	main.camera_rig.play_shot(made["shot"], _pose, _origin_to_local)


# The main docking bay's doors held open or shut for a static view (M7-T25), at once; "" leaves them to the traffic.
func _set_airlock(how: String) -> void:
	var lock: StationAirlock = _station.airlock if is_instance_valid(_station) else null
	if lock == null or _live:
		return
	lock.doors.mode = {"open": AirlockDoors.Mode.OPEN, "shut": AirlockDoors.Mode.SHUT}.get(how, AirlockDoors.Mode.AUTO)
	lock.doors.fraction = 1.0 if how == "open" else 0.0
	lock.leaves.set_offset(lock.open_m * lock.doors.fraction)


# The live sequence's stage: the station turning and the traffic flying at `LIVE_SPEED`, the camera beside the lane.
func _go_live(view: Dictionary) -> void:
	if not _live:
		_live = true
		_station.set_spinning(true)
		_station.set_process(true)
		Engine.physics_ticks_per_second = roundi(60.0 * LIVE_SPEED)
		Engine.time_scale = LIVE_SPEED
		Engine.max_physics_steps_per_frame = maxi(Engine.max_physics_steps_per_frame, roundi(LIVE_SPEED))
		var key: Dictionary = {"position": {"actor": "station", "offset": _local(LIVE_SHOT["at"])},
				"look_at": {"actor": "station", "offset": _local(LIVE_SHOT["aim"])}, "fov": LIVE_SHOT["fov"]}
		var made: Dictionary = CinematicShot.from_dict(&"t25seq", {"keys": [key.merged({"t": 0.0}), key.merged({"t": 36000.0})]})
		main.camera_rig.play_shot(made["shot"], _pose, _origin_to_local)
	if view.has("run"):
		_run(String(view["run"]))


# Whether a live stage has come: the traffic's last ship this deep past the doors' plane (or this far out), the doors this far
# open or shut, or the docked ship gone behind shut doors.
func _live_ready(view: Dictionary) -> bool:
	var lock: StationAirlock = _station.airlock
	var c: Combatant = main.traffic.last_ship() if main.traffic != null else null
	var depth: float = NAN
	if c != null and is_instance_valid(c.ship) and c.ship.is_inside_tree():
		depth = lock.depth_of(_station.to_local(c.ship.global_position))
	if view.has("depth_ge"):
		return not is_nan(depth) and depth >= float(view["depth_ge"])
	if view.has("depth_le"):
		return not is_nan(depth) and depth <= float(view["depth_le"])
	if view.has("doors_closing_le"):
		return not lock.doors.wants_open() and lock.doors.fraction <= float(view["doors_closing_le"])
	if view.has("doors_opening_ge"):
		return lock.doors.wants_open() and lock.doors.fraction >= float(view["doors_opening_ge"])
	if view.has("docked"):
		return main.traffic.docked_count > 0 and lock.doors.is_shut()
	if view.has("doors_shut_after"):
		return lock.doors.is_shut() and not is_nan(depth) and depth < -100.0
	return true


func _pose(actor: String) -> Variant:
	return _station.global_transform if actor == "station" and is_instance_valid(_station) else null


func _origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return main.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], main.world.origin.system_id))


func _light_from_camera() -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	var star: DirectionalLight3D = main.space_environment.key_star if main.space_environment != null else null
	if camera == null or star == null:
		return
	var direction: Vector3 = (camera.global_basis * LIT_LIGHT).normalized()
	var view: Dictionary = _views[_index]
	star.visible = not bool(view.get("night", false))  # the night side: no sun, the station's own lights only
	if view.get("sun", "") == "aft":
		# Sunlight from astern grazes the bay's walls and misses its frames, so the red they give off is what shows (no light here
		# casts shadows, so a sun ahead would light the tunnel's depths).
		direction = (_station.global_basis * Vector3(0.15, -0.2, -1.0)).normalized()
	if view.has("glint"):
		# Light that leaves the surface toward the camera: the mirror of the camera's direction about the surface's normal.
		var glint: Array = view["glint"]
		var at: Vector3 = glint[0]
		var point: Vector3 = _station.to_global(Vector3(at.x, at.y, at.z - _origin_z))
		var normal: Vector3 = (_station.global_basis * (glint[1] as Vector3)).normalized()
		var to_camera: Vector3 = (camera.global_position - point).normalized()
		direction = -(2.0 * normal.dot(to_camera) * normal - to_camera).normalized()
	var up: Vector3 = camera.global_basis.y if absf(direction.dot(camera.global_basis.y)) < 0.99 else camera.global_basis.x
	star.global_transform = Transform3D(Basis.looking_at(direction, up), star.global_position)


func _on_frame() -> void:
	if _index < 0 or _index >= _views.size():
		return
	_light_from_camera()
	if _live:
		_frame += 1
		if _live_ready(_views[_index]) or _frame >= LIVE_LIMIT_FRAMES:
			_capture(String(_views[_index]["name"]), Engine.get_frames_per_second())
			_next()
		return
	_station.drum_pivot.basis = Basis.IDENTITY  # held at rest every frame: the arms stay where the shots expect them
	_frame += 1
	if _frame == int(options["settle"]) - TIMED_FRAMES:
		_timed_us = Time.get_ticks_usec()
	if _frame < int(options["settle"]):
		return
	_capture(String(_views[_index]["name"]), TIMED_FRAMES / maxf((Time.get_ticks_usec() - _timed_us) / 1e6, 1e-6))
	_next()


# Saves the frame as the view `name` and prints the `render` provider's numbers.
func _capture(name: String, steady_fps: float) -> void:
	var camera: Camera3D = get_viewport().get_camera_3d()
	print("[station_sheet] %s: camera %s at %s, station at %s" % [name, camera.get_path() if camera != null else "none",
			camera.global_position if camera != null else Vector3.ZERO, _station.global_position])
	var image: Image = get_viewport().get_texture().get_image()
	var path: String = "%s/station_%s.png" % [options["out"], name]
	image.save_png(path)
	var stats: Array[String] = []
	for key: String in ["renderer", "fps", "draw_calls", "triangles", "vram_mb", "gpu_ms"]:
		stats.append("%s=%s" % [key, str(DebugConsole.registry.read("render.%s" % key).get("value", "?"))])
	stats.append("light_slots=%s" % str(DebugConsole.registry.read("lights.active").get("value", "?")))
	print("[station_sheet] %s: %s steady_fps=%.0f card_vram_mb=%.0f station_meshes_shown=%d -> %s" % [name, " ".join(stats), steady_fps,
			_vram_bytes() / 1048576.0, _shown(_station), path])


# Slides door `number`'s two leaves back on every arm (0 shuts them all), as a launch would.
func _open_door(number: int) -> void:
	var shares: Array = []
	for n: int in range(1, 7):
		shares.append(1.0 if n == number else 0.0)
	_set_doors(shares)


# Each door of every arm slid open by its share in `shares` (door 1 first; 0 shut to 1 open).
func _set_doors(shares: Array) -> void:
	if _door_leaves == null:
		_door_leaves = StationDoorLeaves.find(_station.drum_piece, _station.hardpoints)
	for bay: Dictionary in _station.hardpoints.cobra_bays:
		var number: int = int(bay["door_number"])
		_door_leaves.set_open(String(bay["name"]), smoothstep(0.0, 1.0, float(shares[number - 1])) if number <= shares.size() else 0.0)


# Every hardpoint as a small unlit ball on the piece that carries it, coloured by kind (M7-T05's marker sheet).
func _build_markers() -> void:
	var hp: StationHardpoints = StationHardpoints.from_manifest(MeshAssets.read_manifest(StationStandin.ASSET_ID))
	if not hp.valid:
		print("[station_sheet] hardpoints: %s" % hp.error)
		return
	var layout_error: String = hp.use_grid_layout(StationStandin.ASSET_ID)
	if not layout_error.is_empty():
		print("[station_sheet] grid mounts: %s" % layout_error)
	for m: Dictionary in hp.grid_mounts:
		_marker(m["body"], m["position"], m["kind"], 1.0)
	for b: Dictionary in hp.cobra_bays:
		_marker(b["body"], b["rail_start"], "bay_rail", 0.4)
	for p: Vector3 in hp.main_docking_bay["main_docking_bay_path"]:
		_marker(hp.main_docking_bay["body"], p, "approach", 0.8)
	for p: Vector3 in hp.cargo_bay["cargo_bay_path"]:
		_marker(hp.cargo_bay["body"], p, "cargo_path", 0.8)
	_marker(hp.cargo_bay["body"], hp.cargo_bay["cargo_bay_hold"], "cargo_hold", 1.4)
	for b: Dictionary in hp.cobra_bays:
		_marker(b["body"], b["release"], "bay_release", 0.4)
	for light: Dictionary in hp.lights:
		_marker(light["body"], light["position"], light["kind"], 0.5)
	for t: Dictionary in hp.tour_points:
		_marker(t["body"], t["position"], "tour", 1.0)
	print("[station_sheet] markers: %d mounts, %d bays, %d lights, %d tour points" % [hp.grid_mounts.size(), hp.cobra_bays.size(),
			hp.lights.size(), hp.tour_points.size()])


func _marker(body: String, at: Vector3, kind: String, size: float) -> void:
	var node := MeshInstance3D.new()
	var ball := SphereMesh.new()
	ball.radius = 1.0
	ball.height = 2.0
	ball.radial_segments = 12
	ball.rings = 6
	var material := StandardMaterial3D.new()
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	material.albedo_color = MARKER_COLOURS.get(kind, Color.WHITE)
	ball.material = material
	node.mesh = ball
	node.position = at
	(_station.drum_pivot if body == StationHardpoints.DRUM else _station as Node3D).add_child(node)
	_markers.append({"node": node, "size": size})


# The station's meshes drawn now (sections, props, the dot), for the cost readout.
func _shown(node: Node) -> int:
	var count: int = 1 if node is GeometryInstance3D and (node as GeometryInstance3D).is_visible_in_tree() else 0
	for child: Node in node.get_children():
		count += _shown(child)
	return count
