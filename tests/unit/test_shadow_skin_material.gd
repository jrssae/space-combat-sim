extends GutTest
## The Shadows' living skin (`ShadowSkinMaterial`): a surface whose manifest entry has a `shadow_skin` draws with it, near and far
## alike; its numbers, its maps and its place in the hull reach the shader; a ship that fades wears the fading shader for as long as
## it is not wholly here; the veins rest dark.

const HULLS: Array[String] = ["shadow_battlecrab", "shadow_battlecrab_1500", "shadow_battlecrab_2000"]
## The smaller Shadow craft, which wear the same skin.
const CRAFT: Array[String] = ["shadow_fighter", "shadow_scout"]
const NUMBERS: Dictionary = {"cell_m": 4.0, "cell_steps": 3.0, "web_colour": [0.1, 0.2, 0.3]}


func _surface(extra: Dictionary = {}) -> Dictionary:
	return {"name": "hull", "blend": false, "albedo": "a.png", "normal": "n.png", "orm": "o.png", "emissive": "e.png",
			"emissive_strength": 0.0}.merged(extra, true)


func _uniforms(shader: Shader) -> Array[String]:
	var out: Array[String] = []
	for row: Dictionary in shader.get_shader_uniform_list():
		out.append(String(row["name"]))
	return out


# A hull's near and far surface entries.
func _entries(asset_id: String) -> Array[Dictionary]:
	var entry: Dictionary = MeshAssets.read_manifest(asset_id).get("mesh", {})
	if entry.is_empty():
		fail_test("run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)")
		return []
	return [(entry["surfaces"] as Array)[0], ((entry["lods"] as Array)[0]["surfaces"] as Array)[0]]


func test_only_a_surface_with_a_skin_wants_it() -> void:
	assert_true(ShadowSkinMaterial.wants(_surface({"shadow_skin": NUMBERS})))
	assert_false(ShadowSkinMaterial.wants(_surface()))
	assert_false(ShadowSkinMaterial.wants(_surface({"shadow_skin": {}})))


func test_the_hull_loader_picks_it_and_passes_the_numbers_on() -> void:
	var material := MeshAssets.paint_material("res://missing", _surface({"shadow_skin": NUMBERS})) as ShaderMaterial
	assert_same(material.shader, ShadowSkinMaterial.SHADER)
	assert_almost_eq(float(material.get_shader_parameter(&"cell_m")), 4.0, 1e-6)
	assert_eq(typeof(material.get_shader_parameter(&"cell_steps")), TYPE_INT, "a count is whole")
	assert_eq(material.get_shader_parameter(&"web_colour"), Vector3(0.1, 0.2, 0.3))
	assert_eq(material.get_shader_parameter(&"skin_origin"), Vector3.ZERO)


func test_every_battlecrab_wears_it_near_and_far_in_the_hulls_own_frame() -> void:
	for asset_id: String in HULLS:
		var entries: Array[Dictionary] = _entries(asset_id)
		if entries.is_empty():
			return
		assert_eq(entries[1].get("shadow_skin"), entries[0]["shadow_skin"], "%s: one skin, so the swap does not show" % asset_id)
		var dir: String = ShipSpec.ASSET_ROOT.path_join(asset_id)
		var middle: Array = MeshAssets.read_manifest(asset_id)["centroid_offset"]
		for entry: Dictionary in entries:
			var material := MeshAssets.paint_material(dir, entry) as ShaderMaterial
			assert_same(material.shader, ShadowSkinMaterial.SHADER)
			assert_almost_eq(material.get_shader_parameter(&"skin_origin") as Vector3, Vector3(middle[0], middle[1], middle[2]), Vector3.ONE * 1e-3)
			for map: StringName in [&"normal_map", &"orm_map"]:
				assert_not_null(material.get_shader_parameter(map), "%s %s" % [asset_id, map])
			for shader: Shader in [ShadowSkinMaterial.SHADER, ShadowSkinMaterial.PHASE_SHADER]:
				var known: Array[String] = _uniforms(shader)
				for key: String in entry["shadow_skin"]:
					assert_has(known, key, "the shader takes it")


