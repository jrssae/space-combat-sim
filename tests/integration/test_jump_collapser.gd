extends CollapserCase
## A battlecrab that sees an enemy about to jump fires once at its point from 9 km or less (`JumpCollapser`): the point collapses 2 s after
## the hit, takes the ships in and near it along and throws their pieces outward; one that breaks off in time or is through lives.

var _threads_backup: Variant


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	super.before_each()


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


func test_it_fires_once_at_an_enemys_point_which_collapses_two_seconds_after_the_hit() -> void:
	_scene(Vector3(4000.0, 0.0, 3000.0))
	await _fly(3.0)
	assert_eq(collapser.fired_count, 0, "nobody is about to jump")
	assert_eq(_vein_glow(), 0.0, "its veins are dark")
	var point: JumpVortex = _open_point(400.0)
	await _fly(1.5)
	assert_gt(_vein_glow(), 0.3, "they light up as the ball grows")
	assert_true(collapser.ball_of(crab) != null and collapser.ball_of(crab).visible)
	await _until("collapsed")
	assert_true(at_s.has("collapsed"))
	assert_almost_eq(float(at_s["collapsed"]) - float(at_s["hit"]), 2.0, 0.2)
	assert_eq(point.phase_name(), "end_flash")
	assert_eq(pool.last_collapse, JumpCapability.SHOT)
	assert_eq(collapser.fired_count, 1)
	assert_false(JumpCapability.is_destroyed(enemy), "400 m off, at rest: it lives")
	await _fly(12.0)
	assert_eq(collapser.fired_count, 1, "never at a closed point")
	assert_eq(_vein_glow(), 0.0, "and its veins are dark again")
	assert_null(collapser.ball_of(crab))


func test_the_funnel_is_seen_to_tear_from_the_hit_on_and_to_burst_at_the_collapse() -> void:
	_scene(Vector3(4000.0, 0.0, 3000.0))
	var point: JumpVortex = _open_point(400.0)
	var children: int = point.get_child_count()
	await _until("hit")
	await _ticks(2)
	assert_not_null(point.ruin.blast, "at once")
	await _fly(1.8)
	assert_not_null(point.ruin.blast, "and to the end")
	await _until("collapsed")
	await _ticks(3)
	assert_true(point.funnel.visible and point.ruin.blast != null, "it bursts")
	await _fly(3.0)
	assert_null(point.ruin.blast)
	assert_false(point.is_active())
	assert_eq(point.get_child_count(), children)
	assert_eq(point.funnel.get_instance_shader_parameter(VortexRuin.WOUND), Vector4.ZERO)


func test_the_ball_is_not_there_before_the_funnel_is_open() -> void:
	_scene(Vector3(600.0, 0.0, 300.0))
	var point: JumpVortex = _open_point(400.0)
	await _until("hit")
	assert_true(point.is_open_for(JumpVortex.Direction.DEPARTURE), "at %.1f s, %s" % [point.age_s, point.phase_name()])


func test_out_of_range_or_at_a_friends_or_an_arrivals_point_it_does_not_fire() -> void:
	_scene(Vector3(0.0, 0.0, 9400.0))
	_open_point(400.0)
	await _fly(15.0)
	assert_eq(collapser.fired_count, 0, "9.8 km off")
	crab.global_position = Vector3(4000.0, 0.0, 0.0)
	pool.stop_all()
	enemy.jump_drive.fire(SimClock.now() - enemy.jump_drive.recharge_s - 1.0)
	enemy.set_faction(&"shadows")
	_open_point(400.0)
	await _fly(15.0)
	assert_eq(collapser.fired_count, 0, "its own side's")
	pool.stop_all()
	enemy.jump_drive.fire(SimClock.now() - enemy.jump_drive.recharge_s - 1.0)
	enemy.set_faction(Factions.EARTH_ALLIANCE)
	pool.open_for(world.to_universe(enemy.global_position), Vector3.FORWARD, 60.0, JumpVortex.Direction.ARRIVAL, false, enemy)
	await _fly(15.0)
	assert_eq(collapser.fired_count, 0, "a ship arriving is not about to jump")


