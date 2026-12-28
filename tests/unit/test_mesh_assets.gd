extends GutTest
## The textured meshes (M4-T30a, architecture §17.18): the Starfury's glb imported with a material per surface carrying the four
## maps (since M4-T30b the livery shader and the hull glass shader), the glass see-through, the maps imported as 3D wants them (VRAM compressed with mipmaps, the normal map flagged, the
## albedo and emissive packed for colour and the others for data), every hull textured, and the manifest read guarded.

const STARFURY: String = "starfury_aurora"
const RAIDER: String = "raider_fighter"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)"


func _manifest(asset_id: String) -> Dictionary:
	return MeshAssets.read_manifest(asset_id)


func _dir(asset_id: String) -> String:
	return ShipSpec.ASSET_ROOT.path_join(asset_id)


func _triangles(mesh: Mesh) -> int:
	var n: int = 0
	for s: int in mesh.get_surface_count():
		var indices: Variant = mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX]
		n += (indices as PackedInt32Array).size() / 3 if indices != null else 0
	return n


func test_the_starfury_gives_two_surfaces_with_a_textured_material_each() -> void:
	var mesh: Mesh = MeshAssets.for_asset(STARFURY)
	assert_not_null(mesh, GEN_ASSETS_HINT)
	if mesh == null:
		return
	assert_true(MeshAssets.is_textured(STARFURY))
	assert_eq(mesh.get_surface_count(), 2, "the hull and the glass")
	var entry: Dictionary = _manifest(STARFURY)["mesh"]
	assert_eq(_triangles(mesh), int(entry["triangles"]))
	var box: AABB = mesh.get_aabb()
	var lo: Array = entry["aabb_min"]
	var hi: Array = entry["aabb_max"]
	assert_almost_eq(box.position, Vector3(lo[0], lo[1], lo[2]), Vector3.ONE * 0.01)
	assert_almost_eq(box.end, Vector3(hi[0], hi[1], hi[2]), Vector3.ONE * 0.01)
	# M4-T30b: the Starfury takes liveries, so its hull is the livery shader and its glass the hull glass shader (Q36).
	var hull := mesh.surface_get_material(0) as ShaderMaterial
	var glass := mesh.surface_get_material(1) as ShaderMaterial
	assert_not_null(hull)
	assert_not_null(glass)
	assert_eq(hull.shader, MeshAssets.LIVERY_SHADER)
	assert_eq(glass.shader, MeshAssets.HULL_GLASS_SHADER)
	assert_eq(hull.resource_name, "hull")
	assert_eq(glass.resource_name, "glass")
	for key: StringName in [&"albedo_map", &"normal_map", &"orm_map", &"emissive_map", &"digit_map"]:
		assert_not_null(hull.get_shader_parameter(key), String(key))
	for key: StringName in [&"albedo_map", &"orm_map", &"emissive_map"]:
		assert_not_null(glass.get_shader_parameter(key), String(key))
	assert_almost_eq(float(hull.get_shader_parameter(&"emission_energy")), float(entry["surfaces"][0]["emissive_strength"]), 1e-6)
	assert_almost_eq(float(glass.get_shader_parameter(&"glass_alpha")), 1.0 - float(entry["surfaces"][1]["transmittance"]), 1e-6)
	var spans: PackedVector2Array = hull.get_shader_parameter(&"pattern_span")
	assert_eq(spans.size(), MeshAssets.MAX_PATTERNS)
	var patterns: Dictionary = entry["livery"]["patterns"]
	assert_eq(int(spans[patterns.keys().find("bands")].y), (patterns["bands"] as Array).size(), "the table in the section's order")
	assert_same(MeshAssets.for_asset(STARFURY), mesh, "loaded once and shared, so every copy instances")


func test_the_maps_import_streamed_the_normal_flagged() -> void:
	assert_true(bool(ProjectSettings.get_setting("rendering/textures/streaming/enabled", false)), "texture streaming is on")
	var entry: Dictionary = _manifest(STARFURY).get("mesh", {})
	if entry.is_empty():
		fail_test(GEN_ASSETS_HINT)
		return
	var surface: Dictionary = entry["surfaces"][0]
	var expected_normal: Dictionary = {"albedo": 2, "emissive": 2, "normal": 1, "orm": 2}
	var expected_pack: Dictionary = {"albedo": 0, "emissive": 0, "normal": 1, "orm": 1}
	for key: String in ["albedo", "normal", "orm", "emissive"]:
		var path: String = _dir(STARFURY).path_join(surface[key])
		var texture := load(path) as Texture2D
		assert_not_null(texture, path)
		if texture == null:
			continue
		assert_eq(texture.get_width(), int(entry["map_px"][key]), key)  # M4-T30b: the normal map at twice the atlas, the rest at it
		assert_eq(int(entry["map_px"][key]), int(entry["atlas_px"]) * (2 if key == "normal" else 1), key)
		var image: Image = texture.get_image()
		assert_true(image.is_compressed(), "%s is VRAM compressed (%d)" % [key, image.get_format()])
		assert_true(image.has_mipmaps(), "%s has mipmaps" % key)
		var sidecar := ConfigFile.new()
		assert_eq(sidecar.load(path + ".import"), OK, "the generator writes the import preset beside the map")
		# Streamed maps (Godot 4.8) are always VRAM compressed with mipmaps; the image checks above hold that.
		assert_eq(String(sidecar.get_value("remap", "importer", "")), "streamed_texture_2d", "%s: streamed" % key)
		assert_true(texture.is_class("StreamedTexture2D"), "%s loads as a streamed texture" % key)
		assert_eq(int(sidecar.get_value("params", "compress/normal_map", -1)), int(expected_normal[key]), key)
		assert_eq(int(sidecar.get_value("params", "compress/channel_pack", -1)), int(expected_pack[key]), "%s: colour or data" % key)


