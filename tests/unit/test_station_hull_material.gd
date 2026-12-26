extends GutTest
## The station hull's material (M7-T24): each texel tier's surfaces of the reference Babylon 5 draw with the station hull shader and
## their piece's atlas alone (no detail tiles), and `settings.texture_detail` swaps the atlas's colour and ORM maps between the two
## sets.

const ASSET: String = Station.ASSET_ID
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)"
var _before: Variant


func before_each() -> void:
	_before = Settings.get_value(&"texture_detail")


func after_each() -> void:
	Settings.set_value(&"texture_detail", _before)


func _surfaces() -> Array:
	var out: Array = []
	for piece: Dictionary in (MeshAssets.read_manifest(ASSET).get("pieces", {}) as Dictionary).values():
		out += (piece.get("mesh", {}) as Dictionary).get("surfaces", [])
	return out


func _dir() -> String:
	return ShipSpec.ASSET_ROOT.path_join(ASSET)


func test_every_tier_draws_with_the_station_hull_material() -> void:
	var surfaces: Array = _surfaces()
	if surfaces.is_empty():
		fail_test(GEN_ASSETS_HINT)
		return
	assert_gt(surfaces.size(), 2, "more than one tier a piece")
	for surface: Dictionary in surfaces:
		assert_true(StationHullMaterial.wants(surface), String(surface.get("name", "")))
		var material: ShaderMaterial = StationHullMaterial.make(_dir(), surface)
		assert_eq(material.shader, StationHullMaterial.SHADER)
		for key: String in StationHullMaterial.ATLAS_KEYS:
			assert_not_null(material.get_shader_parameter(StringName(key + "_map")), "%s %s" % [surface["name"], key])
		# The reference model's atlas holds all its plating: no detail tiles over it.
		assert_false(material.get_shader_parameter(&"tiles"), "%s draws its atlas alone" % surface["name"])
		assert_true(material.get_shader_parameter(&"lacquered"), "%s: its blue plates shine one by one" % surface["name"])
		for key: String in StationHullMaterial.TILE_KEYS:
			assert_null(material.get_shader_parameter(StringName(key + "_map")), "%s has no %s" % [surface["name"], key])


func test_the_setting_swaps_the_atlas() -> void:
	var surfaces: Array = _surfaces()
	if surfaces.is_empty():
		fail_test(GEN_ASSETS_HINT)
		return
	var surface: Dictionary = surfaces[0]
	Settings.set_value(&"texture_detail", &"high")
	var material: ShaderMaterial = StationHullMaterial.make(_dir(), surface)
	var high: Dictionary = {}
	for key: String in StationHullMaterial.ATLAS_KEYS:
		high[key] = material.get_shader_parameter(StringName(key + "_map"))
	Settings.set_value(&"texture_detail", &"low")
	for key: String in ["albedo", "orm"]:
		assert_ne(material.get_shader_parameter(StringName(key + "_map")), high[key], "%s swaps" % key)
	assert_eq(material.get_shader_parameter(&"normal_map"), high["normal"], "the normal map is shared")


func test_a_piece_without_the_station_tile_keeps_the_standard_material() -> void:
	assert_false(StationHullMaterial.wants({"name": "hull", "world_detail": {"albedo": "a.png", "normal": "n.png", "tile_m": 16.0}}))
	assert_false(StationHullMaterial.wants({"name": "hull"}))


func test_the_copies_go_with_the_station_that_held_them() -> void:
	var shared: ShaderMaterial = StationHullMaterial.make(_dir(), {"name": "hull"})
	var before: int = StationHullMaterial.live_count()
	var copies: Array[ShaderMaterial] = []
	for k: int in 3:
		copies.append(StationHullMaterial.copy_of(shared))
	assert_eq(StationHullMaterial.live_count(), before + 3, "each section's copy is known while something draws with it")
	assert_ne(copies[0], shared)
	assert_ne(StationHullMaterial.copy_of(copies[0]), copies[0], "a copy can be copied too")
	copies.clear()
	assert_eq(StationHullMaterial.live_count(), before, "and let go with it")
	assert_ne(StationHullMaterial.copy_of(shared), shared, "the shared one still gives copies")
