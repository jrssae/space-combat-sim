extends SceneTree
## Scratch-only (M10.5-T03): writes a capital hull at 2x and 3x triangles with the importer's LODs, for the Godotite comparison.
## Usage: godot --headless --path <scratch> -s t105/t105_dense.gd -- <asset_id> <piece> <target_triangles...>

const H_SHARE := 0.03  # the centroid's lift, as a share of the triangle's size: a real but sub-pixel bump at range


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var asset: String = args[0]
	var piece: String = args[1]
	var dir := "res://assets/generated/%s" % asset
	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("manifest.json")))
	var entry: Dictionary = (manifest["pieces"] as Dictionary)[piece]["mesh"]
	var scene: Node = (load(dir.path_join(String(entry["file"]))) as PackedScene).instantiate()
	var base: Mesh = null
	for n in scene.find_children("*", "MeshInstance3D", true, false):
		base = (n as MeshInstance3D).mesh
		break
	print("T105 base %s/%s file=%s surfaces=%d tris=%d lods0=%s" % [asset, piece, entry["file"], base.get_surface_count(), _tris(base), _lod_tris(base)])
	for f in args.slice(2):
		var target := int(f)
		var factor := target
		var t0 := Time.get_ticks_msec()
		var im := ImporterMesh.new()
		var share := float(target) / _tris(base)
		for s in base.get_surface_count():
			var arrays := base.surface_get_arrays(s)
			var want := int(((arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3) * share)
			while (arrays[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3 < want:
				arrays = _dense(arrays, want)
			im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, null, "s%d" % s)
		var t1 := Time.get_ticks_msec()
		im.generate_lods(60.0, 25.0, [])
		var t2 := Time.get_ticks_msec()
		var out: ArrayMesh = im.get_mesh()
		var path := "res://t105/%s_%s_%d.res" % [asset, piece, factor]
		ResourceSaver.save(out, path, ResourceSaver.FLAG_COMPRESS)
		print("T105 dense %d tris=%d lods=%s split_ms=%d lod_ms=%d bytes=%d path=%s" % [factor, _tris(out), _lod_tris(out), t1 - t0, t2 - t1,
				FileAccess.get_file_as_bytes(path).size(), path])
	quit(0)


func _tris(m: Mesh) -> int:
	var n := 0
	for s in m.get_surface_count():
		var idx = m.surface_get_arrays(s)[Mesh.ARRAY_INDEX]
		n += (idx.size() if idx != null else (m.surface_get_arrays(s)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	return n


func _lod_tris(m: Mesh) -> String:
	if not m is ArrayMesh:
		return "?"
	var am := m as ArrayMesh
	var levels: Array = []
	var rid := am.get_rid()
	for s in am.get_surface_count():
		var sd: Dictionary = RenderingServer.mesh_get_surface(rid, s)
		var lods: Array = sd.get("lods", [])
		for i in lods.size():
			if levels.size() <= i:
				levels.append(0)
			levels[i] += (lods[i]["index_data"] as PackedByteArray).size() / (4 if sd.get("vertex_count", 0) > 65535 else 2) / 3
	return str(levels)


# The largest triangles split at their lifted centroid (two more each) until the surface holds `want`; no edge moves, so no cracks.
func _dense(arrays: Array, want: int) -> Array:
	var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var idx: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array(range(verts.size()))
	var out := arrays.duplicate()
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL] if arrays[Mesh.ARRAY_NORMAL] != null else PackedVector3Array()
	var tangents: PackedFloat32Array = arrays[Mesh.ARRAY_TANGENT] if arrays[Mesh.ARRAY_TANGENT] != null else PackedFloat32Array()
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV] if arrays[Mesh.ARRAY_TEX_UV] != null else PackedVector2Array()
	var uv2: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2] if arrays[Mesh.ARRAY_TEX_UV2] != null else PackedVector2Array()
	var col: PackedColorArray = arrays[Mesh.ARRAY_COLOR] if arrays[Mesh.ARRAY_COLOR] != null else PackedColorArray()
	for c in [Mesh.ARRAY_CUSTOM0, Mesh.ARRAY_CUSTOM1, Mesh.ARRAY_CUSTOM2, Mesh.ARRAY_CUSTOM3, Mesh.ARRAY_BONES, Mesh.ARRAY_WEIGHTS]:
		if arrays[c] != null:
			push_error("T105: surface has array %d, not handled" % c)
	var areas := PackedFloat32Array()
	for t in range(0, idx.size(), 3):
		areas.append((verts[idx[t + 1]] - verts[idx[t]]).cross(verts[idx[t + 2]] - verts[idx[t]]).length())
	var splits := mini(areas.size(), (want - areas.size() + 1) / 2)
	var sorted := areas.duplicate()
	sorted.sort()
	var cut := sorted[sorted.size() - splits]
	var new_idx := PackedInt32Array()
	for t in range(0, idx.size(), 3):
		var a := idx[t]; var b := idx[t + 1]; var c := idx[t + 2]
		if areas[t / 3] < cut or splits <= 0:
			new_idx.append_array([a, b, c])
			continue
		splits -= 1
		var pa := verts[a]; var pb := verts[b]; var pc := verts[c]
		var fn := (pb - pa).cross(pc - pa)
		var size := sqrt(fn.length() * 0.5)
		var lift := fn.normalized() * size * H_SHARE if fn.length() > 0.0 else Vector3.ZERO
		var m := verts.size()
		verts.append((pa + pb + pc) / 3.0 - lift)  # inward-or-outward depends on winding; either is a real bump
		if not normals.is_empty():
			normals.append(((normals[a] + normals[b] + normals[c]) / 3.0).normalized())
		if not tangents.is_empty():
			var tv := Vector3(tangents[a * 4] + tangents[b * 4] + tangents[c * 4], tangents[a * 4 + 1] + tangents[b * 4 + 1] + tangents[c * 4 + 1],
					tangents[a * 4 + 2] + tangents[b * 4 + 2] + tangents[c * 4 + 2]).normalized()
			tangents.append_array([tv.x, tv.y, tv.z, tangents[a * 4 + 3]])
		if not uv.is_empty():
			uv.append((uv[a] + uv[b] + uv[c]) / 3.0)
		if not uv2.is_empty():
			uv2.append((uv2[a] + uv2[b] + uv2[c]) / 3.0)
		if not col.is_empty():
			col.append((col[a] + col[b] + col[c]) / 3.0)
		new_idx.append_array([a, b, m, b, c, m, c, a, m])
	out[Mesh.ARRAY_VERTEX] = verts
	out[Mesh.ARRAY_INDEX] = new_idx
	if not normals.is_empty(): out[Mesh.ARRAY_NORMAL] = normals
	if not tangents.is_empty(): out[Mesh.ARRAY_TANGENT] = tangents
	if not uv.is_empty(): out[Mesh.ARRAY_TEX_UV] = uv
	if not uv2.is_empty(): out[Mesh.ARRAY_TEX_UV2] = uv2
	if not col.is_empty(): out[Mesh.ARRAY_COLOR] = col
	return out
