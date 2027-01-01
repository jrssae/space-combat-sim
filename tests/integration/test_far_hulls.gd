extends TestSteps
## Capitals in the low-attention tier, drawn (`FarHulls`): every mesh a body would show out there is an instance in a batch all ships
## share, where the body would have it, its rotating sections turned on and its guns as they were aimed; the far mesh fades in over the
## full hull, a hulk is dark, and the ship is never both a body and instances and never neither. Real generated capitals, the player at
## the origin, a 10 km tier.

const OMEGA: StringName = &"ea_omega"
const NOVA: StringName = &"ea_nova"
const PRIMUS: StringName = &"centauri_primus"
const ASIMOV: StringName = &"ea_asimov"
const TEST_CRUISER: StringName = &"capital_test_cruiser"
const GEN_ASSETS_HINT: String = "run scripts/gen_assets.sh, then scripts/run_tests.sh (it imports first)"
const RADIUS_M: float = 10000.0
## Just past the edge, where the far mesh of every ship here has begun to fade in, wherever its middle lies.
const AT_THE_EDGE_M: float = 11300.0
const POSE := Basis(Vector3(0.6, 0.0, 0.8), Vector3(0.0, 1.0, 0.0), Vector3(-0.8, 0.0, 0.6))

var tw: TierWorld
var _saved: Dictionary = {}
var _camera: Camera3D


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	FarSwaps.set_step(0)  # whatever lens a test before this one looked through
	TierWorld.set_tier(RADIUS_M)
	tw = TierWorld.new()
	tw.build(self, 0, 0)
	tw.space.size = Vector2i(1920, 1080)
	_camera = Camera3D.new()
	_camera.far = 50000.0
	tw.player.ship.add_child(_camera)
	_camera.make_current()


func after_each() -> void:
	FarSwaps.set_step(0)
	FarSwaps.set_mode(FarMeshRange.Mode.AUTO)
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _capital(type: StringName, distance_m: float, label: String = "EAS Agamemnon") -> CapitalShip:
	var ship: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, label, Vector3.ZERO)
	assert_not_null(ship, GEN_ASSETS_HINT)
	tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -distance_m)), POSE)
	return ship


# The far hulls after a few ticks, drawn again now.
func _drawn(ticks: int = 4) -> FarHulls:
	await _ticks(ticks)
	var hulls: FarHulls = FarHulls.of(tw.world)
	assert_not_null(hulls, "a capital went into the tier")
	hulls.refresh()
	return hulls


# Where `ship`'s row is and how it is turned, in the World.
func _row(ship: CapitalShip) -> Transform3D:
	var state: Dictionary = tw.sim.core.tier_state(ship.get_instance_id())
	return Transform3D(state["basis"], state["position"])


func _far(ship: CapitalShip) -> Mesh:
	return ship.hull_piece.far_node.mesh


func _opacities(hulls: FarHulls, mesh: Mesh) -> Array:
	return Array(hulls.batches_of(mesh)).map(func(index: int) -> float: return hulls.batch(index).opacity)


# The turn the core has for its first rotating section.
func _turn(ship: CapitalShip) -> float:
	return tw.sim.core.capital_rotor_turns(ship.get_instance_id())[0]


# Whether `poses` has one at `wanted`.
func _has_pose(poses: Array[Transform3D], wanted: Transform3D) -> bool:
	return poses.any(func(at: Transform3D) -> bool: return at.origin.distance_to(wanted.origin) < 0.05 and at.basis.is_equal_approx(wanted.basis))


# What its hull draws under the fade of its far mesh: the level before that one, or its full mesh.
func _under(ship: CapitalShip) -> Mesh:
	var piece: RenderPiece = ship.hull_piece
	if piece.far_nodes.size() > 1:
		return piece.far_nodes[-2].mesh
	return piece.mesh() if piece.sections == null else piece.section_node(piece.sections.names()[0]).mesh


