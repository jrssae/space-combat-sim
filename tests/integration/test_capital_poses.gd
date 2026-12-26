extends TestSteps
## A capital's parts with two poses (`CapitalPosedPart`, `CapitalPoses`): open at first, closed while the ship fights, has a craft
## docking or is asked to, the same near and in the low-attention tier, on the near mesh, the far mesh, the body, the hit surface and the wreck.
## The hull is the plain test cruiser, its ring given two poses (`posed_hull.gd`).

const PosedHull = preload("res://tests/fixtures/posed_hull.gd")
const TYPE: StringName = &"capital_test_cruiser"
const RADIUS_M: float = 10000.0
const MOVE_TICKS: int = int(PosedHull.MOVE_S * 60.0)

var tw: TierWorld
var _saved: Dictionary = {}


func before_all() -> void:
	PosedHull.forget_meshes()


func after_all() -> void:
	PosedHull.forget_meshes()


func before_each() -> void:
	_saved = TierWorld.save_settings()
	Factions.reset()
	TierWorld.set_tier(RADIUS_M)
	tw = TierWorld.new()
	tw.build(self, 0, 0)


func after_each() -> void:
	tw.free_world()
	TierWorld.restore_settings(_saved)
	Factions.reset()


func _spawn(distance_m: float = 1000.0, label: String = "TEST CRUISER", spec: ShipSpec = PosedHull.make()) -> CapitalShip:
	var ship: CapitalShip = CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, label, Vector3.ZERO, spec)
	assert_not_null(ship, "run scripts/gen_assets.sh, then import")
	if ship != null:
		tw.world.spawn(ship, tw.world.to_universe(Vector3(0.0, 0.0, -distance_m)))
	return ship


func _part(ship: CapitalShip) -> CapitalPosedPart:
	return ship.rotors[0] as CapitalPosedPart


# Where the part stands on its hull at `share` closed.
func _stands(ship: CapitalShip, share: float) -> Transform3D:
	var part: CapitalPosedPart = _part(ship)
	return Transform3D(Basis(part.axis, deg_to_rad(PosedHull.CLOSED_DEG) * share), part.pivot)


func test_it_stands_open_and_closes_in_its_time_while_anyone_holds_it() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	var part: CapitalPosedPart = _part(ship)
	assert_eq(ship.poses.parts.size(), 1)
	assert_false(ship.poses.is_shut())
	assert_eq(part.angle, 0.0, "open, as it was built")
	ship.poses.hold_closed(&"a", true)
	ship.poses.hold_closed(&"b", true)
	await _ticks(MOVE_TICKS / 2)
	assert_almost_eq(part.closed_share(), 0.5, 0.05, "half way in half its time")
	assert_false(ship.poses.is_settled())
	part.draw_turn(0.5)
	assert_between(part.visual_pivot.transform.basis.get_euler().z, part.angle, 0.0, "a frame draws it between two ticks")
	await _ticks(MOVE_TICKS)
	assert_true(ship.poses.is_settled())
	assert_eq(part.closed_share(), 1.0)
	part.draw_turn(1.0)
	assert_true(part.visual_pivot.transform.is_equal_approx(_stands(ship, 1.0)), "its picture")
	assert_lt(part.global_position.distance_to((ship.global_transform * _stands(ship, 1.0)).origin), 0.5, "its body, which the hit surface follows")
	assert_true((ship.global_basis.inverse() * part.global_basis).is_equal_approx(_stands(ship, 1.0).basis))
	ship.poses.hold_closed(&"a", false)
	assert_true(ship.poses.is_shut(), "the other still holds it")
	ship.poses.hold_closed(&"b", false)
	await _ticks(MOVE_TICKS + 5)
	assert_eq(part.angle, 0.0, "open again, exactly")


