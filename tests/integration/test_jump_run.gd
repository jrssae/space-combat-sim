extends RetreatCase
## A capital's run through its own jump point (`JumpRun`, `CarrierJumps`): from rest it is through, and the point shut, before its drive
## gives out; one that cannot make it is left outside; whoever stands in the point is lost, friend or foe.


func test_a_ship_at_rest_is_thrown_through_and_its_point_shuts_in_time() -> void:
	var cap: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	order_out(cap)
	assert_true(await fly(5.0, func() -> bool: return point_of(cap) != null), "it opens its point at once on orders")
	var point: JumpVortex = point_of(cap)
	assert_almost_eq(JumpRun.left_s(point), JumpRun.hold_most_s(cap) + VortexTiming.point_forming_s(), 0.5)
	var gone: Array[bool] = [false]
	brains().withdrew.connect(func(_s: CapitalShip, _via: StringName) -> void: gone[0] = true)
	assert_true(await fly(40.0, func() -> bool: return gone[0]), "through")
	assert_lt(point.age_s - point.timing.open_at_s, JumpRun.hold_most_s(cap) - 6.0)
	assert_true(await fly(20.0, func() -> bool: return point.timing.phase(point.age_s) != VortexTiming.Phase.OPEN))
	assert_between(point.age_s - point.timing.open_at_s, 20.0, 30.0, "open 20 to 30 s in all")


func test_one_already_fast_goes_straight_through() -> void:
	var cap: CapitalShip = ship(&"ea_hyperion", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	cap.linear_velocity = main.world.rest_velocity() + Vector3.FORWARD * 150.0
	order_out(cap)
	assert_true(await fly(5.0, func() -> bool: return point_of(cap) != null))
	var point: JumpVortex = point_of(cap)
	assert_true(await fly(30.0, func() -> bool: return point.timing.phase(point.age_s) >= VortexTiming.Phase.CLOSING))
	assert_lt(point.age_s - point.timing.open_at_s, 20.0, "its point is open for less time")


func test_a_ship_that_cannot_make_it_is_left_outside_whole() -> void:
	var cap: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	order_out(cap)
	assert_true(await fly(5.0, func() -> bool: return point_of(cap) != null))
	var point: JumpVortex = point_of(cap)
	DebugConsole.flags.invulnerable = false
	for engine: String in cap.damage.live_engines():  # its engines are shot away as it starts
		cap.damage.hit_part("engine:" + engine, 1e5)
	DebugConsole.flags.invulnerable = true
	assert_true(cap.damage.live_engines().is_empty() and not cap.is_hulk())
	assert_true(await fly(40.0, func() -> bool: return not point.is_active()), "the drive holds it no longer")
	assert_true(cap.is_inside_tree() and cap.visible and not JumpCapability.is_destroyed(cap))
	assert_eq(brains().exits_lost, 1)
	assert_eq(point.collapse_reason, &"", "it folds, it does not collapse")


func test_its_point_kills_a_friend_who_flies_into_it() -> void:
	var cap: CapitalShip = ship(&"ea_omega", Factions.EARTH_ALLIANCE, Vector3.ZERO)
	order_out(cap)
	assert_true(await fly(5.0, func() -> bool: return point_of(cap) != null))
	var friend: CapitalShip = ship(&"ea_hyperion", Factions.EARTH_ALLIANCE, Vector3(0.0, 0.0, -3200.0))
	assert_true(await fly(3.0, func() -> bool: return JumpCapability.is_destroyed(friend)), "nobody is spared")


func test_a_hull_that_may_go_in_stern_first_is_thrown_by_either_end() -> void:
	for type: StringName in [&"vorlon_destroyer", &"ea_omega"]:
		var cap: CapitalShip = ship(type, Factions.EARTH_ALLIANCE, Vector3(20000.0 if type == &"ea_omega" else 0.0, 0.0, 0.0))
		order_out(cap)
		assert_true(await fly(5.0, func() -> bool: return point_of(cap) != null), str(type))
		var point: JumpVortex = point_of(cap)
		var axis: Vector3 = point.true_frame().basis.z.normalized()
		var rest: Vector3 = main.world.rest_velocity()
		assert_gt(JumpRun.push(cap, point, rest).dot(axis), 1.0, "%s: bow first" % type)
		cap.global_basis = cap.global_basis.rotated(Vector3.UP, PI)
		var pushed: float = JumpRun.push(cap, point, rest).dot(axis)
		assert_eq(pushed > 1.0, GateFacing.reverse(cap), "%s: stern first" % type)
		cap.global_basis = cap.global_basis.rotated(Vector3.UP, PI)
		if type == &"vorlon_destroyer":
			assert_true(await fly(40.0, func() -> bool: return not is_instance_valid(cap) or not cap.is_inside_tree() or not cap.visible), "and through on orders")


func test_the_run_in_keeps_the_nozzles_that_push_it_in() -> void:
	for reverse: bool in [false, true]:
		var cmd := FlightCommand.new()
		cmd.main_left = 1.0
		cmd.main_right = 1.0
		cmd.retro_left = 1.0
		cmd.retro_right = 1.0
		OwnJumpCourse.let_run(cmd, reverse)
		assert_eq([cmd.main_left, cmd.main_right, cmd.retro_left, cmd.retro_right], [0.0, 0.0, 1.0, 1.0] if reverse else [1.0, 1.0, 0.0, 0.0])
