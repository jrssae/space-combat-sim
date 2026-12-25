extends GutTest
## A section's lighter shadow: a shadows-only twin drawn from one of the mesh's own import levels, on a made-up mesh with a chain.


# A finely cut sphere with an importer's chain of levels, as a station section is imported.
func _mesh_with_levels() -> ArrayMesh:
	var sphere := SphereMesh.new()
	sphere.radius = 100.0
	sphere.height = 200.0
	sphere.radial_segments = 128
	sphere.rings = 64
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, sphere.get_mesh_arrays())
	importer.generate_lods(25.0, 60.0, [])
	return importer.get_mesh()


func test_the_levels_are_read_finest_first() -> void:
	var mesh: ArrayMesh = _mesh_with_levels()
	var levels: Array = ShadowLod.levels_of(RenderingServer.mesh_get_surface(mesh.get_rid(), 0))
	assert_gt(levels.size(), 1, "the importer cut a chain")
	for k: int in range(1, levels.size()):
		assert_gt(float(levels[k][0]), float(levels[k - 1][0]), "by edge length")


func test_the_twin_draws_the_coarsest_level_under_the_error_and_keeps_the_coarser_ones() -> void:
	var mesh: ArrayMesh = _mesh_with_levels()
	var levels: Array = ShadowLod.levels_of(RenderingServer.mesh_get_surface(mesh.get_rid(), 0))
	var cut: float = float(levels[levels.size() / 2][0]) + 1e-4
	var lighter: ArrayMesh = ShadowLod.lighter_mesh(mesh, cut)
	var under: int = 0
	for level: Array in levels:
		if float(level[0]) <= cut:
			under += 1
	var chosen: PackedInt32Array = ShadowLod.decode(levels[under - 1][1], int(levels[under - 1][2]))
	assert_eq(ShadowLod.triangles(lighter), chosen.size() / 3, "drawn from the coarsest level under the error")
	assert_lt(ShadowLod.triangles(lighter), ShadowLod.triangles(mesh))
	var kept: Array = RenderingServer.mesh_get_surface(lighter.get_rid(), 0).get("lods", [])
	assert_eq(kept.size(), levels.size() - under, "the coarser levels stay its own")
	assert_eq(lighter.custom_aabb, mesh.get_aabb(), "culled as the source is")
	var positions: PackedVector3Array = lighter.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_lt(positions.size(), (mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(), "only the used vertices")
	assert_same(ShadowLod.lighter_mesh(mesh, cut), lighter, "made once per mesh and error")


func test_under_the_finest_level_the_twin_is_the_full_mesh() -> void:
	var mesh: ArrayMesh = _mesh_with_levels()
	assert_eq(ShadowLod.triangles(ShadowLod.lighter_mesh(mesh, 0.0)), ShadowLod.triangles(mesh))


func test_the_section_stops_casting_and_its_twin_casts_alone() -> void:
	var node := MeshInstance3D.new()
	node.mesh = _mesh_with_levels()
	node.layers = 5
	add_child_autofree(node)
	var twin: MeshInstance3D = ShadowLod.attach(node, 4.0)
	assert_not_null(twin)
	assert_eq(node.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_eq(twin.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
	assert_eq(twin.layers, 5)
	assert_eq(twin.get_parent(), node, "it moves and hides with its section")
	assert_eq(String(twin.name), ShadowLod.NODE_NAME)


func test_indices_decode_from_two_and_four_bytes() -> void:
	var data := PackedByteArray([1, 0, 255, 255, 0, 1])
	assert_eq(ShadowLod.decode(data, 2), PackedInt32Array([1, 65535, 256]))
	assert_eq(ShadowLod.decode(PackedInt32Array([7, 70000]).to_byte_array(), 4), PackedInt32Array([7, 70000]))