# Whether a nearer level of its piece stands in for `part` at the edge.
func _behind_a_level(ship: CapitalShip, part: Node3D) -> bool:
	var up: Node3D = part
	while up != ship:
		var piece := up.get_parent() as RenderPiece
		if piece != null and piece.far_nodes.size() > 1 and not piece.is_far_level(up):
			return true
		up = up.get_parent() as Node3D
	return false


func _section(name_of: String, ship: CapitalShip) -> MeshInstance3D:
	return ship.hull_piece.section_node(name_of)


func test_past_the_swap_a_capital_is_an_instance_of_each_far_mesh_with_its_drum_turned_on() -> void:
	var ship: CapitalShip = _capital(OMEGA, 16000.0)
	ship.rotors[0].angle = 1.0
	CapitalRotorRows.register(tw.sim.core, ship.get_instance_id(), ship.rotors)
	var hulls: FarHulls = await _drawn(10)
	assert_true(ship.is_tier_parked())
	assert_eq(hulls.shown, 1, "one ship, however many meshes it has")
	assert_eq(hulls.batches_drawn().size(), 2, "the hull and the drum: no marks, no full hull")
	assert_eq(_opacities(hulls, _far(ship)), [1.0])
	var turned: float = _turn(ship)
	assert_gt(turned, ship.rotors[0].angle, "the drum turns on in the tier")
	assert_true(_has_pose(hulls.poses_of(_far(ship)), _row(ship)), "the hull at its row")
	var drum := ship.rotors[0].visual_pivot.get_child(0) as RenderPiece
	var wanted: Transform3D = _row(ship) * Transform3D(Basis(ship.rotors[0].axis, turned), ship.rotors[0].pivot)
	assert_true(_has_pose(hulls.poses_of(drum.far_node.mesh), wanted), "the drum on its pivot, at its turn")


func test_at_the_edge_everything_its_body_shows_is_drawn_where_the_body_has_it() -> void:
	_camera.fov = 15.0
	for type: StringName in [OMEGA, NOVA, PRIMUS]:
		var ship: CapitalShip = _capital(type, AT_THE_EDGE_M)
		for pair: CapitalGunPair in ship.gun_pairs:  # aimed somewhere of its own, and drawn so
			pair.aimed += Vector2(0.4, 0.2)
			pair.take(pair.angle, pair.moving, pair.global_transform)
			pair.draw_turn(1.0)
		var hulls: FarHulls = await _drawn()
		assert_true(ship.is_tier_parked(), type)
		for rotor: CapitalRotor in ship.rotors:
			if rotor.spin_rad_s != 0.0:
				rotor.visual_pivot.transform = Transform3D(Basis(rotor.axis, _turn(ship)), rotor.pivot)
		var seen: int = 0
		for node: Node in ship.find_children("*", "MeshInstance3D", true, false):
			var part := node as MeshInstance3D
			var ends: float = part.visibility_range_end
			if part.mesh == null or not _shown_on(ship, part) or (ends > 0.0 and ends < AT_THE_EDGE_M) or _behind_a_level(ship, part):
				continue
			var at := Transform3D.IDENTITY
			var up: Node3D = part
			while up != ship:
				at = up.transform * at
				up = up.get_parent() as Node3D
			var mesh: Mesh = part.mesh
			if part is HullMarkNode:
				mesh = hulls._mark_quad
				at = at * Transform3D(Basis.from_scale(Vector3((part.mesh as QuadMesh).size.x, (part.mesh as QuadMesh).size.y, 1.0)), Vector3.ZERO)
			seen += 1
			assert_true(_has_pose(hulls.poses_of(mesh), _row(ship) * at), "%s: %s" % [type, ship.get_path_to(part)])
		if ship.tip_lights != null:
			assert_eq(hulls.poses_of(CapitalTipLights.shared_quad()).size(), ship.tip_lights.multimesh.instance_count, "%s: its tip lights" % type)
		var drawn: int = 0
		for index: int in hulls.batches_drawn():
			if hulls.batch(index).mesh != CapitalTipLights.shared_quad():
				drawn += hulls.instances_in(index).size()
		assert_eq(drawn, seen, "%s: and nothing more, nothing twice" % type)
		ship.leave_play()
		ship.free()
		await _ticks(2)


