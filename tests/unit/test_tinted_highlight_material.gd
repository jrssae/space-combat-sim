extends GutTest
## The colored highlight (`TintedHighlightMaterial`, `hull_tinted_highlight.gdshader`): a hull surface whose manifest entry has a
## `highlight` draws with it, near and far alike; every other hull keeps the material it had.

const HIGHLIGHT: Dictionary = {"color": [0.2, 0.42, 1.0], "strength": 0.2, "roughness": 0.55, "dark": 0.003, "ceiling": 0.2}
const HULL: String = "minbari_sharlin"


func _surface(extra: Dictionary = {}) -> Dictionary:
	return {"name": "hull", "blend": false, "albedo": "a.png", "normal": "n.png", "orm": "o.png", "emissive": "e.png",
			"emissive_strength": 3.0}.merged(extra, true)


func _material(extra: Dictionary = {}) -> ShaderMaterial:
	return MeshAssets.paint_material("res://missing", _surface({"highlight": HIGHLIGHT}.merged(extra, true))) as ShaderMaterial


func test_only_an_opaque_surface_with_a_highlight_wants_it() -> void:
	assert_true(TintedHighlightMaterial.wants(_surface({"highlight": HIGHLIGHT})))
	assert_false(TintedHighlightMaterial.wants(_surface()), "a hull that names none keeps its own material")
	assert_false(TintedHighlightMaterial.wants(_surface({"highlight": {}})), "an empty entry asks for nothing")
	assert_false(TintedHighlightMaterial.wants(_surface({"highlight": HIGHLIGHT, "blend": true})), "glass stays glass")


func test_the_hull_loader_picks_it_and_passes_the_numbers_on() -> void:
	var material: ShaderMaterial = _material()
	assert_same(material.shader, TintedHighlightMaterial.SHADER)
	assert_eq(material.get_shader_parameter(&"highlight_color"), Vector3(0.2, 0.42, 1.0))
	assert_almost_eq(float(material.get_shader_parameter(&"highlight_strength")), 0.2, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"highlight_roughness")), 0.55, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"highlight_dark")), 0.003, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"highlight_ceiling")), 0.2, 1e-6)
	assert_almost_eq(float(material.get_shader_parameter(&"emission_energy")), 3.0, 1e-6)
	assert_null(material.get_shader_parameter(&"detail_tile_m"), "no detail tile named: the shader's own zero stands")
	assert_true(MeshAssets.paint_material("res://missing", _surface()) is StandardMaterial3D, "no highlight: the standard material")


func test_the_shader_has_every_uniform_the_material_sets() -> void:
	var names: Array[String] = []
	for row: Dictionary in TintedHighlightMaterial.SHADER.get_shader_uniform_list():
		names.append(String(row["name"]))
	for name: String in ["albedo_map", "normal_map", "orm_map", "emissive_map", "emission_energy", "detail_albedo_map", "detail_normal_map",
			"detail_tile_m", "highlight_color", "highlight_strength", "highlight_roughness", "highlight_dark", "highlight_ceiling"]:
		assert_has(names, name)


func test_no_white_highlight_is_left_beside_it() -> void:
	var code: String = TintedHighlightMaterial.SHADER.code
	assert_true(code.contains("SPECULAR = 0.0;") and code.contains("METALLIC = 0.0;"), "the engine's own highlight is off")
	assert_false(code.contains("CLEARCOAT"), "and so is the clear coat of `settings.hull_sheen`, whatever its level")
	assert_true(code.contains("if (LIGHT_IS_DIRECTIONAL)"), "the sun's alone: the halls' lamps leave no blue glint in them")


func test_the_hull_wears_it_near_and_far() -> void:
	var entry: Dictionary = MeshAssets.read_manifest(HULL).get("mesh", {})
	if entry.is_empty():
		fail_test("run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)")
		return
	var near: Dictionary = (entry["surfaces"] as Array)[0]
	var far: Dictionary = ((entry["lods"] as Array)[0]["surfaces"] as Array)[0]
	assert_true(TintedHighlightMaterial.wants(near))
	assert_eq(far.get("highlight"), near["highlight"], "the far mesh shines as the near one does, so the swap does not show")
	var dir: String = ShipSpec.ASSET_ROOT.path_join(HULL)
	var before: Variant = Settings.get_value(&"texture_detail")
	Settings.set_value(&"texture_detail", &"high")
	var material := MeshAssets.paint_material(dir, near) as ShaderMaterial
	for key: String in ["albedo_map", "normal_map", "orm_map", "emissive_map", "detail_albedo_map", "detail_normal_map"]:
		assert_not_null(material.get_shader_parameter(StringName(key)), key)
	var full: Texture2D = material.get_shader_parameter(&"albedo_map")
	Settings.set_value(&"texture_detail", &"low")
	assert_ne(material.get_shader_parameter(&"albedo_map"), full, "`settings.texture_detail` swaps its maps")
	Settings.set_value(&"texture_detail", before)
	assert_not_null((MeshAssets.paint_material(dir, far) as ShaderMaterial).get_shader_parameter(&"albedo_map"), "the far mesh's own map")


func test_no_other_hull_wears_it() -> void:
	var seen: int = 0
	for asset_id: String in DirAccess.get_directories_at(ShipSpec.ASSET_ROOT):
		if asset_id == HULL:
			continue
		var manifest: Dictionary = MeshAssets.read_manifest(asset_id)
		if manifest.is_empty():
			continue
		seen += 1
		assert_eq(_wearers(manifest), 0, asset_id)
	assert_gt(seen, 20, "the other hulls' manifests were read")


# How many surfaces anywhere in a manifest ask for the colored highlight.
func _wearers(value: Variant) -> int:
	var out: int = 0
	if value is Dictionary:
		out += 1 if (value as Dictionary).has("albedo") and TintedHighlightMaterial.wants(value) else 0
		for key: Variant in (value as Dictionary):
			out += _wearers(value[key])
	elif value is Array:
		for item: Variant in (value as Array):
			out += _wearers(item)
	return out
