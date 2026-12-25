extends TestSteps
## What casts the key star's shadow under each value of `settings.capital_shadows`: a capital's outside and its gun pairs in the
## scene, its far batches in the low-attention tier, and never its bays, its lights or a small craft (but in `craft`).

const OMEGA: StringName = &"ea_omega"
const PRIMUS: StringName = &"centauri_primus"
const HYPERION: StringName = &"ea_hyperion"
const RADIUS_M: float = 10000.0

var tw: TierWorld
var _saved: Dictionary = {}


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	TierWorld.set_tier(RADIUS_M)
	tw = TierWorld.new()
	tw.build(self, 0, 0)
	tw.space.size = Vector2i(1920, 1080)
	var camera := Camera3D.new()
	camera.far = 50000.0
	tw.player.ship.add_child(camera)
	camera.make_current()
	_choose(CapitalShadows.OFF)
	Settings.changed.connect(_follow_setting)  # what the light rig does in the game


func after_each() -> void:
	Settings.reset(CapitalShadows.SETTING)
	Settings.changed.disconnect(_follow_setting)
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func test_off_nothing_of_a_capital_casts() -> void:
	assert_eq(_casters(_capital(OMEGA, 3000.0)), [] as Array[String])


func test_near_its_outside_and_gun_pairs_cast_and_nothing_else() -> void:
	_choose(CapitalShadows.NEAR)
	for type: StringName in [OMEGA, PRIMUS, HYPERION]:
		var ship: CapitalShip = _capital(type, 3000.0)
		var wanted: Array[String] = []
		for piece: RenderPiece in CapitalShadows.pieces_of(ship):
			for node: Node in piece.get_children():
				if piece.is_far_level(node) or node.name == &"HullMesh" or node.name.begins_with("Sec_"):
					wanted.append(String(ship.get_path_to(node)))
		for part: MeshInstance3D in CapitalShadows.gun_parts_of(ship):
			wanted.append(String(ship.get_path_to(part)))
		wanted.sort()
		assert_eq(_casters(ship), wanted, "%s" % type)
		assert_gt(wanted.size(), 1)
	assert_gt(CapitalShadows.gun_parts_of(_capital(PRIMUS, 5000.0)).size(), 0, "the Primus has pairs that turn")


func test_the_setting_is_live_both_ways() -> void:
	var ship: CapitalShip = _capital(OMEGA, 3000.0)
	_choose(CapitalShadows.ALL)
	assert_gt(_casters(ship).size(), 2, "the hull's sections, its drum and the far meshes")
	_choose(CapitalShadows.FAR_MESH)
	var copies: Array[String] = _casters(ship)
	assert_eq(copies.size(), CapitalShadows.pieces_of(ship).size(), "one copy a piece: %s" % [copies])
	for path: String in copies:
		var copy := ship.get_node(path) as GeometryInstance3D
		assert_eq(copy.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY)
		assert_eq(copy.get_base(), (copy.get_parent() as RenderPiece).far_node.mesh.get_rid())
		assert_eq(copy.visibility_parent, NodePath(), "it casts however near the ship is")
	_choose(CapitalShadows.NEAR)
	assert_does_not_have(_casters(ship), copies[0])
	_choose(CapitalShadows.OFF)
	assert_eq(_casters(ship), [] as Array[String])


func test_only_all_has_the_far_capitals_cast() -> void:
	var ship: CapitalShip = _capital(OMEGA, 15000.0)
	var hulls: FarHulls = await _drawn()
	assert_eq(_casting(hulls), {})
	_choose(CapitalShadows.ALL)
	var far: Array[Mesh] = []
	for piece: RenderPiece in CapitalShadows.pieces_of(ship):
		far.append(piece.far_node.mesh)
	assert_eq(_casting(hulls).keys().size(), far.size(), "the hull and the drum")
	for mesh: Mesh in far:
		assert_true(_casting(hulls).has(mesh))
	_choose(CapitalShadows.NEAR)
	assert_eq(_casting(hulls), {})
	_choose(CapitalShadows.FAR_MESH)
	assert_eq(_casting(hulls).keys().size(), far.size())


func test_a_ship_that_comes_after_the_setting_casts_far_away_too() -> void:
	_choose(CapitalShadows.ALL)
	_capital(PRIMUS, 14000.0)
	var hulls: FarHulls = await _drawn()
	assert_eq(_casting(hulls).keys().size(), 1, "its far mesh; no light or mark")


func test_the_copy_that_casts_is_not_drawn_in_the_tier() -> void:
	_choose(CapitalShadows.FAR_MESH)
	var ship: CapitalShip = _capital(HYPERION, 15000.0)
	var hulls: FarHulls = await _drawn()
	assert_eq(hulls.poses_of(ship.hull_piece.far_node.mesh).size(), 1, "one far mesh a ship")


func test_small_craft_cast_in_craft_alone() -> void:
	var ship: Ship = tw.player.ship
	var hull := ship.get_node("Hull") as MeshInstance3D
	_choose(CapitalShadows.ALL)
	assert_eq(hull.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	assert_eq(hull.layers & LightRig.SHADOW_CASTER_LAYER, 0)
	_choose(CapitalShadows.CRAFT)
	assert_eq(hull.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_ne(hull.layers & LightRig.SHADOW_CASTER_LAYER, 0)
	_choose(CapitalShadows.OFF)
	assert_eq(hull.layers & LightRig.SHADOW_CASTER_LAYER, 0)


func _choose(value: StringName) -> void:
	Settings.set_value(CapitalShadows.SETTING, value)


func _follow_setting(key: StringName, _value: Variant) -> void:
	if key == CapitalShadows.SETTING:
		CapitalShadows.apply(get_tree())


func _capital(type: StringName, distance_m: float) -> CapitalShip:
	var ship: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "EAS Agamemnon", Vector3.ZERO)
	assert_not_null(ship, "run scripts/gen_assets.sh, then import")
	tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -distance_m)), Basis.IDENTITY)
	return ship


func _drawn() -> FarHulls:
	await _ticks(4)
	var hulls: FarHulls = FarHulls.of(tw.world)
	hulls.refresh()
	return hulls


# The paths of what casts under `ship`, sorted.
func _casters(ship: CapitalShip) -> Array[String]:
	var out: Array[String] = []
	for node: Node in ship.find_children("*", "GeometryInstance3D", true, false):
		var drawn := node as GeometryInstance3D
		if drawn.visible and drawn.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and drawn.layers & LightRig.SHADOW_CASTER_LAYER != 0:
			out.append(String(ship.get_path_to(drawn)))
	out.sort()
	return out


# The meshes of the far batches that draw and cast.
func _casting(hulls: FarHulls) -> Dictionary:
	var out: Dictionary = {}
	for index: int in hulls.batches_drawn():
		var node: MultiMeshInstance3D = hulls.batch(index).node
		if node.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and node.layers & LightRig.SHADOW_CASTER_LAYER != 0:
			out[node.multimesh.mesh] = true
	return out