func _shown_on(ship: CapitalShip, part: Node3D) -> bool:
	var up: Node3D = part
	while up != ship:
		if not up.visible:
			return false
		up = up.get_parent() as Node3D
	return true


func test_the_far_mesh_fades_in_from_the_edge_on_over_what_is_nearer() -> void:
	for type: StringName in [OMEGA, PRIMUS]:
		var ship: CapitalShip = _capital(type, 11450.0)
		var other: CapitalShip = _capital(type, 12050.0, "EAS Hyperion")
		var hulls: FarHulls = await _drawn()
		assert_lt(ship.global_position.length(), ship.hull_piece.far_node.visibility_range_begin - ship.hull_piece.far_node.visibility_range_begin_margin,
				"%s: its body would not have begun to" % type)
		assert_eq(hulls.poses_of(_under(ship)).size(), 2, "%s: both hulls whole under it: neither far mesh is" % type)
		var opacities: Array = _opacities(hulls, _far(ship))
		assert_eq(opacities.size(), 2, "%s: each at its own step of the fade" % type)
		assert_lt(opacities.min(), 0.4, "%s: it has only begun" % type)
		assert_gt(opacities.max(), 0.8, "%s: it is nearly over" % type)
		for index: int in hulls.batches_of(_far(ship)):
			assert_almost_eq(hulls.batch(index).node.transparency, 1.0 - hulls.batch(index).opacity, 1e-6)
		for gone: CapitalShip in [ship, other]:
			gone.leave_play()
			gone.free()
		await _ticks(2)


func test_the_near_level_is_drawn_at_the_edge() -> void:
	var ship: CapitalShip = _capital(OMEGA, 11050.0)
	var hulls: FarHulls = await _drawn()
	assert_eq(ship.hull_piece.far_nodes.size(), 2, GEN_ASSETS_HINT)
	assert_eq(_opacities(hulls, ship.hull_piece.far_nodes[0].mesh), [1.0], "whole, as on its body")
	assert_eq(hulls.poses_of(_section("bow", ship).mesh).size(), 0, "nothing of the full hull")
	assert_eq(hulls.batches_of(hulls._mark_quad).size(), 0, "nor its marks, which ride it")


func test_a_long_lens_keeps_the_full_hull_in_the_tier() -> void:
	var ship: CapitalShip = _capital(OMEGA, 15000.0)
	var hulls: FarHulls = await _drawn()
	assert_eq(_opacities(hulls, _far(ship)), [1.0], "at 70 degrees its far mesh")
	_camera.fov = 6.0
	FarSwaps.update(_camera)
	hulls.refresh()
	assert_eq(_opacities(hulls, _far(ship)), [], "at 6 it is as large on screen as at 1.1 km")
	assert_eq(hulls.poses_of(_section("bow", ship).mesh).size(), 1)
	_camera.fov = 70.0
	FarSwaps.update(_camera)
	hulls.refresh()
	assert_eq(_opacities(hulls, _far(ship)), [1.0], "a cut back is whole at once")


func test_at_the_edge_body_and_row_agree_at_every_scale() -> void:
	var ship: CapitalShip = _capital(OMEGA, 11050.0)
	var hulls: FarHulls = await _drawn()
	assert_true(ship.is_tier_parked())
	var far: MeshInstance3D = ship.hull_piece.far_node
	var near: MeshInstance3D = ship.hull_piece.far_nodes[0]
	for step: int in [0, 1, 4, 12, 38, 60]:
		FarSwaps.set_step(step)
		hulls.refresh()
		var behind: bool = 11050.0 > near.visibility_range_begin + near.visibility_range_begin_margin
		assert_eq(behind, step <= 4, "step %d: on a body here the near level is whole" % step)
		assert_eq(hulls.poses_of(_section("bow", ship).mesh).size(), 0 if behind else 1, "step %d: and so on its row" % step)
		assert_lt(11050.0, far.visibility_range_begin - far.visibility_range_begin_margin, "step %d: the body's far mesh has not begun" % step)
		for opacity: float in _opacities(hulls, _far(ship)):
			assert_lt(opacity, 0.1, "step %d" % step)


