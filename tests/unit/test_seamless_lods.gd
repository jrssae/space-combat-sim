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
