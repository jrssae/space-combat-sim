extends Node
## Measures and photographs one of the Babylon 5 models (scripts/station_ab.sh runs it once a model): the game's main scene at
## the combat sandbox's fixed epoch, no waves, traffic, bots or HUD, the drum held at angle 0 and the sun held from one side of the
## station, so every model is seen alike. The camera goes through `StationAbViews.samples`; each prints one line and goes into
## <out>/<model>.json, each `shot` also into <out>/<model>_<name>.png.
##
## A model whose pieces exist but whose collision or hardpoints do not yet is drawn alone (its two pieces, no grid, lights or
## bodies) and marked `visuals only`; one that is not generated writes why and measures nothing.
##
## Arguments after `--`: out=<dir> model=<a StationModel name> settle=<frames> frames=<frames>.

## Where the light goes, in the station's frame: from starboard, above and ahead, the side every view looks from.
const SUN_TRAVELS: Vector3 = Vector3(-0.7, -0.45, 0.6)
const QUIET: Array[String] = ["god on", "wave stop", "despawn all", "camera chase", "flare off", "fps off", "traffic auto off",
		"traffic clear", "bots hide", "pods hide"]

var main: Main
var options: Dictionary = {"out": "", "model": "procgen", "settle": "60", "frames": "120"}
var _asset_id: String = ""
var _station: Node3D = null
var _result: Dictionary = {}
var _samples: Array[Dictionary] = []
var _index: int = -1
var _frame: int = 0
var _last_usec: int = 0
var _frame_ms := PackedFloat64Array()
var _gpu_ms := PackedFloat64Array()
var _draws := PackedFloat64Array()
var _tris := PackedFloat64Array()


func _ready() -> void:
	for arg: String in OS.get_cmdline_user_args():
		var pair: PackedStringArray = arg.split("=", true, 1)
		if pair.size() == 2:
			options[pair[0]] = pair[1]
	var model := StringName(options["model"])
	_asset_id = StationModel.id_of(model)
	_result = {"model": String(model), "asset_id": _asset_id, "problem": "", "samples": []}
	var manifest: Dictionary = MeshAssets.read_manifest(_asset_id)
	var pieces: Dictionary = manifest.get("pieces", {})
	if not pieces.has("drum") or not pieces.has("frame"):
		_result["problem"] = StationModel.problem(_asset_id)
		_finish()
		return
	Settings.set_value(StationModel.SETTING, model)
	Settings.set_value(&"adaptive_resolution", false)
	Settings.set_value(&"upscaler", &"native")
	Settings.set_value(&"scenario", &"combat_sandbox")
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.waves_auto_start = false
	main.input_source = FakeInputSource.new()
	get_tree().root.add_child.call_deferred(main)
	get_tree().set_deferred(&"current_scene", main)
	main.ready.connect(_start.bind(manifest).call_deferred, CONNECT_ONE_SHOT)


func _start(manifest: Dictionary) -> void:
	for line: String in QUIET:
		for result: ConsoleResult in DebugConsole.registry.execute(line):
			if not result.ok:
				print("[station_ab] console error on '%s': %s" % [line, "; ".join(result.lines)])
	var hud: Node = main.get_node_or_null(^"Hud")
	if hud is CanvasLayer:
		(hud as CanvasLayer).visible = false
	if main.overlay != null:
		main.overlay.visible = false
	main.ship.visible = false
	_result["problem"] = _place(manifest)
	if _station == null:
		_finish()
		return
	if main.space_environment != null:
		main.space_environment.hold_key_star(true)
	main.world.return_home()
	var views: StationAbViews = StationAbViews.make(manifest, _hull_points())
	var planned: Array[Dictionary] = views.samples()
	_samples = [planned[0].merged({"name": "no_station", "kind": "empty", "hull_m": 0.0}, true)]
	_samples.append_array(planned)
	_result.merge({"length_m": float(manifest.get("length_m", views.box.size.z)), "aim_from": "hardpoints" if views.from_hardpoints else "piece boxes",
			"visuals_only": not (_station is Station), "renderer": DebugConsole.registry.read("render.renderer")["value"],
			"gpu": DebugConsole.registry.read("render.gpu")["value"], "epoch_s": main.world.epoch_s,
			"resolution": "%dx%d" % [get_viewport().get_visible_rect().size.x, get_viewport().get_visible_rect().size.y]})
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	get_tree().process_frame.connect(_on_frame)
	_next()


# The model under test in `_station`, drum still: the game's own station, or its bare pieces. Returns what is missing, or "".
func _place(manifest: Dictionary) -> String:
	var why: String = StationModel.problem(_asset_id)
	var host: FarPropHost = main.far_props
	if why.is_empty():
		if host.station == null:
			host.toggle_station()
		if host.station == null or host.station.asset_id != _asset_id:
			return "the game did not build %s" % _asset_id
		host.station.set_drum_angle(0.0)  # first: a stopped drum holds the angle it has
		host.station.set_spinning(false)
		_station = host.station
		return ""
	if host.station != null:
		host.toggle_station()
	var dir: String = ShipSpec.ASSET_ROOT.path_join(_asset_id)
	var root := Node3D.new()
	var visuals: Array[Node3D] = []
	for piece_name: String in ["frame", "drum"]:
		var entry: Dictionary = (manifest["pieces"] as Dictionary)[piece_name]
		var piece := RenderPiece.new()
		piece.build(dir, entry)
		var pivot: Array = entry.get("pivot", [0.0, 0.0, 0.0])
		piece.position = Vector3(pivot[0], pivot[1], pivot[2])
		root.add_child(piece)
		visuals.append(piece)
	root.add_to_group(WorldFrame.ANCHORED_GROUP)
	FarProp.attach(root, visuals, manifest.get("far", {}), FarProp.albedo_of(manifest), FarPropHost.STATION_RANGE_M, "STATION")
	var at: UniversePos = host.station_place
	main.world.spawn(root, at if at != null else UniversePos.new(0.0, 0.0, 0.0, main.world.origin.system_id))
	_station = root
	return why


