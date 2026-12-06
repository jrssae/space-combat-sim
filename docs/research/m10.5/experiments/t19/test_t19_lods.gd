extends GutTest
## T19 scratch only: prints every catalogue hull's level triangle counts.
func test_print_levels() -> void:
	var lod_test: GDScript = load("res://tests/integration/test_ship_lod_at_range.gd")
	var seen := {}
	for type: StringName in ShipCatalog.types():
		var id: String = ShipCatalog.spec_for(type).asset_id
		if seen.has(id): continue
		seen[id] = true
		var mesh: Mesh = MeshAssets.for_asset(id)
		if mesh: print("LODS ", id, " ", lod_test.call("_level_triangles", mesh))
	pass_test("printed")