func test_coming_back_the_instances_go_the_tick_the_body_shows_and_the_drum_stands_where_it_was() -> void:
	var ship: CapitalShip = _capital(OMEGA, 11200.0)
	var hulls: FarHulls = await _drawn(20)
	var drawn: float = _turn(ship)
	assert_gt(hulls.batches_drawn().size(), 0)
	Settings.set_value(&"tier_radius_m", 30000.0)
	await _ticks(1)
	hulls.refresh()
	assert_false(ship.is_tier_parked())
	assert_true(ship.visible, "its body shows")
	assert_eq(hulls.batches_drawn().size(), 0, "and nothing else of it: never both")
	assert_eq(hulls.shown, 0)
	assert_almost_eq(angle_difference(drawn, ship.rotors[0].angle), 0.0, 3.0 * ship.rotors[0].spin_rad_s / Engine.physics_ticks_per_second, "the drum did not jump")


func test_a_ship_lost_in_the_tier_breaks_up_with_its_drum_as_it_was_drawn() -> void:
	var ship: CapitalShip = _capital(OMEGA, 14000.0)
	await _drawn(60)
	var drawn: float = _turn(ship)
	TierDirector.current().forget_capital(ship)
	assert_almost_eq(ship.rotors[0].angle, drawn, 1e-6)
	assert_false(bool(tw.sim.core.tier_has(ship.get_instance_id())))


func test_a_hulk_is_dark_and_lit_again_when_it_is_whole() -> void:
	_camera.fov = 15.0
	for distance_m: float in [11200.0, 26000.0]:
		var ship: CapitalShip = _capital(NOVA, distance_m)
		var hulls: FarHulls = await _drawn()
		var lit: Material = _material(hulls, _far(ship))
		assert_gt(hulls.poses_of(CapitalTipLights.shared_quad()).size(), 0, "its tips are lit")
		ship.scuttle()
		hulls.refresh()
		assert_eq(hulls.shown, 1)
		assert_eq(hulls.poses_of(CapitalTipLights.shared_quad()).size(), 0, "they go out with it, at once")
		var material: Material = _material(hulls, _far(ship))
		assert_ne(material, lit, "its glow is out on a copy, so its sisters stay lit")
		for index: int in hulls.batches_drawn():
			var batch: FarHullBatch = hulls.batch(index)
			if batch.mesh != hulls._mark_quad:
				assert_null(CapitalHulkLights.dark_copy(batch.node.material_override if batch.node.material_override != null \
						else batch.node.multimesh.mesh.surface_get_material(0)), "nothing on it glows")
		ship._on_restored()
		hulls.refresh()
		assert_same(_material(hulls, _far(ship)), lit, "its lights are on again")
		ship.leave_play()
		ship.free()
		await _ticks(2)


# The material `mesh` is drawn in now.
func _material(hulls: FarHulls, mesh: Mesh) -> Material:
	var node: MultiMeshInstance3D = hulls.batch(hulls.batches_of(mesh)[0]).node
	return node.material_override if node.material_override != null else node.multimesh.mesh.surface_get_material(0)


func test_ships_of_a_type_share_their_draw_calls_whatever_they_are_called_and_colored() -> void:
	var a: CapitalShip = _capital(ASIMOV, 16000.0, "Asimov")
	var b: CapitalShip = _capital(ASIMOV, 18000.0, "Heinlein")
	b.skin_variant = 3.0
	var hulls: FarHulls = await _drawn()
	assert_eq(hulls.batches_drawn().size(), 2, "the hull and the band")
	var hull: PackedFloat32Array = hulls.buffer_of(hulls.batches_of(_far(a))[0])
	assert_eq(hull.size(), 2 * FarHulls.STRIDE)
	var colors: Array = [hull[12], hull[FarHulls.STRIDE + 12]]
	colors.sort()
	var wanted: Array = [a.skin_variant, b.skin_variant]
	wanted.sort()
	assert_eq(colors, wanted, "each in its own coloring")