func test_told_to_hold_its_fire_or_beaten_it_does_not_fire() -> void:
	_scene(Vector3(3000.0, 0.0, 0.0))
	CapitalGuns.of(world).hold(crab, true)
	_open_point(400.0)
	await _fly(6.0)
	assert_eq(collapser.fired_count, 0)
	CapitalGuns.of(world).hold(crab, false)
	await _fly(1.0)
	crab.damageable.kill()
	await _fly(6.0)
	assert_eq(collapser.fired_count, 0, "destroyed as the ball grew: it never flew")
	assert_eq(collapser.shots().size(), 0)


func test_a_battlecrab_taken_out_of_the_world_as_its_ball_grows_leaves_nothing_behind() -> void:
	_scene(Vector3(3000.0, 0.0, 0.0))
	_open_point(400.0)
	await _fly(1.0)
	assert_eq(collapser.shots().size(), 1)
	crab.free()
	await _fly(2.0)
	assert_eq(collapser.shots().size(), 0)
	assert_eq(collapser.fired_count, 0)


func test_a_point_that_is_gone_before_the_ball_is_there_is_not_hit() -> void:
	_scene(Vector3(0.0, 0.0, 8000.0))
	var point: JumpVortex = _open_point(400.0)
	await _until("fired")
	pool.stop_all()
	assert_false(point.is_active())
	await _fly(12.0)
	assert_eq(collapser.hits, 0)
	assert_eq(collapser.fizzled, 1)
	assert_eq(collapser.shots().size(), 0)


func test_a_ship_too_close_is_destroyed_and_flung_outward() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	var point: JumpVortex = _open_point(400.0)
	await _until("hit")
	enemy.linear_velocity = Vector3(0.0, 0.0, -20.0)
	enemy.global_position = point.true_frame().origin + Vector3(60.0, 0.0, 80.0)
	var flew: Array[Vector3] = []
	enemy.damageable.destroyed.connect(func(info: HitInfo) -> void:
		assert_eq(info.cause, HitInfo.CAUSE_VORTEX_COLLAPSE)
		flew.append(enemy.linear_velocity))
	await _until("collapsed")
	assert_eq(flew.size(), 1, "destroyed with the point")
	assert_eq(collapser.kills, 1)
	if not flew.is_empty():
		assert_gt(flew[0].z, 80.0, "out of the mouth, the way it came from")


func test_a_ship_in_the_funnel_is_destroyed_and_flung_out_of_it() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	var point: JumpVortex = _open_point(400.0)
	await _until("hit")
	await _fly(0.8)
	enemy.global_position = point.true_frame().origin + Vector3(0.0, 0.0, 1.0)
	enemy.linear_velocity = Vector3(0.0, 0.0, -30.0)
	assert_true(VortexTransits.of(world).begin_departure(enemy, point, func(_body: Node3D) -> void: pass))
	var flew: Array[Vector3] = []
	enemy.damageable.destroyed.connect(func(_info: HitInfo) -> void: flew.append(enemy.linear_velocity))
	await _until("collapsed")
	assert_eq(flew.size(), 1)
	if not flew.is_empty():
		assert_gt(flew[0].z, 80.0)


func test_one_that_is_through_before_the_collapse_lives() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	var point: JumpVortex = _open_point(400.0)
	await _until("hit")
	enemy.global_position = point.true_frame().origin + Vector3(0.0, 0.0, 1.0)
	enemy.linear_velocity = Vector3(0.0, 0.0, -60.0)
	var through: Array[Node3D] = []
	assert_true(VortexTransits.of(world).begin_departure(enemy, point, func(body: Node3D) -> void:
		through.append(body)
		(body as Node3D).visible = false, 1.0))
	await _until("collapsed")
	assert_eq(through.size(), 1)
	assert_false(JumpCapability.is_destroyed(enemy))
	assert_eq(collapser.kills, 0)


