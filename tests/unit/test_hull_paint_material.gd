extends GutTest
## A hull's plain paint (`HullPaintMaterial`, `hull_paint.gdshader`) and what keeps every hull shader from flaring against a low sun
## (`hull_edge_on.gdshaderinc`): seen edge-on, the clear coat fades out and the skin turns rough.

const MISSING: String = "res://missing"
const HULL_SHADERS: Array[String] = ["hull_paint.gdshaderinc", "hull_edge_band.gdshader", "hull_livery.gdshader", "hull_band_tint.gdshader",
		"hull_organic.gdshaderinc", "hull_drive.gdshader", "station_hull.gdshader"]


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
