extends Node
## Scratch-only (M10.5-T03): swaps a capital's hull for the 2x/3x mesh or a Godotite LOD, near the camera only if asked.

var _pairs: Array[Dictionary] = []  # {lod, mesh_node, piece}
var _near_m: float = 0.0
var _spin_deg_s: float = 0.0
var _select_us: PackedFloat32Array = PackedFloat32Array()
var _lod_frame_us: PackedFloat32Array = PackedFloat32Array()
var _base_materials: Array[Material] = []


func _ready() -> void:
	DebugConsole.registry.register_command(ConsoleCommand.new(&"t105g", "dense <asset> <piece> <x> | gt <asset> <piece> <x> <near_m> | spin <deg_s> | stats",
			[ConsoleArg.string_required(&"what"), ConsoleArg.string_optional(&"a", ""), ConsoleArg.string_optional(&"b", ""),
			ConsoleArg.string_optional(&"c", ""), ConsoleArg.string_optional(&"d", "")]), _cmd, self)


func _entry(asset: String, piece: String) -> Dictionary:
	var dir := "res://assets/generated/%s" % asset
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	return {"dir": dir, "mesh": (manifest["pieces"] as Dictionary)[piece]["mesh"]}


func _cmd(args: Dictionary) -> ConsoleResult:
	match String(args["what"]):
		"dense":
			var e := _entry(args["a"], args["b"])
			var base: Mesh = MeshAssets.load_textured(e["dir"], e["mesh"])
			var dense: ArrayMesh = load("res://t105/%s_%s_%s.res" % [args["a"], args["b"], args["c"]])
			for s in dense.get_surface_count():
				dense.surface_set_material(s, base.surface_get_material(s))
			MeshAssets._cache[String(e["dir"]).path_join(String(e["mesh"]["file"]))] = dense
			return ConsoleResult.line("dense x%s in the cache" % args["c"])
		"gt":
			var e := _entry(args["a"], args["b"])
			var base: Mesh = MeshAssets.load_textured(e["dir"], e["mesh"])
			_base_materials.clear()
			for s in base.get_surface_count():
				_base_materials.append(base.surface_get_material(s))
			var t0 := Time.get_ticks_usec()
			var packed: PackedScene = load("res://t105/%s_%s_%s_gt.scn" % [args["a"], args["b"], args["c"]])
			var load_ms := (Time.get_ticks_usec() - t0) / 1000.0
			_near_m = float(args["d"])
			var n := 0
			for piece in get_tree().root.find_children("*", "RenderPiece", true, false):
				var mesh_node := piece.get_node_or_null("HullMesh") as MeshInstance3D
				if mesh_node == null:
					continue
				var lod: Node3D = packed.instantiate()
				lod.set("materials", _base_materials)
				piece.add_child(lod)
				lod.transform = mesh_node.transform
				_pairs.append({"lod": lod, "mesh_node": mesh_node, "piece": piece})
				n += 1
			return ConsoleResult.line("godotite on %d hulls, scene load %.0f ms, near %s m" % [n, load_ms, _near_m])
		"spin":
			_spin_deg_s = float(args["a"])
			return ConsoleResult.line("spin %s" % _spin_deg_s)
		"stats":
			return ConsoleResult.line(_stats())
	return ConsoleResult.failure("unknown")


func _stats() -> String:
	var clusters := 0
	var tris := 0
	var surfaces := 0
	var shown := 0
	for p in _pairs:
		var lod: Node3D = p["lod"]
		if lod.visible:
			shown += 1
			clusters += int(lod.get("drawn_clusters"))
			tris += int(lod.get("drawn_triangles"))
			surfaces += int(lod.get("drawn_surfaces"))
	var sel := 0.0
	for v in _select_us:
		sel += v
	var fr := 0.0
	for v in _lod_frame_us:
		fr += v
	var line := "T105G lods_shown=%d clusters=%d surfaces=%d tris=%d select_us_mean=%.0f lod_process_us_mean=%.0f frames=%d" % [
			shown, clusters, surfaces, tris, sel / maxf(1, _select_us.size()), fr / maxf(1, _lod_frame_us.size()), _select_us.size()]
	print(line)
	return line


func _process(delta: float) -> void:
	if _pairs.is_empty():
		return
	var cam := get_viewport().get_camera_3d()
	var t0 := Time.get_ticks_usec()
	var sel := 0
	for p in _pairs:
		var piece: Node3D = p["piece"]
		if _spin_deg_s != 0.0:
			piece.rotate_object_local(Vector3.FORWARD, deg_to_rad(_spin_deg_s) * delta)
		var lod: Node3D = p["lod"]
		var mesh_node: MeshInstance3D = p["mesh_node"]
		var near := true
		if _near_m > 0.0 and cam != null:
			var aabb := mesh_node.get_aabb()
			var local: Vector3 = mesh_node.global_transform.affine_inverse() * cam.global_position
			var clamped := local.clamp(aabb.position, aabb.end)
			near = local.distance_to(clamped) < _near_m
		if lod.visible != near:
			lod.visible = near
		if mesh_node.visible == near:
			mesh_node.visible = not near
		if near:
			sel += int(lod.get("last_select_usec"))
	_select_us.append(sel)
	_lod_frame_us.append(Time.get_ticks_usec() - t0)
