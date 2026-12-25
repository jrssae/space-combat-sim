extends GutTest
## The sharp crease band (M10-T68, Q109's v5; `HullEdgeBandMaterial`): a hull surface whose manifest entry has an `edge_band` draws
## with the band shader, which cuts the band from the field in its band map, with the entry's shade and roughness, the hull's
## detail tile (each cell turned its own way) and the sheen kept.

const BAND: Dictionary = {"threshold": 0.5, "shade": 0.3, "rough": 0.1}


func _surface(extra: Dictionary = {}) -> Dictionary:
	return {"name": "hull", "blend": false, "albedo": "a.png", "normal": "n.png", "orm": "o.png", "emissive": "e.png",
			"emissive_strength": 6.0}.merged(extra, true)


func test_only_a_surface_with_an_edge_band_wants_it() -> void:
	assert_true(HullEdgeBandMaterial.wants(_surface({"edge_band": BAND})))
	assert_false(HullEdgeBandMaterial.wants(_surface()), "the plain hull keeps the standard material")
	assert_false(HullEdgeBandMaterial.wants(_surface({"edge_band": {}})), "an empty entry asks for nothing")


func test_the_band_numbers_reach_the_shader() -> void:
	var material: ShaderMaterial = HullEdgeBandMaterial.make("res://missing", _surface({"edge_band": BAND}))
	assert_eq(material.shader, HullEdgeBandMaterial.SHADER)
	assert_almost_eq(float(material.get_shader_parameter(&"band_threshold")), 0.5, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"band_shade")), 0.3, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"band_rough")), 0.1, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"emission_energy")), 6.0, 1e-6)
	assert_null(material.get_shader_parameter(&"detail_tile_m"), "no detail tile named: the shader's own zero stands")


func test_a_glint_reaches_the_shader_and_the_far_meshs_material_only_where_named() -> void:
	var glint: Dictionary = {"glint": {"specular": 0.3, "grazing_rough": 0.9}}
	var material: ShaderMaterial = HullEdgeBandMaterial.make("res://missing", _surface({"edge_band": BAND}.merged(glint)))
	assert_almost_eq(float(material.get_shader_parameter(&"specular")), 0.3, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"grazing_rough")), 0.9, 1e-6)
	assert_almost_eq(MeshAssets.textured_material("res://missing", _surface(glint)).metallic_specular, 0.3, 1e-6)
	var plain: ShaderMaterial = HullEdgeBandMaterial.make("res://missing", _surface({"edge_band": BAND}))
	assert_null(plain.get_shader_parameter(&"specular"), "no glint named: the shader's own numbers leave the hull as it is")
	assert_almost_eq(MeshAssets.textured_material("res://missing", _surface()).metallic_specular, 0.5, 1e-6)


func test_fine_lines_fade_only_where_the_entry_names_them() -> void:
	var lines: Dictionary = {"line_m": 0.5, "line_paint": [0.3, 0.2, 0.1], "line_rough": 0.9, "line_metal": 0.6, "line_proud_m": 1.5}
	var material: ShaderMaterial = HullEdgeBandMaterial.make("res://missing", _surface({"edge_band": BAND.merged(lines)}))
	assert_almost_eq(float(material.get_shader_parameter(&"fine_line_m")), 0.5, 1e-6)
	assert_eq(material.get_shader_parameter(&"fine_line_paint"), Color(0.3, 0.2, 0.1))
	assert_eq(material.get_shader_parameter(&"fine_line_finish"), Vector2(0.9, 0.6))
	assert_almost_eq(float(material.get_shader_parameter(&"fine_line_proud_m")), 1.5, 1e-6)
	var plain: ShaderMaterial = HullEdgeBandMaterial.make("res://missing", _surface({"edge_band": BAND}))
	assert_null(plain.get_shader_parameter(&"fine_line_m"), "no lines named: the shader's own zero leaves the hull as it is")


func test_the_shader_has_every_uniform_the_material_sets() -> void:
	var names: Array[String] = []
	for row: Dictionary in HullEdgeBandMaterial.SHADER.get_shader_uniform_list():
		names.append(String(row["name"]))
	for name: String in ["albedo_map", "normal_map", "orm_map", "emissive_map", "emission_energy", "sheen", "sheen_roughness",
			"detail_albedo_map", "detail_normal_map", "detail_tile_m", "detail_turns", "band_map", "band_threshold", "band_shade",
			"band_rough", "fine_line_m", "fine_line_paint", "fine_line_finish", "fine_line_proud_m"]:
		assert_has(names, name)


