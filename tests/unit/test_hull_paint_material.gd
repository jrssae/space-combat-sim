extends GutTest
## A hull's plain paint (`HullPaintMaterial`, `hull_paint.gdshader`) and what keeps every hull shader from flaring against a low sun
## (`hull_edge_on.gdshaderinc`): seen edge-on or from far, the clear coat fades out and the skin turns rough.

const MISSING: String = "res://missing"
const HULL_SHADERS: Array[String] = ["hull_paint.gdshaderinc", "hull_edge_band.gdshader", "hull_livery.gdshader", "hull_band_tint.gdshader",
		"hull_organic.gdshaderinc", "hull_drive.gdshader", "station_hull.gdshaderinc"]


func _surface(extra: Dictionary = {}) -> Dictionary:
	return {"name": "hull", "blend": false, "emissive_strength": 6.0}.merged(extra, true)


func test_only_a_hulls_outside_wears_it() -> void:
	assert_true(HullPaintMaterial.is_paint(MeshAssets.paint_material(MISSING, _surface(), true)))
	assert_true(MeshAssets.paint_material(MISSING, _surface()) is StandardMaterial3D, "a prop keeps the standard material")
	assert_true(MeshAssets._surface_material(MISSING, _surface({"blend": true}), {}, true) is StandardMaterial3D, "and glass")
	assert_true(MeshAssets._surface_material(MISSING, _surface(), {}, false) is StandardMaterial3D, "and a rock")


func test_the_surfaces_numbers_reach_the_shader() -> void:
	var material := MeshAssets._surface_material(MISSING, _surface({"glint": {"specular": 0.8}, "coat": {"share": 0.5, "roughness": 0.7}}), {}, true) as ShaderMaterial
	assert_eq(material.resource_name, "hull")
	assert_almost_eq(float(material.get_shader_parameter(&"emission_energy")), 6.0, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"specular")), 0.8, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"sheen")), 0.5 * float(Settings.get_value(&"hull_sheen")), 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"sheen_roughness")), 0.7, 1e-6)
	assert_null(material.get_shader_parameter(&"detail_tile_m"), "no detail tile named: the shader's own zero stands")


func test_every_hull_shader_is_calm_edge_on() -> void:
	for file: String in HULL_SHADERS:
		var code: String = FileAccess.get_file_as_string("res://assets/shaders/" + file)
		assert_string_contains(code, "hull_edge_on.gdshaderinc")
		assert_string_contains(code, "hull_edge_on(NORMAL, VIEW)")
		assert_string_contains(code, "hull_edge_roughness(")
		assert_string_contains(code, "(1.0 - edge_on)", "%s: its clear coat fades" % file)


func test_every_hull_shader_is_calm_from_afar() -> void:
	for file: String in HULL_SHADERS:
		var code: String = FileAccess.get_file_as_string("res://assets/shaders/" + file)
		assert_string_contains(code, "hull_afar(VERTEX, PROJECTION_MATRIX)")
		assert_string_contains(code, "ROUGHNESS = hull_far_roughness(")
		assert_string_contains(code, "(1.0 - afar)", "%s: its clear coat fades" % file)


func test_a_hulls_paint_knows_how_long_the_ship_is() -> void:
	var dir: String = "user://test_hull_size"
	DirAccess.make_dir_recursive_absolute(dir)
	FileAccess.open(dir.path_join("manifest.json"), FileAccess.WRITE).store_string(JSON.stringify(
			{"aabb_min": [-10.0, -5.0, -120.0], "aabb_max": [10.0, 5.0, 130.0]}))
	var material := MeshAssets._surface_material(dir, _surface(), {}, true) as ShaderMaterial
	assert_almost_eq(float(material.get_shader_parameter(&"hull_size_m")), 250.0, 1e-3)
	DirAccess.remove_absolute(dir.path_join("manifest.json"))
	DirAccess.remove_absolute(dir)
	var unknown := MeshAssets._surface_material(MISSING, _surface(), {}, true) as ShaderMaterial
	assert_eq(float(unknown.get_shader_parameter(&"hull_size_m")), 0.0, "then it is taken for a small craft")


func test_nothing_reads_a_neighbor_after_it_was_thrown_away() -> void:
	# A derivative, or a map read by its mipmaps, compares the pixel with its neighbors: next to one already discarded it is garbage, and the
	# edge breaks into white dots on some graphics cards.
	var reads := RegEx.create_from_string("\\b(fwidth|dFdx|dFdy|texture)\\s*\\(")
	var seen: int = 0
	for dir: String in ["res://assets/shaders/", "res://src/props/"]:
		for file: String in DirAccess.get_files_at(dir):
			if file.get_extension() not in ["gdshader", "gdshaderinc"]:
				continue
			var code: String = FileAccess.get_file_as_string(dir + file)
			var cut: int = code.find("discard;")
			if cut >= 0:
				seen += 1
				assert_null(reads.search(code, cut), "%s reads its neighbors after a discard" % file)
	assert_gt(seen, 5)


func test_the_jumpgates_paint_marks_its_pixels() -> void:
	var gate := autofree(Jumpgate.new()) as Jumpgate
	var node := autofree(MeshInstance3D.new()) as MeshInstance3D
	var mesh := QuadMesh.new()
	mesh.material = MeshAssets.paint_material(MISSING, _surface(), true)
	node.mesh = mesh
	gate._mark_hull(node)
	var worn := node.get_surface_override_material(0) as ShaderMaterial
	assert_eq(worn.shader, HullPaintMaterial.OVER_VORTEX)
	assert_eq((mesh.material as ShaderMaterial).shader, HullPaintMaterial.SHADER, "the shared material stays as it is")
	assert_string_contains(HullPaintMaterial.OVER_VORTEX.code, "stencil_mode write, compare_always, %d;" % Jumpgate.HULL_STENCIL)
