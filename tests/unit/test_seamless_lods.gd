extends GutTest
## A hull's levels of detail made by shape alone (`tools/import/seamless_lods.gd`): a mesh whose every triangle is
## its own atlas chart still thins out, and the levels keep the mesh's own texture coordinates and materials.

const SEAMLESS: GDScript = preload("res://tools/import/seamless_lods.gd")


# A sphere drawn as separate triangles, each with texture coordinates of its own: every edge a texture seam.
func _charted_sphere() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radial_segments = 48
	sphere.rings = 24
	var source: Array = sphere.get_mesh_arrays()
	var vertices: PackedVector3Array = source[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = source[Mesh.ARRAY_NORMAL]
	var indices: PackedInt32Array = source[Mesh.ARRAY_INDEX]
	var out_v := PackedVector3Array()
	var out_n := PackedVector3Array()
	var out_uv := PackedVector2Array()
	for t: int in indices.size() / 3:
		var corner_uv: Array[Vector2] = [Vector2(0.0, 0.0), Vector2(1.0, 0.0), Vector2(0.0, 1.0)]
		for k: int in 3:
			out_v.append(vertices[indices[3 * t + k]])
			out_n.append(normals[indices[3 * t + k]])
			out_uv.append((corner_uv[k] + Vector2(t % 64, t / 64)) / 64.0)
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = out_v
	arrays[Mesh.ARRAY_NORMAL] = out_n
	arrays[Mesh.ARRAY_TEX_UV] = out_uv
	var index := PackedInt32Array()
	for i: int in out_v.size():
		index.append(i)
	arrays[Mesh.ARRAY_INDEX] = index
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	mesh.surface_set_material(0, StandardMaterial3D.new())
	mesh.surface_set_name(0, "hull")
	return mesh


func test_a_mesh_of_separate_charts_still_thins_out() -> void:
	var mesh: ArrayMesh = _charted_sphere()
	var triangles: int = mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX].size() / 3
	var lods: Dictionary = SEAMLESS.call("seamless_lods", mesh.surface_get_arrays(0))
	assert_gt(lods.size(), 1, "levels besides the full mesh")
	var coarsest: int = triangles
	for indices: PackedInt32Array in lods.values():
		coarsest = mini(coarsest, indices.size() / 3)
	assert_lt(coarsest, triangles / 4, "the coarsest level keeps under a quarter of %d triangles" % triangles)


func test_the_mesh_keeps_its_mapping_material_and_name() -> void:
	var mesh: ArrayMesh = _charted_sphere()
	var out: ArrayMesh = SEAMLESS.call("with_seamless_lods", mesh)
	assert_eq(out.get_surface_count(), 1)
	assert_eq(out.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV], mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV], "its own UVs")
	assert_eq(out.surface_get_material(0), mesh.surface_get_material(0))
	assert_eq(out.surface_get_name(0), "hull")
	assert_gt((out.get("_surfaces")[0] as Dictionary).get("lods", []).size(), 2, "the levels are stored on the surface")


# The index values of every level kept on a surface (the importer keeps them as bytes: 16 bits a value up to 65 535 vertices).
func _level_indices(mesh: ArrayMesh, surface: int) -> Array[PackedInt32Array]:
	var data: Dictionary = mesh.get("_surfaces")[surface]
	var wide: bool = int(data.get("vertex_count", 0)) > 65535
	var out: Array[PackedInt32Array] = []
	var lods: Array = data.get("lods", [])
	for k: int in range(1, lods.size(), 2):
		var bytes: PackedByteArray = lods[k]
		var values := PackedInt32Array()
		if wide:
			values = bytes.to_int32_array()
		else:
			for i: int in bytes.size() / 2:
				values.append(bytes.decode_u16(2 * i))
		out.append(values)
	return out


func test_every_level_indexes_the_unchanged_vertices() -> void:
	var mesh: ArrayMesh = _charted_sphere()
	var before: Array = mesh.surface_get_arrays(0)
	var out: ArrayMesh = SEAMLESS.call("with_seamless_lods", mesh)
	var after: Array = out.surface_get_arrays(0)
	for channel: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_INDEX]:
		assert_true(after[channel] == before[channel], "channel %d is the importer's own" % channel)
	# The normals are stored packed, so a second round trip may move one by a step of the packing.
	var normals: PackedVector3Array = after[Mesh.ARRAY_NORMAL]
	var normals_before: PackedVector3Array = before[Mesh.ARRAY_NORMAL]
	assert_eq(normals.size(), normals_before.size())
	for i: int in mini(normals.size(), normals_before.size()):
		assert_lt(normals[i].distance_to(normals_before[i]), 0.01, "normal %d" % i)
	var vertex_count: int = (after[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var levels: Array[PackedInt32Array] = _level_indices(out, 0)
	assert_gt(levels.size(), 1)
	for level: PackedInt32Array in levels:
		assert_gt(level.size(), 0)
		assert_lt(level.size() as int, (before[Mesh.ARRAY_INDEX] as PackedInt32Array).size())
		for index: int in level:
			assert_lt(index, vertex_count, "a level indexes a vertex the surface has")


func test_the_shadow_mesh_has_the_same_levels_as_the_visible_one() -> void:
	# The renderer draws a shadow with the visible surface's level index, so the two chains must match level for level.
	var out: ArrayMesh = SEAMLESS.call("with_seamless_lods", _charted_sphere())
	assert_not_null(out.shadow_mesh, "a shadow mesh")
	var visible: Array[PackedInt32Array] = _level_indices(out, 0)
	var shadow: Array[PackedInt32Array] = _level_indices(out.shadow_mesh, 0)
	assert_eq(shadow.size(), visible.size(), "as many shadow levels as visible ones")
	for k: int in mini(shadow.size(), visible.size()):
		assert_eq(shadow[k].size(), visible[k].size(), "level %d has the same triangles" % k)


func test_a_surface_that_is_not_triangles_is_left_alone() -> void:
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT])
	var lines := ArrayMesh.new()
	lines.add_surface_from_arrays(Mesh.PRIMITIVE_LINES, arrays)
	assert_eq(SEAMLESS.call("with_seamless_lods", lines), lines)
	assert_push_warning_count(1)


func test_the_format_flags_past_the_attributes_are_carried() -> void:
	var format: int = Mesh.ARRAY_FORMAT_VERTEX | Mesh.ARRAY_FORMAT_INDEX | Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES \
			| Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS | (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT)
	var flags: int = SEAMLESS.call("carried_flags", format)
	assert_eq(flags, Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES | Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS
			| (Mesh.ARRAY_CUSTOM_RGBA8_UNORM << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT))