# The drawn pieces' vertices in the station's frame, thinned to `StationAbViews.MAX_POINTS`.
func _hull_points() -> PackedVector3Array:
	var all := PackedVector3Array()
	var to_station: Transform3D = _station.global_transform.affine_inverse()
	for piece: Node in _station.find_children("*", "Node3D", true, false):
		if not piece is RenderPiece:
			continue
		for node: Node in piece.find_children("*", "MeshInstance3D", true, false):
			var mesh: Mesh = (node as MeshInstance3D).mesh
			var pose: Transform3D = to_station * (node as MeshInstance3D).global_transform
			for i: int in mesh.get_surface_count() if mesh != null else 0:
				all.append_array(pose * (mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX] as PackedVector3Array))
	var step: int = maxi(ceili(float(all.size()) / StationAbViews.MAX_POINTS), 1)
	var out := PackedVector3Array()
	for i: int in range(0, all.size(), step):
		out.append(all[i])
	return out


func _next() -> void:
	_index += 1
	_frame = 0
	for series: PackedFloat64Array in [_frame_ms, _gpu_ms, _draws, _tris]:
		series.clear()
	if _index >= _samples.size():
		_finish()
		return
	var sample: Dictionary = _samples[_index]
	_station.visible = sample["kind"] != "empty"
	var at: Vector3 = sample["at"]
	var aim: Vector3 = sample["aim"]
	var key: Dictionary = {"position": {"actor": "station", "offset": [at.x, at.y, at.z]},
			"look_at": {"actor": "station", "offset": [aim.x, aim.y, aim.z]}, "fov": StationAbViews.FOV_DEG}
	var made: Dictionary = CinematicShot.from_dict(&"station_ab", {"keys": [key.merged({"t": 0.0}), key.merged({"t": 36000.0})]})
	main.camera_rig.play_shot(made["shot"], _pose, _origin_to_local)
	main.letterbox.shown = false


func _pose(actor: String) -> Variant:
	return _station.global_transform if actor == "station" and is_instance_valid(_station) else null


func _origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return main.world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], main.world.origin.system_id))


func _on_frame() -> void:
	if _index < 0 or _index >= _samples.size():
		return
	if main.space_environment != null:
		var star: DirectionalLight3D = main.space_environment.key_star
		star.global_basis = Basis.looking_at((_station.global_basis * SUN_TRAVELS).normalized(), _station.global_basis.y)
		var space: ScaledSpace = main.space_environment.scaled_space
		var disc: MeshInstance3D = space.sphere_of(space.star_id())
		if disc != null:
			disc.layers = 0  # the light is held elsewhere, so the star's disc would only hang beside the hull
	_frame += 1
	var now: int = Time.get_ticks_usec()
	if _frame > int(options["settle"]):
		_frame_ms.append(float(now - _last_usec) / 1000.0)
		_gpu_ms.append(RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid()))
		_draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		_tris.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	_last_usec = now
	if _frame >= int(options["settle"]) + int(options["frames"]):
		_record()
		_next()


func _record() -> void:
	var sample: Dictionary = _samples[_index]
	var row: Dictionary = {"name": sample["name"], "kind": sample["kind"], "hull_m": sample["hull_m"], "frame_ms": _mean(_frame_ms),
			"worst_ms": _worst(_frame_ms), "gpu_ms": _mean(_gpu_ms), "draw_calls": _mean(_draws), "triangles": _mean(_tris),
			"video_mb": Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576.0,
			"texture_mb": Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED) / 1048576.0}
	if sample["kind"] == "shot":
		var file: String = "%s_%s.png" % [options["model"], sample["name"]]
		get_viewport().get_texture().get_image().save_png(String(options["out"]).path_join(file))
		row["shot"] = file
	(_result["samples"] as Array).append(row)
	print("[station_ab] %s %s: %.0f m off the hull, frame %.2f ms, worst %.2f ms, gpu %.2f ms, draw calls %.0f, triangles %.0f, video %.0f MB" % [
			options["model"], row["name"], row["hull_m"], row["frame_ms"], row["worst_ms"], row["gpu_ms"], row["draw_calls"],
			row["triangles"], row["video_mb"]])


func _finish() -> void:
	if not String(_result["problem"]).is_empty():
		print("[station_ab] %s (%s): %s" % [options["model"], _asset_id, _result["problem"]])
	var file := FileAccess.open(String(options["out"]).path_join("%s.json" % options["model"]), FileAccess.WRITE)
	file.store_string(JSON.stringify(_result, " "))
	file.close()
	get_tree().quit()


static func _mean(values: PackedFloat64Array) -> float:
	var sum: float = 0.0
	for v: float in values:
		sum += v
	return sum / maxf(values.size(), 1.0)


static func _worst(values: PackedFloat64Array) -> float:
	var most: float = 0.0
	for v: float in values:
		most = maxf(most, v)
	return most