func test_every_hull_is_textured_and_a_missing_asset_is_nothing() -> void:
	for asset: String in [STARFURY, RAIDER, "nav_buoy"]:
		assert_true(MeshAssets.is_textured(asset), "%s is textured (%s)" % [asset, GEN_ASSETS_HINT])
	assert_null(MeshAssets.for_asset("no_such_asset"))
	assert_eq(MeshAssets.read_manifest("no_such_asset"), {})
	assert_eq(MeshAssets.read_manifest("nothing_here", "res://no/such/root"), {})


func test_a_textured_material_without_files_is_still_a_material() -> void:
	var material: StandardMaterial3D = MeshAssets.textured_material(_dir(STARFURY), {"name": "x", "blend": true, "transmittance": 0.5})
	assert_null(material.albedo_texture)
	assert_eq(material.transparency, BaseMaterial3D.TRANSPARENCY_ALPHA)
	assert_almost_eq(material.albedo_color.a, 0.5, 1e-6)


func test_the_livery_zone_survives_the_import() -> void:
	# M4-T30b (review, Minor 1): the hull shader reads each vertex's zone as round(COLOR.r * 255); an import that converted the colour
	# would paint nothing while everything else passed.
	var mesh: Mesh = MeshAssets.for_asset(STARFURY)
	if mesh == null:
		fail_test(GEN_ASSETS_HINT)
		return
	var colours: Variant = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	assert_not_null(colours, "the hull keeps its vertex colours")
	if colours == null:
		return
	var seen: Dictionary = {}
	for colour: Color in colours as PackedColorArray:
		var zone: float = colour.r * 255.0
		assert_almost_eq(zone, roundf(zone), 0.02, "a whole zone number")
		seen[int(roundf(zone))] = true
	for zone: int in range(1, 8):
		assert_true(seen.has(zone), "zone %d is on the hull" % zone)
	assert_false(seen.keys().any(func(z: int) -> bool: return z > 7), "no zone beyond the table")


func test_every_hull_takes_the_sheen_and_rocks_do_not() -> void:
	# `settings.hull_sheen` (M5-T39): a clear coat on each hull's paint, live; the glass and the rocks stay as they were.
	var hull: Mesh = MeshAssets.for_asset(STARFURY)
	var saturn: Mesh = MeshAssets.for_asset("saturn_4_transport")
	var shapes: Array = AsteroidBelt.shapes()
	if hull == null or saturn == null or shapes.is_empty():
		pending(GEN_ASSETS_HINT)
		return
	var rock: Mesh = MeshAssets.load_textured(AsteroidBelt.ASSET_DIR, shapes[0]["mesh"], false)
	var before: float = float(Settings.get_value(&"hull_sheen"))
	Settings.set_value(&"hull_sheen", 0.4)
	var livery := hull.surface_get_material(0) as ShaderMaterial
	assert_almost_eq(float(livery.get_shader_parameter(&"sheen")), 0.4, 1e-6, "the Starfury's livery paint")
	var paint := saturn.surface_get_material(0) as ShaderMaterial
	assert_almost_eq(float(paint.get_shader_parameter(&"sheen")), 0.4, 1e-6, "a civilian's paint")
	assert_false((rock.surface_get_material(0) as StandardMaterial3D).clearcoat_enabled, "rocks are not painted metal")
	Settings.set_value(&"hull_sheen", 0.0)
	assert_eq(float(paint.get_shader_parameter(&"sheen")), 0.0, "0 is the flat paint")
	Settings.set_value(&"hull_sheen", before)