func test_a_ship_sent_in_breaks_off_when_it_still_can_and_goes_on_when_it_cannot() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	var point: JumpVortex = _open_point(900.0)
	var stayed: Array[Node3D] = []
	var jumps: CarrierJumps = CarrierJumps.attach(world)
	jumps.send_through_point(enemy, point, func(_b: Node3D) -> void: pass, {"on_stay": func(b: Node3D) -> void: stayed.append(b)})
	var late: BoxCapital = BoxCapital.create(&"cruiser", Factions.EARTH_ALLIANCE, "LATE", Vector3.ZERO)
	world.spawn(late, world.to_universe(Vector3(0.0, 0.0, 5000.0)), Basis.IDENTITY)
	jumps.send_through_point(late, point, func(_b: Node3D) -> void: pass, {"on_stay": func(b: Node3D) -> void: stayed.append(b)})
	await _until("fired")
	await _fly(20.0, func() -> bool: return collapser.shots().is_empty() or collapser.shots()[0].left_s() < 0.05)
	late.global_position = point.true_frame().origin + Vector3(0.0, 0.0, 240.0)
	late.linear_velocity = Vector3(0.0, 0.0, -60.0)
	await _until("collapsed")
	assert_eq(stayed, [enemy] as Array[Node3D], "the far one is told to stay")
	assert_false(JumpCapability.is_destroyed(enemy))
	assert_true(JumpCapability.is_destroyed(late), "too fast and too near")


func test_two_battlecrabs_spend_one_ball_on_one_point() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	var second: CapitalShip = CapitalShip.create(CRAB, &"shadows", "CRAB 2", Vector3.ZERO)
	world.spawn(second, world.to_universe(Vector3(-4000.0, 0.0, 3000.0)), Basis.IDENTITY)
	second.set_course(Vector3.ZERO, Vector3.ZERO)
	_open_point(400.0)
	await _until("collapsed")
	assert_eq(collapser.fired_count, 1)


func test_the_pilot_near_a_point_that_was_hit_is_warned() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	var point: JumpVortex = _open_point(400.0)
	await _until("hit", 30.0)
	assert_eq(VortexHazard.warning(enemy, get_tree()), VortexHazard.COLLAPSING)
	enemy.global_position = point.true_frame().origin + Vector3(0.0, 0.0, 20000.0)
	assert_eq(VortexHazard.warning(crab, get_tree()), "", "not one far from it with no business there")
	await _until("collapsed")
	assert_eq(VortexHazard.warning(enemy, get_tree()), "", "over")


func test_it_is_the_same_with_one_and_six_threads() -> void:
	var seen: Array[Array] = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		await _ticks(1)  # both runs start at the same place in a tick
		world.free()
		super.before_each()
		_scene(Vector3(2500.0, 400.0, 3000.0))
		await _ticks(10)
		var t0: float = SimClock.now()
		var point: JumpVortex = _open_point(300.0)
		CarrierJumps.attach(world).send_through_point(enemy, point, func(_b: Node3D) -> void: pass)
		enemy.linear_velocity = Vector3(0.0, 0.0, -25.0)
		await _until("collapsed")
		var row: Array = []
		for what: String in ["fired", "hit", "collapsed"]:
			row.append(roundi((float(at_s.get(what, -1.0)) - t0) * 60.0))
		row.append_array([collapser.kills, JumpCapability.is_destroyed(enemy), collapser.last_aim.snapped(Vector3.ONE * 0.01)])
		seen.append(row)
	gut.p(str(seen))
	assert_eq(seen[0], seen[1])


func test_the_glow_finds_the_meshes_once_and_again_when_one_comes_or_goes() -> void:
	_scene(Vector3(4000.0, 0.0, 3000.0))
	_open_point(400.0)
	await _fly(6.0, func() -> bool: return collapser.vein_looks > 0)
	assert_eq(collapser.vein_looks, 1)
	await _ticks(5)
	assert_eq(collapser.vein_looks, 1, "looked up as the glow began, not every tick")
	var late := MeshInstance3D.new()
	late.mesh = BoxMesh.new()
	crab.hull_piece.add_child(late)
	await _ticks(2)
	assert_eq(collapser.vein_looks, 2)
	assert_almost_eq(float(late.get_instance_shader_parameter(ShadowSkinMaterial.VEIN_GLOW)), _vein_glow(), 1e-6, "a mesh that came glows along")
	late.free()
	await _ticks(2)
	assert_eq(collapser.vein_looks, 3, "one that went is forgotten")
	await _until("hit")
	await _fly(6.0)
	assert_eq(_vein_glow(), 0.0, "and all are dark at the end")
	assert_true(collapser._veins.is_empty())
	assert_false(get_tree().node_added.is_connected(collapser._on_node_moved), "nothing is watched then")
