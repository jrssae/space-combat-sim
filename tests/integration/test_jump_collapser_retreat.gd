extends WithdrawCase
## A beaten Omega flees through a point it opens itself, in the real main scene, and a battlecrab fires into it (`JumpCollapser`): the Omega
## breaks off and lives, its own helm back, or it is too close and goes down with the point; it never gets through a point that collapsed.


func test_a_fleeing_omega_never_gets_through_a_point_that_was_shot_down() -> void:
	var cap: CapitalShip = _capital(OMEGA, "RUNAWAY", 6000.0, 1500.0)
	await _ticks(5)
	var crab: CapitalShip = CapitalShip.create(&"shadow_battlecrab", &"shadows", "CRAB", main.world.rest_velocity())
	crab.tier_exempt = true
	main.world.spawn(crab, main.world.to_universe(cap.global_transform * Vector3(4000.0, 1500.0, -1500.0)), cap.global_basis)
	crab.set_course(Vector3.ZERO, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(crab, true)
	crab.damageable.invulnerable = true
	var collapser: JumpCollapser = JumpCollapser.of(main.world)
	assert_not_null(collapser, "in every flight scene")
	var log_of: Array[String] = []
	var hit_at: Array[Vector3] = []
	var ends: Array[bool] = []
	var into: Callable = func(vortex: JumpVortex) -> Vector3: return vortex.true_frame().affine_inverse() * cap.global_position
	collapser.hit.connect(func(vortex: JumpVortex) -> void:
		assert_eq(vortex.opener, cap)
		hit_at.append(into.call(vortex)))
	collapser.collapsed.connect(func(vortex: JumpVortex, killed: int) -> void:
		ends.append(JumpCapability.is_destroyed(cap))
		log_of.append("hit with it at %s, collapse with it at %s, %d killed, mouth %.0f m, broke off %d" % [hit_at, into.call(vortex), killed,
				vortex.fit.mouth_radius_m, collapser.broke_off]))
	cap.damage.hull_hp = 0.25 * cap.damage.hull_max
	cap.damageable.hull.hp = cap.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	cap.release_helm()
	await _fly(120.0, func() -> bool: return not ends.is_empty())
	gut.p(str(log_of))
	assert_eq(ends.size(), 1, "one ball, one collapse")
	if ends.is_empty():
		return
	assert_eq(ends[0], collapser.broke_off == 0, "it broke off and lives, or it did not")
	assert_eq(brains.gone, 0)
	if not ends[0]:
		assert_gt(brains.exits_lost, 0, "its brain knows that its way out is gone")
		await _fly(8.0)
		assert_eq(cap.course_heading(), Vector3.ZERO, "its helm is its brain's again")
		assert_false(JumpCapability.is_destroyed(cap))


func test_one_following_from_afar_breaks_off_with_its_own_helm_back() -> void:
	var lead: CapitalShip = _capital(OMEGA, "LEAD", 6000.0, 1500.0)
	var follower: CapitalShip = _capital(OMEGA, "FOLLOWER", 1500.0, 1500.0)
	await _ticks(5)
	var stayed: Array[Node3D] = []
	var point: JumpVortex = lead.open_own_point(brains._jump_pool())
	assert_not_null(point)
	CarrierJumps.attach(main.world).send_through_point(follower, point, func(_b: Node3D) -> void: pass,
			{"on_stay": func(body: Node3D) -> void: stayed.append(body)})
	var collapser: JumpCollapser = JumpCollapser.of(main.world)
	var crab: CapitalShip = CapitalShip.create(&"shadow_battlecrab", &"shadows", "CRAB", main.world.rest_velocity())
	crab.tier_exempt = true
	main.world.spawn(crab, main.world.to_universe(lead.global_transform * Vector3(4000.0, 1500.0, -1500.0)), lead.global_basis)
	crab.set_course(Vector3.ZERO, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(crab, true)
	await _fly(30.0, func() -> bool: return collapser.hits > 0)
	follower.linear_velocity = main.world.rest_velocity() - follower.global_basis.z * 30.0
	await _fly(1.5)
	assert_eq(stayed, [follower] as Array[Node3D])
	assert_ne(follower.course_heading(), Vector3.ZERO, "steered away")
	await _fly(6.0, func() -> bool: return collapser.collapses > 0)
	await _ticks(2)
	assert_eq(collapser.collapses, 1)
	assert_eq(collapser.broke_off, 1)
	assert_false(JumpCapability.is_destroyed(follower))
	assert_false(JumpCapability.is_destroyed(lead), "2.3 km off and at rest")
	assert_eq(follower.course_heading(), Vector3.ZERO, "its helm is its brain's again")


func test_the_player_in_a_battlecrab_shoots_down_the_point_of_the_omega_that_flees() -> void:
	assert_eq(main.ship_swap.swap_to(&"shadow_battlecrab"), "")
	await _ticks(3)
	main.combatant.damageable.invulnerable = true
	var cap: CapitalShip = _capital(OMEGA, "RUNAWAY", 6000.0, 1500.0)
	await _ticks(5)
	main.ship.reset_to(Transform3D(cap.global_basis, cap.global_transform * Vector3(4000.0, 1500.0, -1500.0)))
	var seat := main.ship as FlownCapital
	CapitalBeams.of(main.world).hold(seat.capital, true)
	assert_true(seat.targeting.select_by_name("RUNAWAY"))
	var fake := main.input_source as FakeInputSource
	fake.hold(InputAdapter.WEAPON_NEXT)
	await _ticks(2)
	fake.release(InputAdapter.WEAPON_NEXT)
	var collapser: JumpCollapser = JumpCollapser.of(main.world)
	var at: Array[JumpVortex] = []
	collapser.collapsed.connect(func(vortex: JumpVortex, _killed: int) -> void: at.append(vortex))
	cap.damage.hull_hp = 0.25 * cap.damage.hull_max
	cap.damageable.hull.hp = cap.damage.hull_hp
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	cap.release_helm()
	var ready: Callable = func() -> bool:
		return CollapserAim.look(collapser, seat.capital, seat.selected_body())["verdict"] == CollapserAim.Verdict.READY
	await _fly(120.0, ready)
	assert_true(ready.call(), "it opens its point and the shot is offered")
	assert_eq(collapser.shots().size(), 0, "nobody fires for the pilot")
	fake.hold(InputAdapter.FIRE)
	await _ticks(2)
	fake.release(InputAdapter.FIRE)
	assert_eq(collapser.shots().size(), 1)
	await _fly(20.0, func() -> bool: return not at.is_empty())
	assert_eq(at.size(), 1, "and it is there in time")
	assert_eq(brains.gone, 0, "it never got through")