func test_a_hull_may_wear_its_own_share_of_the_sheen() -> void:
	var surface := {"name": "hull", "coat": {"share": 0.5, "roughness": 0.7}}
	var before: float = float(Settings.get_value(&"hull_sheen"))
	Settings.set_value(&"hull_sheen", 0.4)
	var paint := MeshAssets._surface_material("res://", surface, {}, true) as ShaderMaterial
	assert_almost_eq(float(paint.get_shader_parameter(&"sheen")), 0.2, 1e-6, "half of the setting's")
	assert_almost_eq(float(paint.get_shader_parameter(&"sheen_roughness")), 0.7, 1e-6, "a softer highlight")
	Settings.set_value(&"hull_sheen", 0.2)
	assert_almost_eq(float(paint.get_shader_parameter(&"sheen")), 0.1, 1e-6, "live")
	var plain := MeshAssets._surface_material("res://", {"name": "hull"}, {}, true) as ShaderMaterial
	assert_almost_eq(float(plain.get_shader_parameter(&"sheen")), 0.2, 1e-6, "a hull that names none wears all of it")
	assert_almost_eq(float(plain.get_shader_parameter(&"sheen_roughness")), HullCoat.SHEEN_ROUGHNESS, 1e-6)
	Settings.set_value(&"hull_sheen", before)


func test_a_big_hulls_detail_tile_is_laid_in_its_own_space() -> void:
	# M7-T04 (D72): a big hull's shared detail tile, multiplied in triplanar in the mesh's space: the Omega's drum, which turns.
	var entry: Dictionary = (_manifest("ea_omega").get("pieces", {}) as Dictionary).get("drum", {})
	if entry.is_empty():
		fail_test(GEN_ASSETS_HINT)
		return
	var dir: String = _dir("ea_omega")
	var surface: Dictionary = ((entry["mesh"] as Dictionary)["surfaces"] as Array)[0]
	var material: StandardMaterial3D = MeshAssets.textured_material(dir, surface)
	assert_true(material.detail_enabled)
	assert_eq(material.detail_blend_mode, BaseMaterial3D.BLEND_MODE_MUL)
	assert_eq(material.detail_uv_layer, BaseMaterial3D.DETAIL_UV_2)
	assert_true(material.uv2_triplanar, "laid on all three axes")
	assert_false(material.uv2_world_triplanar, "in the mesh's own space, so it turns with the drum")
	var tile_m: float = float(surface["world_detail"]["tile_m"])
	assert_almost_eq(material.uv2_scale.x, 1.0 / tile_m, 1e-6)
	assert_not_null(material.detail_albedo)
	assert_not_null(material.detail_normal)
	var plain: StandardMaterial3D = MeshAssets.textured_material(_dir(STARFURY), {"name": "x", "blend": false, "transmittance": 0.0})
	assert_false(plain.detail_enabled, "a hull without a tile has no detail layer")
	var broken: Dictionary = surface.duplicate(true)
	broken["world_detail"]["albedo"] = "missing.png"
	assert_false(MeshAssets.textured_material(dir, broken).detail_enabled, "a missing tile leaves the layer off")


func test_a_manifest_is_parsed_once_and_nobody_can_change_it() -> void:
	MeshAssets.clear_manifests()
	var before: int = MeshAssets.manifests_parsed
	var first: Dictionary = MeshAssets.read_manifest(STARFURY)
	assert_false(first.is_empty(), GEN_ASSETS_HINT)
	assert_same(MeshAssets.read_manifest(STARFURY), first, "everybody gets the same one")
	assert_eq(MeshAssets.manifests_parsed, before + 1)
	assert_true(first.is_read_only())
	assert_true((first["mesh"] as Dictionary).is_read_only(), "all through")
	assert_true(((first["mesh"] as Dictionary)["surfaces"] as Array).is_read_only())
	assert_true((((first["mesh"] as Dictionary)["surfaces"] as Array)[0] as Dictionary).is_read_only())
	var own: Dictionary = first.duplicate(true)
	(own["mesh"] as Dictionary)["surfaces"] = []
	assert_false(((first["mesh"] as Dictionary)["surfaces"] as Array).is_empty(), "a copy is the caller's own")
	MeshAssets.clear_manifests()
	assert_eq(MeshAssets.read_manifest(STARFURY), first, "read anew after a clear")
	assert_eq(MeshAssets.manifests_parsed, before + 2)


func test_a_manifest_written_anew_is_read_after_a_clear() -> void:
	var root: String = "user://test_manifests"
	var dir: String = root.path_join("hull")
	DirAccess.make_dir_recursive_absolute(dir)
	assert_eq(MeshAssets.read_manifest("hull", root), {}, "a missing one is not remembered as missing")
	for length: float in [10.0, 20.0]:
		var file := FileAccess.open(dir.path_join("manifest.json"), FileAccess.WRITE)
		file.store_string(JSON.stringify({"length_m": length}))
		file.close()
		MeshAssets.clear_manifests()
		assert_eq(float(MeshAssets.read_manifest("hull", root)["length_m"]), length)
	MeshAssets.clear_manifests()
	DirAccess.remove_absolute(dir.path_join("manifest.json"))
	DirAccess.remove_absolute(dir)
	DirAccess.remove_absolute(root)
