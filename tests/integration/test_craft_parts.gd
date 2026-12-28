extends RaidCase
## A small civilian craft's drive and turrets as parts of their own (`CraftParts`): what a shot takes, near and far, and when the
## craft is adrift.

const TYPE: StringName = &"saturn_3_freighter"


func _craft(far: bool = false) -> Combatant:
	_open(0, 0, far)
	var body: RigidBody3D = _prey(TYPE, Vector3(0.0, 0.0, -FAR_M if far else -8000.0))
	return tw.pool.combatant_of(body)


# A bolt that lands `at` in the craft's frame.
func _shoot(c: Combatant, at: Vector3, damage: float, cause: StringName = HitInfo.CAUSE_BOLT) -> void:
	var pose: Array = TierDirector.row_pose(c.ship)
	var frame: Transform3D = c.ship.global_transform if pose.is_empty() else pose[0]
	c.damageable.apply_hit(HitInfo.new(c.damageable.get_instance_id(), 0, Factions.RAIDERS, damage, frame * at, Vector3.ZERO, 0.0, cause))


static func _nozzle(c: Combatant) -> Vector3:
	var layout: ThrusterLayout = c.ship.get_layout()
	for i: int in layout.nozzle_count():
		if ThrusterLayout.is_main_group(layout.nozzle_groups[i]):
			return layout.nozzle_positions[i]
	return Vector3.ZERO


func test_a_shot_on_the_drive_spares_half_the_hull() -> void:
	var c: Combatant = _craft()
	var whole: float = c.damageable.hull.max_hp
	var drive: float = c.parts.engine_hp
	assert_almost_eq(drive, whole * CraftParts.rule("engine_share"), 0.001)
	_shoot(c, _nozzle(c), 20.0)
	assert_almost_eq(c.parts.engine_hp, drive - 20.0, 0.001)
	assert_almost_eq(c.damageable.hull.hp, whole - 10.0, 0.001)
	_shoot(c, Vector3.ZERO, 20.0)
	assert_almost_eq(c.damageable.hull.hp, whole - 30.0, 0.001, "amidships it takes the whole of it")
	_shoot(c, _nozzle(c), 20.0, HitInfo.CAUSE_RAM)
	assert_almost_eq(c.damageable.hull.hp, whole - 50.0, 0.001, "a ram hurts the hull, wherever it strikes")
	assert_almost_eq(c.parts.engine_hp, drive - 20.0, 0.001)
	_shoot(c, _nozzle(c), drive + 100.0)
	assert_almost_eq(c.damageable.hull.hp, whole - 150.0 - 0.5 * drive, 0.001, "what a heavy round has over goes on into the hull")


func test_a_craft_with_its_drive_shot_out_brakes_on_its_retros_near_and_far() -> void:
	for far: bool in [false, true]:
		var c: Combatant = _craft(far)
		await _seconds(1.0)
		assert_eq(c.ship.has_meta(TierDirector.TIER_META), far)
		assert_false(StoppedShips.cannot_move(c.ship))
		_shoot(c, _nozzle(c), c.parts.engine_hp)
		assert_true(c.ship.adrift)
		assert_true(StoppedShips.cannot_move(c.ship))
		assert_eq(Array(tw.sim.core.craft_parts(c.ship.get_instance_id())), [0, 2], "the core knows: no engine, two guns")
		await _seconds(0.2)
		var pose: Array = TierDirector.row_pose(c.ship)
		var before: Vector3 = pose[1] if far else c.ship.linear_velocity
		await _seconds(3.0)
		pose = TierDirector.row_pose(c.ship)
		var spec: ShipSpec = c.ship.spec
		var brakes_mps2: float = 2.0 * spec.pod_retro_thrust / spec.mass
		var slowed: float = before.length() - (pose[1] if far else c.ship.linear_velocity as Vector3).length()
		assert_between(slowed, 2.0 * brakes_mps2, 3.2 * brakes_mps2, "real thrust, its two retros, and no more")
		if not far:
			assert_eq(c.ship.get_flight_output().main_levels, PackedFloat64Array([0.0, 0.0]), "its engines are dark")
		pose = TierDirector.row_pose(c.ship)
		before = pose[1] if far else c.ship.linear_velocity
		c.parts.mend_engines(0.5)
		assert_false(c.ship.adrift, "under way again")
		assert_almost_eq(c.parts.engine_hp, 0.5 * c.parts.engine_max, 0.001)
		await _seconds(3.0)
		pose = TierDirector.row_pose(c.ship)
		assert_gt((pose[1] if far else c.ship.linear_velocity as Vector3).distance_to(before), 1.0, "and it flies")


func test_a_turret_shot_out_is_silent_until_the_craft_is_whole() -> void:
	var c: Combatant = _craft()
	_shoot(c, c.turrets[0].position, c.parts.gun_hp[0])
	assert_true(c.turrets[0].knocked_out)
	assert_false(c.turrets[1].knocked_out)
	assert_eq(int(tw.sim.core.craft_parts(c.ship.get_instance_id())[1]), 1)
	_shoot(c, _nozzle(c), c.parts.engine_hp)
	c.damageable.restore()
	assert_false(c.turrets[0].knocked_out)
	assert_false(c.ship.adrift)
	assert_eq(Array(tw.sim.core.craft_parts(c.ship.get_instance_id())).slice(1), [2])


func test_only_civilians_nobody_flies_have_parts() -> void:
	_open(1)
	assert_null(_wing(1, Vector3(0.0, 0.0, -8000.0))[0].parts)
	assert_null(tw.player.parts)
	for type: StringName in ShipCatalog.data().civilian_pool():
		tw.pool.prepare(type, 1)
		var c: Combatant = tw.pool.acquire("C", tw.world.to_universe(Vector3(0.0, 900.0, 0.0)), Basis.IDENTITY, Vector3.ZERO, null, type)
		assert_not_null(c.parts, "%s has a drive to shoot out" % type)
		tw.pool.release(c)
