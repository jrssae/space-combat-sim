extends GutTest
## The capital framework's test hull (M10-T05, D12.1; `tools/procgen/assets/capital_test_cruiser.py`) loads in the game: every
## piece's textured mesh with the shared detail tile on it, both texture sets, the break-up chunks, the collision per section and
## the hardpoints.
## What the game does with them is M10-T07's.

const ASSET: String = "capital_test_cruiser"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)"

var manifest: Dictionary
var dir: String


func before_all() -> void:
	manifest = MeshAssets.read_manifest(ASSET)
	dir = ShipSpec.ASSET_ROOT.path_join(ASSET)


func _triangles(mesh: Mesh) -> int:
	var n: int = 0
	for s: int in mesh.get_surface_count():
		n += (mesh.surface_get_arrays(s)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3
	return n


func test_every_piece_loads_as_a_textured_mesh_with_the_detail_tile() -> void:
	assert_false(manifest.is_empty(), GEN_ASSETS_HINT)
	var pieces: Dictionary = manifest.get("pieces", {})
	assert_eq(pieces.keys(), ["hull", "rotor"])
	for piece_name: String in pieces:
		var piece := RenderPiece.new()
		add_child_autofree(piece)
		piece.build(dir, pieces[piece_name])
		var mesh: Mesh = piece.mesh()
		assert_not_null(mesh, "%s: %s" % [piece_name, GEN_ASSETS_HINT])
		if mesh == null:
			continue
		var drawn: int = _triangles(mesh)
		var inside: MeshInstance3D = piece.interior_node(RenderPiece.WHOLE)
		if inside != null:
			drawn += _triangles(inside.mesh)  # its bay's hall, drawn apart on the interior layer (M10-T72)
		assert_eq(inside != null, pieces[piece_name]["mesh"].has("interior_file"), piece_name)
		assert_eq(drawn, int(pieces[piece_name]["mesh"]["triangles"]), piece_name)
		var material := mesh.surface_get_material(0) as ShaderMaterial
		assert_true(HullPaintMaterial.is_paint(material), "%s: a hull's plain paint" % piece_name)
		assert_not_null(HullPaintMaterial.map_on(material, "albedo"), "%s: its own atlas" % piece_name)
		assert_not_null(material.get_shader_parameter(&"detail_albedo_map"), "%s: the shared tile" % piece_name)
		assert_almost_eq(float(material.get_shader_parameter(&"detail_tile_m")), 16.0, 1e-6, "a 16 m tile")
	assert_same(MeshAssets.for_asset(ASSET), MeshAssets.load_textured(dir, pieces["hull"]["mesh"]), "the asset's mesh is its hull piece")


func test_the_low_texture_set_is_a_mip_level_down_glow_map_included() -> void:
	var before: Variant = Settings.get_value(&"texture_detail")
	Settings.set_value(&"texture_detail", &"high")
	var material: Material = MeshAssets.for_asset(ASSET).surface_get_material(0)
	assert_not_null(material)
	if material == null:
		return
	var high := Vector2i(HullPaintMaterial.map_on(material, "albedo").get_width(), HullPaintMaterial.map_on(material, "emissive").get_width())
	assert_eq(high, Vector2i(2048, 2048), "the hull's atlas at full size")
	Settings.set_value(&"texture_detail", &"low")
	for key: String in MeshAssets.MAP_KEYS:
		assert_eq(HullPaintMaterial.map_on(material, key).get_width(), 1024, "every map of the low set is half as wide (Q38)")
	assert_gt(float((material as ShaderMaterial).get_shader_parameter(&"emission_energy")), 0.0, "the lit deck and the lamps still glow")
	Settings.set_value(&"texture_detail", &"high")
	assert_eq(HullPaintMaterial.map_on(material, "emissive").get_width(), 2048, "and the high set comes back")
	Settings.set_value(&"texture_detail", before)


func test_the_rotating_piece_names_its_pivot_axis_and_spin() -> void:
	var rotor: Dictionary = manifest.get("pieces", {}).get("rotor", {})
	assert_eq((rotor.get("pivot", []) as Array).size(), 3)
	assert_eq(rotor.get("axis", []), [0.0, 0.0, 1.0])
	assert_gt(float(rotor.get("spin_rad_s", 0.0)), 0.0)


func test_the_sections_share_out_the_hull_and_each_has_a_chunk_and_collision() -> void:
	var collision: CollisionPieces = CollisionPieces.for_asset(ASSET)
	assert_true(collision.valid, collision.error)
	var hardpoints: Hardpoints = Hardpoints.load_file(dir.path_join("hardpoints.json"))
	assert_true(hardpoints.valid, hardpoints.error)
	var chunks: Dictionary = {}
	for chunk: Dictionary in hardpoints.chunks:
		chunks[chunk["name"]] = chunk
	var share: float = 0.0
	var sections: Array = manifest.get("sections", [])
	assert_eq(sections.size(), 10)
	for section: Dictionary in sections:
		var section_name: String = section["name"]
		share += float(section["hull_share"])
		var piece: Dictionary = collision.piece(String(section["collision"]))
		assert_eq((piece.get("shapes", []) as Array).size(), int(section["shapes"]), "%s: its convex shapes" % section_name)
		assert_eq((piece.get("hit_volumes", []) as Array).size(), int(section["hit_volumes"]), "%s: its hit volumes" % section_name)
		assert_true(chunks.has(section["chunk"]), "%s: its chunk" % section_name)
		assert_true(ResourceLoader.exists(dir.path_join(String(chunks[section["chunk"]]["mesh"]))), "%s: its chunk's mesh is imported" % section_name)
	assert_almost_eq(share, 1.0, 1e-6)
	assert_not_null(MeshAssets.chunk_mesh(dir, String(chunks["reactor"]["mesh"])), "a hull chunk draws with the hull's maps")


func test_a_sections_collision_builds_a_body() -> void:
	var collision: CollisionPieces = CollisionPieces.for_asset(ASSET)
	var body: PhysicsBody3D = CollisionBodies.build(collision.piece("habitat"), true)
	autofree(body)
	assert_true(body is AnimatableBody3D, "the rotating section's body is driven, as the station's drum")
	assert_eq(body.get_child_count(), 12 + 2 * 2, "the collar's twelve sectors, and an arm and a block on each side")
	for child: Node in body.get_children():
		assert_not_null((child as CollisionShape3D).shape)