func test_it_may_wear_its_own_share_of_the_sheen() -> void:
	var before: float = float(Settings.get_value(&"hull_sheen"))
	Settings.set_value(&"hull_sheen", 0.4)
	var coat: Dictionary = {"share": 0.5, "roughness": 0.7}
	var matte := MeshAssets._surface_material("res://missing", _surface({"edge_band": BAND, "coat": coat}), {}, true) as ShaderMaterial
	assert_almost_eq(float(matte.get_shader_parameter(&"sheen")), 0.2, 1e-6, "half of the setting's")
	assert_almost_eq(float(matte.get_shader_parameter(&"sheen_roughness")), 0.7, 1e-6, "a softer highlight")
	var plain := MeshAssets._surface_material("res://missing", _surface({"edge_band": BAND}), {}, true) as ShaderMaterial
	assert_almost_eq(float(plain.get_shader_parameter(&"sheen")), 0.4, 1e-6, "a hull that names none wears all of it")
	assert_almost_eq(float(plain.get_shader_parameter(&"sheen_roughness")), MeshAssets.SHEEN_ROUGHNESS, 1e-6)
	Settings.set_value(&"hull_sheen", before)


func test_the_hull_loader_picks_it() -> void:
	var material: Material = MeshAssets.paint_material("res://missing", _surface({"edge_band": BAND}))
	assert_true(material is ShaderMaterial and (material as ShaderMaterial).shader == HullEdgeBandMaterial.SHADER)
	assert_true(MeshAssets.paint_material("res://missing", _surface()) is StandardMaterial3D, "no band: the standard material")


func test_the_omegas_tile_turns_cell_by_cell() -> void:
	# The maintainer (2026-12-02): each 16 m cell of the Omega's detail tile turned a random multiple of 90 degrees (and mirrored)
	# against the weave. The built hull's entry asks for it and the material passes it on; the shader picks the turn per cell.
	var surface: Dictionary = {}
	for entry: Dictionary in (MeshAssets.read_manifest("ea_omega").get("mesh", {}) as Dictionary).get("surfaces", []):
		if HullEdgeBandMaterial.wants(entry):
			surface = entry
			break
	if surface.is_empty():
		fail_test("run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)")
		return
	assert_true(bool((surface["world_detail"] as Dictionary).get("turns", false)), "the Omega's tile is made to turn")
	var material: ShaderMaterial = HullEdgeBandMaterial.make(ShipSpec.ASSET_ROOT.path_join("ea_omega"), surface)
	assert_true(bool(material.get_shader_parameter(&"detail_turns")))
	assert_gt(float(material.get_shader_parameter(&"detail_tile_m")), 0.0)
	var still: Dictionary = surface.duplicate(true)
	(still["world_detail"] as Dictionary).erase("turns")
	assert_false(bool(HullEdgeBandMaterial.make(ShipSpec.ASSET_ROOT.path_join("ea_omega"), still).get_shader_parameter(&"detail_turns")),
			"a tile not made to turn lies as it is")
	var code: String = HullEdgeBandMaterial.SHADER.code
	assert_true(code.contains("detail_orient(cell, side)"), "the turn is picked per cell")
	assert_true(code.contains("transpose(a)"), "the tile's slope turns with it")


func test_a_surface_that_does_not_glow_binds_no_emissive_map() -> void:
	# Q109's v5.2: the drum's 4096 emissive map is all black at strength 0; bound anyway it cost about 11 MB of video memory.
	var surface: Dictionary = {}
	for entry: Dictionary in (MeshAssets.read_manifest("ea_omega").get("mesh", {}) as Dictionary).get("surfaces", []):
		if HullEdgeBandMaterial.wants(entry):
			surface = entry
			break
	if surface.is_empty():
		fail_test("run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)")
		return
	var dir: String = ShipSpec.ASSET_ROOT.path_join("ea_omega")
	var lit: Dictionary = surface.merged({"emissive_strength": 2.0}, true)
	assert_not_null(HullEdgeBandMaterial.make(dir, lit).get_shader_parameter(&"emissive_map"), "a glowing surface keeps its map")
	for strength: float in [0.0, -1.0]:
		var dark: Dictionary = surface.merged({"emissive_strength": strength}, true)
		var material: ShaderMaterial = HullEdgeBandMaterial.make(dir, dark)
		assert_null(material.get_shader_parameter(&"emissive_map"), "strength %s: no emissive map" % strength)
		assert_not_null(material.get_shader_parameter(&"albedo_map"), "the other maps stay")