func test_a_fight_closes_it_until_it_has_been_calm() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	ship.poses.look(&"approach")
	assert_false(ship.poses.is_shut(), "on its way to a fight it is in none")
	ship.poses.look(&"engage")
	assert_true(ship.poses.is_shut())
	ship.poses.look(&"idle")
	assert_true(ship.poses.is_shut(), "it waits until it is calm")
	SimClock.advance(CapitalFight.DEFAULT_CALM_S + 0.01)  # past it: the difference of two times is rounded
	ship.poses.look(&"idle")
	assert_false(ship.poses.is_shut())
	ship.damageable.apply_hit(_hit(ship))
	await _ticks(35)
	assert_true(ship.poses.is_shut(), "a hit is a fight, seen twice a second")


func _hit(ship: CapitalShip) -> HitInfo:
	var info := HitInfo.new()
	info.damage = 5.0
	info.point = ship.global_position
	return info


func test_a_craft_docking_closes_it() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	var dock := ShipDock.new()
	ship.dock = dock
	ship.poses.look(&"idle")
	assert_false(ship.poses.is_shut(), "a dock with nobody at it")
	dock.entries().append({})
	ship.poses.look(&"idle")
	assert_true(ship.poses.is_shut())
	assert_string_contains(ship.poses.describe(), "docking")
	dock.entries().clear()
	ship.poses.look(&"idle")
	assert_false(ship.poses.is_shut())
	ship.dock = null
	dock.free()


func test_without_power_it_stays_as_it_is() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	assert_true(ship.scuttle())
	ship.poses.hold_closed(&"a", true)
	await _ticks(20)
	assert_eq(_part(ship).angle, 0.0)


func test_it_opens_at_once_when_the_ship_goes_back_to_its_pool() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	ship.poses.hold_closed(&"a", true)
	await _ticks(MOVE_TICKS + 5)
	ship.poses.reset()
	await _ticks(2)
	assert_eq(_part(ship).angle, 0.0, "in play too: the core has it open")
	ship.poses.hold_closed(&"a", true)
	await _ticks(MOVE_TICKS + 5)
	ship.stow()
	assert_eq(_part(ship).angle, 0.0)
	assert_false(ship.poses.is_shut())


func test_far_away_it_moves_on_and_its_far_mesh_with_it() -> void:
	var ship: CapitalShip = _spawn(16000.0)
	await _ticks(10)
	assert_true(ship.is_tier_parked())
	ship.poses.hold_closed(&"a", true)
	await _ticks(MOVE_TICKS / 2)
	var id: int = ship.get_instance_id()
	assert_almost_eq(tw.sim.core.capital_rotor_turns(id)[0] / _part(ship).closed_at, 0.5, 0.05, "the tier turns it on")
	await _ticks(MOVE_TICKS)
	var hulls: FarHulls = FarHulls.of(tw.world)
	hulls.refresh()
	var state: Dictionary = tw.sim.core.tier_state(id)
	var wanted: Transform3D = Transform3D(state["basis"], state["position"]) * _stands(ship, 1.0)
	var picture := _part(ship).visual_pivot.get_child(0) as RenderPiece
	var drawn: Mesh = picture.far_node.mesh if picture.far_node != null else picture.mesh()
	assert_true(hulls.poses_of(drawn).any(func(at: Transform3D) -> bool:
		return at.origin.distance_to(wanted.origin) < 0.1 and at.basis.is_equal_approx(wanted.basis)), "drawn closed")
	assert_true(tw.sim.core.far_pose(_part(ship).get_instance_id()).basis.is_equal_approx(wanted.basis), "and shots meet it so")
	TierWorld.set_tier(0.0)
	await _ticks(5)
	assert_false(ship.is_tier_parked())
	assert_eq(_part(ship).closed_share(), 1.0, "its body comes back closed")


func test_out_of_jolt_its_shapes_rest_on_the_hull_where_it_stands() -> void:
	var near_m: Variant = Settings.get_value(&"ai_think_near_m")
	Settings.set_value(&"ai_think_near_m", 500.0)
	var ship: CapitalShip = _spawn(5000.0)
	await _ticks(5)
	var part: CapitalPosedPart = _part(ship)
	assert_false(part.moving)
	ship.poses.hold_closed(&"a", true)
	await _ticks(MOVE_TICKS + 5)
	assert_true(ship.poses.is_settled())
	assert_false(part.moving, "its shapes on the hull stand for it")
	var first: CollisionShape3D = part.find_children("*", "CollisionShape3D", false, false)[0]
	var found: int = 0
	for owner_id: int in ship.get_shape_owners():
		if ship.shape_owner_get_owner(owner_id) == part:
			assert_true(ship.shape_owner_get_transform(owner_id).is_equal_approx(_stands(ship, 1.0) * first.transform), "closed")
			found += 1
			break
	assert_eq(found, 1, "it has shapes on the hull")
	Settings.set_value(&"ai_think_near_m", near_m)