func test_the_letters_of_a_lit_name_share_a_draw_call() -> void:
	_capital(NOVA, 11200.0, "EAS Agamemnon")
	var hulls: FarHulls = await _drawn()
	var atlas: Dictionary = {"chars": "ABC", "columns": 6, "glyph_height_share": 0.65}
	var texture := ImageTexture.create_from_image(Image.create(4, 4, false, Image.FORMAT_RGBA8))
	var mark: Dictionary = {"name": "lit", "text": "name", "height_m": 10.0, "position": [0.0, 0.0, 0.0], "normal": [1.0, 0.0, 0.0], "up": [0.0, 1.0, 0.0],
		"glow": {"lamp": [0.0, 9.0, 9.0], "direction": [0.0, -0.7, -0.7], "outer_deg": 60.0, "inner_deg": 5.0, "range_m": 90.0, "colour": [1.0, 1.0, 1.0], "strength": 1.0}}
	var found: Dictionary = {}
	for text: String in ["ABC", "CCAB"]:
		for i: int in text.length():
			var letter: HullMarkNode = autofree(HullMarkNode.create(mark, text, i, atlas, texture, "lit_far.png"))
			var row: Array = hulls._mark_batch(letter.paint, FarHullBatch.Glow.LIT)
			found[row[0]] = true
			var cell: Vector4 = (letter.paint as ShaderMaterial).get_shader_parameter(&"cell")
			assert_almost_eq((row[1] as Color).a, cell.w, 1e-4, "its place along the name goes with the instance, not the material")
	assert_eq(found.size(), 1, "whatever the ships are called")


func test_more_ships_at_the_edge_add_instances_and_no_nodes() -> void:
	for k: int in 3:
		_capital(NOVA, 11200.0 + 10.0 * k, "EAS Agamemnon")
	var hulls: FarHulls = await _drawn()
	var nodes: int = hulls.get_child_count()
	var draws: int = hulls.batches_drawn().size()
	for k: int in 6:
		_capital(NOVA, 11200.0 + 5.0 * k, "EAS Memnon")
	hulls = await _drawn()
	assert_eq(hulls.shown, 9)
	assert_eq(hulls.batches_drawn().size(), draws, "the letters of any name share a draw call")
	assert_eq(hulls.get_child_count(), nodes)


func test_a_types_look_is_ready_before_any_of_its_ships_goes_into_the_tier() -> void:
	for type: StringName in [OMEGA, NOVA]:
		_capital(type, 5000.0)
	var hulls: FarHulls = FarHulls.of(tw.world)
	for frame: int in 3:
		await get_tree().process_frame
	assert_eq(hulls.class_count(), 2, "built as they were spawned, one a frame")
	assert_eq(hulls.batches_drawn().size(), 0)
	var nodes: int = hulls.get_child_count()
	assert_gt(nodes, 20)
	for node: Node in hulls.get_children():
		assert_false((node as MultiMeshInstance3D).visible, "nothing out there to draw")
	for type: StringName in [OMEGA, NOVA]:
		_capital(type, 16000.0)
	hulls = await _drawn()
	assert_eq(hulls.shown, 2)
	assert_eq(hulls.class_count(), 2)
	assert_eq(hulls.get_child_count(), nodes, "nothing left to build")


func test_a_fleet_goes_in_over_a_few_ticks_and_every_ship_of_it_is_drawn_all_along() -> void:
	var ships: Array[CapitalShip] = []
	for k: int in 2 * TierDirector.HANDOVERS_PER_TICK / TierDirector.CAPITAL_HANDOVERS + 3:
		ships.append(_capital(ASIMOV, 12000.0 + 500.0 * k))
	var before: int = 0
	for tick: int in 6:
		await _ticks(1)
		var hulls: FarHulls = FarHulls.of(tw.world)
		hulls.refresh()
		var parked: Array = ships.filter(func(s: CapitalShip) -> bool: return s.is_tier_parked())
		assert_eq(hulls.shown, parked.size(), "every row is drawn")
		for ship: CapitalShip in ships:
			assert_ne(ship.is_tier_parked(), ship.visible, "each by its row or its body")
			assert_eq(_has_pose(hulls.poses_of(_far(ship)), _row(ship)) if ship.is_tier_parked() else true, true, "whole from the first frame")
		assert_lte(parked.size() - before, TierDirector.HANDOVERS_PER_TICK / TierDirector.CAPITAL_HANDOVERS, "no tick parks many")
		before = parked.size()
	assert_eq(before, ships.size())


