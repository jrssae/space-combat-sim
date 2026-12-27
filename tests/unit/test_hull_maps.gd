extends GutTest
## Every hull material with a shader of its own binds the maps of the texture set in use, and swaps them when
## `settings.texture_detail` changes.

const DETAIL: StringName = &"texture_detail"
## A hull for each of them, by the class.
const HULLS: Dictionary[String, String] = {
	"HullSheenMaterial": "brakiri_avioki",
	"HullEdgeBandMaterial": "centauri_primus",
	"TintedHighlightMaterial": "minbari_sharlin",
	"BandTintMaterial": "ea_asimov",
	"ShadowSkinMaterial": "shadow_battlecrab",
}

var _before: Variant


func before_each() -> void:
	_before = Settings.get_value(DETAIL)


func after_each() -> void:
	Settings.set_value(DETAIL, _before)


func test_each_hull_material_swaps_its_maps_with_the_texture_set() -> void:
	for owner: String in HULLS:
		var dir: String = ShipSpec.ASSET_ROOT.path_join(HULLS[owner])
		var surfaces: Array = (MeshAssets.read_manifest(HULLS[owner]).get("mesh", {}) as Dictionary).get("surfaces", [])
		if surfaces.is_empty():
			fail_test("run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)")
			return
		var surface: Dictionary = surfaces[0]
		Settings.set_value(DETAIL, &"high")
		var material := MeshAssets.paint_material(dir, surface) as ShaderMaterial
		var full: String = _check_maps(owner, material, dir, surface)
		Settings.set_value(DETAIL, &"low")
		assert_ne(_check_maps(owner, material, dir, surface), full, "%s: another set" % owner)
		Settings.set_value(DETAIL, &"high")
		assert_eq(_check_maps(owner, material, dir, surface), full, "%s: and back" % owner)


func test_a_map_that_is_not_there_is_left_out_of_every_material() -> void:
	var surface: Dictionary = {"name": "hull", "albedo": "a.png", "normal": "n.png", "orm": "o.png"}
	for own: Dictionary in [{"sheen": {"coat": 1.0}}, {"edge_band": {"shade": 0.5}}, {"highlight": {"strength": 1.0}},
			{"band_tint": {"base": [0.1, 0.1, 0.1]}}, {"shadow_skin": {"cell_m": 4.0}}, {"world_detail": {"shader": "station"}}]:
		var made := MeshAssets.paint_material("res://missing", surface.merged(own)) as ShaderMaterial
		assert_not_null(made, "a material all the same: %s" % own)
		assert_null(made.get_shader_parameter(&"normal_map"))


# Holds the material's maps against the files that the surface names for the set in use; returns those files.
func _check_maps(owner: String, material: ShaderMaterial, dir: String, surface: Dictionary) -> String:
	var files := PackedStringArray()
	for key: String in ["normal", "orm"] if owner == "ShadowSkinMaterial" else ["albedo", "normal", "orm", "emissive"]:
		var file: String = MeshAssets.map_file(surface, key)
		var bound := material.get_shader_parameter(StringName(key + "_map")) as Texture2D
		var unlit: bool = owner == "HullEdgeBandMaterial" and key == "emissive" and float(surface.get("emissive_strength", 1.0)) <= 0.0
		assert_eq(bound.resource_path if bound != null else "", "" if unlit or file.is_empty() else dir.path_join(file), "%s %s" % [owner, key])
		files.append(file)
	return ",".join(files)