func test_the_wreck_has_it_as_it_stood_and_a_gate_needs_no_more_than_its_way() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	ship.poses.hold_closed(&"a", true)
	await _ticks(MOVE_TICKS + 5)
	var wreck: CapitalBreakup = CapitalBreakup.from_ship(ship, ship.global_transform, Vector3.ZERO, Vector3.ZERO, null)
	assert_true(wreck.poses[wreck.names.find("habitat")].basis.is_equal_approx(_stands(ship, 1.0).basis))
	var places: PackedVector3Array = _part(ship).places_of(Vector3(10.0, 0.0, 3.0))
	assert_almost_eq(places[0], _part(ship).pivot + Vector3(10.0, 0.0, 3.0), Vector3.ONE * 1e-4, "from open")
	assert_almost_eq(places[-1], _stands(ship, 1.0) * Vector3(10.0, 0.0, 3.0), Vector3.ONE * 1e-4, "to closed")
	assert_not_null(GateFit.of_capital(ship))


func test_a_fifth_of_its_ships_wear_the_second_paint_on_every_mesh() -> void:
	var worn: Dictionary = {}
	for i: int in 40:
		var label: String = "PLAIN %d" % i
		worn[HullSheenMaterial.variant_for({HullSheenMaterial.VARIANT_SHARE: 0.2}, label)] = label
	assert_eq(worn.size(), 2, "both paints among 40 names")
	for variant: float in worn:
		var ship: CapitalShip = _spawn(1000.0 + 2000.0 * variant, worn[variant])
		var again: CapitalShip = CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, worn[variant], Vector3.ZERO, PosedHull.make())
		assert_eq(again.skin_variant, ship.skin_variant, "the same name, the same paint")
		again.free()
		assert_eq(ship.skin_variant, variant)
		for piece: RenderPiece in [ship.hull_piece, _part(ship).visual_pivot.get_child(0) as RenderPiece]:
			for node: MeshInstance3D in piece.outside_nodes():
				assert_eq(float(node.get_instance_shader_parameter(HullSheenMaterial.VARIANT_PARAMETER)), variant, "%s of %s" % [node.name, piece.name])


func test_the_emitters_are_read_and_a_broken_hull_is_not_built() -> void:
	var ship: CapitalShip = _spawn()
	assert_eq(ship.beam_focus.names.size(), 4)
	assert_eq(ship.beam_focus.meeting_name, "meeting")
	var no_meeting: Dictionary = PosedHull.focus_entries()
	no_meeting.erase("meeting_point")
	assert_null(CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, "BROKEN", Vector3.ZERO, PosedHull.make(no_meeting)))
	var no_time: ShipSpec = PosedHull.make()
	no_time.set("swing", {"closed_deg": 40.0})
	assert_null(CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, "BROKEN", Vector3.ZERO, no_time))
	var plain: CapitalShip = CapitalShip.create(TYPE, Factions.EARTH_ALLIANCE, "PLAIN", Vector3.ZERO)
	assert_null(plain.poses, "a hull without such parts has nothing to move")
	assert_null(plain.beam_focus)
	plain.free()


func test_the_console_holds_them_closed_and_says_how_they_stand() -> void:
	var ship: CapitalShip = _spawn()
	await _ticks(5)
	assert_true(_console("capital focus %s" % ship.name).ok)
	assert_true(_console("capital parts close").ok)
	assert_true(ship.poses.is_shut())
	await _ticks(MOVE_TICKS + 5)
	assert_string_contains(_console("capital parts").text(), "closed")
	assert_false(_console("capital parts ajar").ok)
	assert_true(_console("capital parts free").ok)
	assert_false(ship.poses.is_shut())