func test_a_piece_with_no_far_mesh_keeps_its_full_one() -> void:
	var ship: CapitalShip = _capital(TEST_CRUISER, 14000.0)
	var hulls: FarHulls = await _drawn()
	var rotor := ship.rotors[0].visual_pivot.get_child(0) as RenderPiece
	assert_null(rotor.far_node, "it is lighter than a far mesh would be")
	assert_eq(hulls.poses_of(rotor.mesh()).size(), 1)
	assert_eq(hulls.poses_of(_far(ship)).size(), 1)


func test_the_console_mode_holds_in_the_tier() -> void:
	var ship: CapitalShip = _capital(OMEGA, 16000.0)
	var hulls: FarHulls = await _drawn()
	FarSwaps.set_mode(FarMeshRange.Mode.FULL)
	hulls.refresh()
	assert_eq(hulls.poses_of(_far(ship)).size(), 0, "full hulls at every range")
	assert_eq(hulls.poses_of(_section("bow", ship).mesh).size(), 1)
	FarSwaps.set_mode(FarMeshRange.Mode.FAR)
	hulls.refresh()
	assert_eq(_opacities(hulls, _far(ship)), [1.0])
	assert_eq(hulls.poses_of(_section("bow", ship).mesh).size(), 0)
	FarSwaps.set_mode(FarMeshRange.Mode.FAR, 0)
	hulls.refresh()
	assert_eq(_opacities(hulls, ship.hull_piece.far_nodes[0].mesh), [1.0], "level 1 alone")
	assert_eq(_opacities(hulls, _far(ship)), [])
	assert_eq(hulls.poses_of(_section("bow", ship).mesh).size(), 0)


func test_a_rebase_moves_everything_drawn_at_once() -> void:
	var ship: CapitalShip = _capital(OMEGA, 11200.0)
	var hulls: FarHulls = await _drawn()
	var was: Array[Transform3D] = []
	for index: int in hulls.batches_drawn():
		was.append(hulls.batch(index).node.global_transform * hulls.instances_in(index)[0])
	var offset := Vector3(1000.0, 0.0, 0.0)
	tw.world.rebase(offset)
	var now: PackedInt32Array = hulls.batches_drawn()
	assert_eq(now.size(), was.size())
	for k: int in now.size():
		assert_almost_eq((hulls.batch(now[k]).node.global_transform * hulls.instances_in(now[k])[0]).origin, was[k].origin - offset, Vector3.ONE * 1e-2)
	assert_true(ship.is_tier_parked())


func test_one_thread_and_six_draw_the_same() -> void:
	var before: Variant = Settings.get_value(&"perf_threads")
	var drawn: Array = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		tw.free_world()
		await get_tree().physics_frame
		SimClock.reset()
		tw = TierWorld.new()
		tw.build(self, 0, 0)
		tw.space.size = Vector2i(1920, 1080)
		for k: int in 8:
			var ship: CapitalShip = _capital([OMEGA, NOVA, PRIMUS, ASIMOV][k % 4], 11200.0 + 900.0 * k)
			ship.linear_velocity = Vector3(10.0 * k, 0.0, 40.0)
		var hulls: FarHulls = FarHulls.of(tw.world)
		hulls.prepare_all()  # the batches in one order
		while SimClock.ticks < 90:
			await get_tree().physics_frame
		hulls.refresh()
		var batches: Array = []
		for index: int in hulls.batches_drawn():
			batches.append([index, hulls.buffer_of(index)])
		assert_eq(hulls.shown, 8)
		drawn.append(batches)
	Settings.set_value(&"perf_threads", before)
	assert_eq(drawn[0].size(), drawn[1].size())
	assert_true(drawn[0] == drawn[1], "every instance of every batch, bit for bit")
