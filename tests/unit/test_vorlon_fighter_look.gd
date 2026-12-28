extends GutTest
## The Vorlon fighter's living skin in the game: near, far and on its pieces it is the sheen layer's material, the pattern running on over a
## piece drawn by itself; about one ship in five wears the red coloring, which its far mesh, its pieces and its wreck wear too; its pilot
## looks out through the skin, whose blotches are a thin veil that leaves the middle of the view clear.

const ASSET: String = "vorlon_fighter"
const SPEC: String = "res://assets/ships/vorlon_fighter.tres"

var world: WorldFrame


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)


func _built() -> bool:
	if MeshAssets.for_asset(ASSET) != null:
		return true
	pending("vorlon_fighter is not generated (run scripts/gen_assets.sh first)")
	return false


func _craft(display_name: String) -> Combatant:
	var shots := Node3D.new()
	world.add_child(shots)
	var craft: Combatant = ShipAssembly.build(load(SPEC) as ShipSpec, world, shots,
			{&"faction": &"vorlons", &"display_name": display_name, &"console_owner": false, &"ai": true})
	world.spawn(craft.ship, world.to_universe(Vector3.ZERO))
	return craft


# A name whose ship wears `variant`.
func _name_for(variant: float) -> String:
	for i: int in 200:
		if HullSheenMaterial.variant_of_asset(ASSET, "VORLON %d" % i) == variant:
			return "VORLON %d" % i
	return ""


func _variant(node: GeometryInstance3D) -> float:
	var value: Variant = node.get_instance_shader_parameter(HullSheenMaterial.VARIANT_PARAMETER)
	return float(value) if value != null else 0.0


func test_the_skin_is_the_sheen_layers_near_and_far_and_the_drives_light_its_own() -> void:
	if not _built():
		return
	var far: Mesh = MeshAssets.load_textured(ShipSpec.ASSET_ROOT.path_join(ASSET), MeshAssets.far_lod_of(ASSET))
	for mesh: Mesh in [MeshAssets.for_asset(ASSET), far]:
		assert_eq((mesh.surface_get_material(0) as ShaderMaterial).shader, HullSheenMaterial.SHADER)
		assert_eq((mesh.surface_get_material(1) as ShaderMaterial).shader, DriveLight.SHADER)
	assert_eq((far.surface_get_material(0) as ShaderMaterial).get_shader_parameter(&"pattern_scale_m"),
			(MeshAssets.for_asset(ASSET).surface_get_material(0) as ShaderMaterial).get_shader_parameter(&"pattern_scale_m"), "the same blotches past the swap")


func test_about_one_in_five_is_red_with_all_its_pieces() -> void:
	if not _built():
		return
	assert_true(HullSheenMaterial.varies(ASSET))
	assert_false(HullSheenMaterial.varies("minbari_nial"), "a hull whose ships all look the same")
	var red: int = 0
	for i: int in 1000:
		red += int(HullSheenMaterial.variant_of_asset(ASSET, "VORLON %d" % i))
	assert_between(red, 150, 250)
	for variant: float in [1.0, 0.0]:
		var craft: Combatant = _craft(_name_for(variant))
		assert_eq(_variant(craft.ship.hull), variant)
		assert_eq(_variant(craft.ship.get_node(NodePath(HullFarMesh.NODE_NAME)) as HullFarMesh), variant)
		for part: Node in WingFoldNode.of(craft.ship).get_children():
			assert_eq(_variant(part as MeshInstance3D), variant, String(part.name))
	var renamed: Combatant = _craft(_name_for(1.0))
	renamed.targetable.display_name = _name_for(0.0)
	renamed.ship.apply_band_livery()
	assert_eq(_variant(renamed.ship.hull), 0.0, "a pooled ship takes its new name's")
	assert_eq(_variant(WingFoldNode.of(renamed.ship).get_child(0) as MeshInstance3D), 0.0)


func test_the_pattern_runs_on_over_a_piece() -> void:
	if not _built():
		return
	var craft: Combatant = _craft("VORLON 1")
	for entry: Dictionary in craft.ship.get_hardpoints().chunks:
		var chunk: DebrisChunk = DebrisChunk.create(entry, ShipSpec.ASSET_ROOT.path_join(ASSET))
		add_child_autofree(chunk)
		var at: Vector3 = chunk.mesh_instance.get_instance_shader_parameter(HullSheenMaterial.PIECE_PARAMETER)
		assert_almost_eq(at, entry["offset"] as Vector3, Vector3.ONE * 1e-5, "%s of a wreck" % entry["name"])
		var part := WingFoldNode.of(craft.ship).get_node(NodePath(String(entry["name"]).to_pascal_case())) as MeshInstance3D
		assert_almost_eq(part.get_instance_shader_parameter(HullSheenMaterial.PIECE_PARAMETER) as Vector3, at, Vector3.ONE * 1e-5, "and of a fold")
		chunk.set_variant(1.0)
		assert_eq(_variant(chunk.mesh_instance), 1.0)


func test_its_pilot_looks_out_through_the_skin() -> void:
	if not _built():
		return
	var ship: Ship = _craft("VORLON 1").ship
	var looks := ShipLooks.new()
	looks.hull_mesh = MeshAssets.for_asset(ASSET)
	looks.apply_hull_visuals(ship.hull, true, false)
	var inside := ship.hull.get_surface_override_material(0) as ShaderMaterial
	assert_not_null(inside)
	assert_eq(inside.shader, HullSheenMaterial.INSIDE_SHADER)
	assert_same(inside, HullSheenMaterial.inside_twin(looks.hull_mesh.surface_get_material(0) as ShaderMaterial), "one twin for all")
	assert_eq(inside.get_shader_parameter(&"pattern_scale_m"),
			(looks.hull_mesh.surface_get_material(0) as ShaderMaterial).get_shader_parameter(&"pattern_scale_m"), "the blotches it has outside")
	var prongs := inside.next_pass as ShaderMaterial
	assert_not_null(prongs, "its prongs stand solid before the pilot")
	assert_eq(prongs.shader, HullSheenMaterial.PRONGS)
	assert_not_null(prongs.get_shader_parameter(&"albedo_map"), "in the paint they wear outside")
	assert_lt(float(prongs.get_shader_parameter(&"prong_whole_z")), float(prongs.get_shader_parameter(&"prong_from_z")))
	assert_lt(float(prongs.get_shader_parameter(&"prong_over_from_z")), float(prongs.get_shader_parameter(&"prong_from_z")), "the upper one later")
	assert_lt(float(prongs.get_shader_parameter(&"prong_from_z")), 0.0, "ahead of the hull's middle")
	looks.apply_hull_visuals(ship.hull, false, false)
	assert_null(ship.hull.get_surface_override_material(0), "from outside it is itself again")
