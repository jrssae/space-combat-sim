extends TestSteps
## A ship's far mesh (M10-T135): a hull whose asset lists a far level (a Saturn's) draws it past its swap distance, as a capital's
## pieces do (`FarMeshRange`): a node beside the hull with the visibility range, the hull its visibility dependent. It follows
## the hull's visibility (a far dot, cargo work), a pooled ship built again as another hull loses it, and a ship in the
## low-attention tier is drawn as its far mesh. A hull without a far level (a Starfury) has no such node.

const SATURN: StringName = &"saturn_8_transport"
const FIGHTER: StringName = &"starfury_aurora"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh, then import (the Saturn's far mesh is built with it)"


func _ship(type: StringName, world: WorldFrame) -> Ship:
	var ship: Ship = Ship.create(ShipCatalog.spec_for(type), world)
	world.spawn(ship, world.to_universe(Vector3.ZERO))
	return ship


func _world() -> WorldFrame:
	var world := WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	return world


func test_a_saturn_draws_its_far_mesh_past_the_swap() -> void:
	var ship: Ship = _ship(SATURN, _world())
	await _ticks(1)
	var lod: Dictionary = MeshAssets.far_lod_of(SATURN)
	assert_false(lod.is_empty(), GEN_ASSETS_HINT)
	var far := ship.get_node_or_null(^"HullFar") as MeshInstance3D
	assert_not_null(far, GEN_ASSETS_HINT)
	if far == null:
		return
	assert_not_null(far.mesh)
	assert_almost_eq(far.visibility_range_begin, float(lod["from_m"]), 0.01)
	assert_almost_eq(far.visibility_range_begin_margin, float(lod["margin_m"]), 0.01)
	assert_eq(far.visibility_range_end, 0.0)
	assert_eq(ship.hull.get_node(ship.hull.visibility_parent), far, "the hull draws only while the far mesh does not")
	assert_eq(ship.hull.visibility_range_end, 0.0, "the hull has no range of its own")
	assert_true(far.visibility_parent.is_empty(), "the far mesh depends on nothing")
	assert_eq(far.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_lt(far.mesh.get_faces().size(), ship.hull_mesh().get_faces().size() / 4, "a fraction of the hull's triangles")


func test_the_far_mesh_follows_the_hull_s_visibility() -> void:
	var ship: Ship = _ship(SATURN, _world())
	await _ticks(1)
	var far := ship.get_node_or_null(^"HullFar") as MeshInstance3D
	if far == null:
		fail_test(GEN_ASSETS_HINT)
		return
	assert_true(far.is_visible_in_tree())
	ship.set_far_dot(true)
	assert_false(far.is_visible_in_tree(), "a far dot draws neither the hull nor its far mesh")
	ship.set_far_dot(false)
	assert_true(far.is_visible_in_tree())
	ship.hull.visible = false  # cargo work hides the hull
	assert_false(far.is_visible_in_tree())


func test_the_tier_draws_a_ship_as_its_far_mesh() -> void:
	var world: WorldFrame = _world()
	var saturn: Ship = _ship(SATURN, world)
	var fighter: Ship = _ship(FIGHTER, world)
	await _ticks(1)
	var far := saturn.get_node_or_null(^"HullFar") as MeshInstance3D
	if far == null:
		fail_test(GEN_ASSETS_HINT)
		return
	assert_same(saturn.tier_mesh(), far.mesh)
	assert_not_same(saturn.tier_mesh(), saturn.hull_mesh())
	assert_same(fighter.tier_mesh(), fighter.hull_mesh(), "a hull without a far mesh is drawn whole")
	assert_null(fighter.get_node_or_null(^"HullFar"))
	assert_true(fighter.hull.visibility_parent.is_empty())


func test_a_freighter_in_the_tier_swaps_by_size_on_screen() -> void:
	var saved: Dictionary = TierWorld.save_settings()
	TierWorld.set_tier(10000.0)
	var tw := TierWorld.new()
	tw.build(self, 0, 0)
	tw.space.size = Vector2i(1920, 1080)
	var camera := Camera3D.new()
	camera.far = 50000.0
	tw.player.ship.add_child(camera)
	camera.make_current()
	tw.pool.prepare(SATURN, 1)
	var c: Combatant = tw.pool.acquire("SATURN", tw.world.to_universe(Vector3(0.0, 0.0, -12000.0)), Basis.IDENTITY, Vector3.ZERO, IdleBrain.new(), SATURN)
	await _ticks(4)
	assert_true(c.ship.is_tier_parked())
	var hulls: FarHulls = FarHulls.of(tw.world)
	hulls.refresh()
	assert_eq(hulls.poses_of(c.ship.tier_mesh()).size(), 1, "its far mesh at 70 degrees")
	assert_eq(hulls.poses_of(c.ship.hull_mesh()).size(), 0)
	camera.fov = 6.0
	FarSwaps.update(camera)
	hulls.refresh()
	assert_eq(hulls.poses_of(c.ship.tier_mesh()).size(), 0, "at 6 its body would swap past 20 km")
	assert_eq(hulls.poses_of(c.ship.hull_mesh()).size(), 1, "so its hull")
	FarSwaps.set_step(0)
	tw.free_world()
	TierWorld.restore_settings(saved)


func test_a_ship_built_again_as_another_hull_loses_the_far_mesh() -> void:
	var world: WorldFrame = _world()
	var ship: Ship = _ship(SATURN, world)
	await _ticks(1)
	if ship.get_node_or_null(^"HullFar") == null:
		fail_test(GEN_ASSETS_HINT)
		return
	ship.setup(ShipCatalog.spec_for(FIGHTER), world)
	await _ticks(1)
	assert_null(ship.get_node_or_null(^"HullFar"), "the Starfury has none")
	assert_true(ship.hull.visibility_parent.is_empty())
	ship.setup(ShipCatalog.spec_for(SATURN), world)
	await _ticks(1)
	assert_not_null(ship.get_node_or_null(^"HullFar"), "and the Saturn has it again")
	assert_eq(ship.get_children().filter(func(n: Node) -> bool: return n is HullFarMesh).size(), 1, "one node, not two")