func test_the_texture_setting_swaps_its_maps_and_its_fading_twins() -> void:
	var entries: Array[Dictionary] = _entries(HULLS[0])
	if entries.is_empty():
		return
	var before: Variant = Settings.get_value(&"texture_detail")
	Settings.set_value(&"texture_detail", &"high")
	var material := MeshAssets.paint_material(ShipSpec.ASSET_ROOT.path_join(HULLS[0]), entries[0]) as ShaderMaterial
	var twin: ShaderMaterial = ShadowSkinMaterial.fading_twin(material)
	var full: Texture2D = material.get_shader_parameter(&"normal_map")
	assert_same(twin.get_shader_parameter(&"normal_map"), full)
	Settings.set_value(&"texture_detail", &"low")
	assert_ne(material.get_shader_parameter(&"normal_map"), full)
	assert_same(twin.get_shader_parameter(&"normal_map"), material.get_shader_parameter(&"normal_map"))
	Settings.set_value(&"texture_detail", before)


func test_a_ship_wears_the_fading_skin_only_while_it_is_not_wholly_here() -> void:
	var mesh := BoxMesh.new()
	mesh.material = MeshAssets.paint_material("res://missing", _surface({"shadow_skin": NUMBERS}))
	var node := MeshInstance3D.new()
	node.mesh = mesh
	add_child_autofree(node)
	ShadowSkinMaterial.set_phase(node, 0.4)
	var worn := node.get_surface_override_material(0) as ShaderMaterial
	assert_same(worn.shader, ShadowSkinMaterial.PHASE_SHADER)
	assert_eq(worn.get_shader_parameter(&"web_colour"), Vector3(0.1, 0.2, 0.3), "the same skin")
	assert_almost_eq(float(node.get_instance_shader_parameter(ShadowSkinMaterial.PHASE)), 0.4, 1e-6)
	ShadowSkinMaterial.set_phase(node, 0.2)
	assert_same(node.get_surface_override_material(0), worn, "one twin a skin")
	ShadowSkinMaterial.set_phase(node, 1.0)
	assert_null(node.get_surface_override_material(0), "opaque again")
	ShadowSkinMaterial.set_vein_glow(node, 1.5)
	assert_almost_eq(float(node.get_instance_shader_parameter(ShadowSkinMaterial.VEIN_GLOW)), 1.0, 1e-6)


func test_no_other_hull_wears_it() -> void:
	var seen: int = 0
	for asset_id: String in DirAccess.get_directories_at(ShipSpec.ASSET_ROOT):
		if HULLS.has(asset_id) or CRAFT.has(asset_id):
			continue
		var manifest: Dictionary = MeshAssets.read_manifest(asset_id)
		seen += 0 if manifest.is_empty() else 1
		assert_false(JSON.stringify(manifest).contains("\"%s\"" % ShadowSkinMaterial.KEY), asset_id)
	assert_gt(seen, 20, "the other hulls' manifests were read")


func test_no_skin_has_a_light_for_the_drive() -> void:
	for shader: Shader in [ShadowSkinMaterial.SHADER, ShadowSkinMaterial.PHASE_SHADER, ShadowSkinMaterial.INSIDE_SHADER]:
		for uniform: String in _uniforms(shader):
			assert_false(uniform.begins_with("drive"), "%s: %s" % [shader.resource_path, uniform])


# A number the shader itself starts from.
func _default(shader: Shader, uniform: String) -> float:
	var found: RegExMatch = RegEx.create_from_string("uniform float %s = ([0-9.]+);" % uniform).search(shader.code)
	return float(found.get_string(1)) if found != null else -1.0


func test_the_pilots_view_is_clear_in_the_middle_and_thin_at_the_edges() -> void:
	var shader: Shader = ShadowSkinMaterial.INSIDE_SHADER
	assert_eq([_default(shader, "inside_clear"), _default(shader, "inside_clear_deg")], [0.0, 25.0], "nothing of the net within 25 degrees")
	assert_eq([_default(shader, "inside_opacity"), _default(shader, "inside_full_deg")], [0.1, 40.0], "a tenth opaque from 40 on")


func test_the_view_from_inside_goes_on_and_off_and_keeps_the_skins_numbers() -> void:
	var mesh := BoxMesh.new()
	mesh.material = MeshAssets.paint_material("res://missing", _surface({"shadow_skin": NUMBERS.merged({"inside_opacity": 0.08})}))
	var node := MeshInstance3D.new()
	node.mesh = mesh
	add_child_autofree(node)
	ShadowSkinMaterial.set_inside(node, true)
	var worn := node.get_surface_override_material(0) as ShaderMaterial
	assert_same(worn.shader, ShadowSkinMaterial.INSIDE_SHADER)
	assert_almost_eq(float(worn.get_shader_parameter(&"inside_opacity")), 0.08, 1e-6)
	assert_almost_eq(float(worn.get_shader_parameter(&"cell_m")), 4.0, 1e-6)
	ShadowSkinMaterial.set_inside(node, false)
	assert_null(node.get_surface_override_material(0), "its outside again")
