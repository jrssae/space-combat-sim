extends CollapserCase
## Which opening the pilot's vortex collapser is fired at (`CollapserAim`): the one the selected ship goes out by, whoever opened it; and why it
## cannot be fired. The ships here are on the crab's own side, so that no captain fires by itself.

const CRABS: Array[StringName] = [&"shadow_battlecrab", &"shadow_battlecrab_1500", &"shadow_battlecrab_2000"]


func _other(label: String, at: Vector3) -> CapitalStandin:
	var ship: CapitalStandin = CapitalStandin.create(&"cruiser", &"shadows", label, Vector3.ZERO)
	world.spawn(ship, world.to_universe(at), Basis.IDENTITY)
	return ship


func _verdict(target: Node3D) -> CollapserAim.Verdict:
	return CollapserAim.look(collapser, crab, target)["verdict"]


func test_every_size_of_battlecrab_has_the_mode_and_a_press_fires_it() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0), &"shadows")
	var point: JumpVortex = _open_point(400.0)
	for type: StringName in CRABS:
		crab.queue_free()
		await _ticks(2)
		crab = CapitalShip.create(type, &"shadows", "CRAB", Vector3.ZERO)
		world.spawn(crab, world.to_universe(Vector3(3000.0, 0.0, 3000.0)), Basis.IDENTITY)
		crab.set_course(Vector3.ZERO, Vector3.ZERO)
		await _ticks(2)
		var weapons := FlownWeapons.new(crab)
		assert_eq(Array(weapons.mode_names()), ["beams", "collapser"], type)
		weapons.pull(true, true, enemy)
		assert_eq(collapser.shots().size(), 0, "not on the beams' trigger")
		weapons.cycle()
		weapons.pull(true, false, enemy)
		assert_eq(collapser.shots().size(), 0, "a trigger held from before is no press")
		weapons.pull(true, true, enemy)
		assert_eq(collapser.shots().size(), 1, type)
		if collapser.shots().size() == 1:
			assert_same(collapser.shots()[0].vortex, point)
			assert_same(collapser.shots()[0].ship, crab)
			await _ticks(5)
			assert_eq(_verdict(enemy), CollapserAim.Verdict.CHARGES)
		crab.queue_free()
		await _fly(1.0)  # its ball goes out with it
		assert_eq(collapser.shots().size(), 0)
		crab = CapitalShip.create(type, &"shadows", "CRAB", Vector3.ZERO)
		world.spawn(crab, world.to_universe(Vector3(3000.0, 0.0, 3000.0)), Basis.IDENTITY)


func test_the_opening_is_the_one_the_ship_goes_to_and_not_the_nearest() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0), &"shadows")
	var goer: CapitalStandin = _other("GOER", Vector3(1500.0, 0.0, 1500.0))
	var idler: CapitalStandin = _other("IDLER", Vector3(2500.0, 0.0, 2500.0))
	var theirs: JumpVortex = _open_point(400.0)
	assert_null(CollapserAim.opening_of(world, goer), "a point beside it is not its way out")
	CarrierJumps.attach(world).send_through_point(goer, theirs, func(_b: Node3D) -> void: pass)
	assert_same(CollapserAim.opening_of(world, goer), theirs, "another ship's point it flies to")
	assert_same(CollapserAim.opening_of(world, enemy), theirs, "and its opener's own")
	assert_null(CollapserAim.opening_of(world, idler))
	assert_true(CollapserAim.fire(collapser, crab, goer))
	assert_same(collapser.shots()[0].vortex, theirs)
	CarrierJumps.attach(world).cancel_departure(goer)
	assert_null(CollapserAim.opening_of(world, goer), "it stays after all")


func test_a_ship_in_the_funnel_is_still_a_target_and_one_through_is_not() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0), &"shadows")
	var goer: CapitalStandin = _other("GOER", Vector3(0.0, 0.0, 1500.0))
	var theirs: JumpVortex = _open_point(400.0)
	VortexTransits.of(world).begin_departure(goer, theirs, func(_b: Node3D) -> void: pass, 20.0)
	assert_same(CollapserAim.opening_of(world, goer), theirs)
	theirs.opener_through_at_s = SimClock.now()
	assert_null(CollapserAim.opening_of(world, enemy), "the opener is through: it has left by it")


func test_a_ship_that_arrives_uses_no_way_out() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0), &"shadows")
	pool.open_for(world.to_universe(enemy.global_position), Vector3.FORWARD, 60.0, JumpVortex.Direction.ARRIVAL, false, enemy)
	assert_eq(_verdict(enemy), CollapserAim.Verdict.NO_OPENING)


func test_why_it_cannot_be_fired() -> void:
	_scene(Vector3(0.0, 0.0, 8700.0), &"shadows")
	assert_eq(_verdict(null), CollapserAim.Verdict.NO_TARGET)
	assert_eq(_verdict(enemy), CollapserAim.Verdict.NO_OPENING)
	var point: JumpVortex = _open_point(400.0)
	assert_eq(_verdict(enemy), CollapserAim.Verdict.TOO_FAR, "9.1 km from the mouth")
	assert_false(CollapserAim.fire(collapser, crab, enemy))
	crab.global_position.z = 8500.0
	assert_eq(_verdict(enemy), CollapserAim.Verdict.READY, "8.9 km")
	CapitalGuns.of(world).hold(crab, true)
	assert_eq(_verdict(enemy), CollapserAim.Verdict.UNFIT)
	CapitalGuns.of(world).hold(crab, false)
	point.timing.doom(point.age_s, 5.0)
	assert_eq(_verdict(enemy), CollapserAim.Verdict.COLLAPSES)
	assert_eq(collapser.shots().size(), 0)


func test_a_ball_that_would_come_too_late_is_not_spent() -> void:
	_scene(Vector3(0.0, 0.0, 8000.0), &"shadows")
	var goer: CapitalStandin = _other("GOER", Vector3(0.0, 0.0, 1500.0))
	var point: JumpVortex = _open_point(400.0)
	CarrierJumps.attach(world).send_through_point(goer, point, func(_b: Node3D) -> void: pass)
	assert_eq(_verdict(goer), CollapserAim.Verdict.READY, "its opener can hold it for long enough")
	point.timing.hold_s = 0.0
	point.opener_through_at_s = SimClock.now()  # it stays open a few seconds behind its opener
	assert_lt(point.behind_opener_s(), 10.0)
	assert_eq(_verdict(goer), CollapserAim.Verdict.TOO_LATE, "the ball needs 2 s to grow and 8.4 s to fly")
	assert_false(CollapserAim.fire(collapser, crab, goer))
	assert_eq(collapser.recharge_left_s(crab), 0.0)
	crab.global_position.z = -300.0
	assert_eq(_verdict(goer), CollapserAim.Verdict.READY, "from close by it is there in time")


func test_it_recharges_whatever_is_selected() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0), &"shadows")
	_open_point(400.0)
	assert_true(CollapserAim.fire(collapser, crab, enemy))
	await _until("fired")
	for target: Node3D in [null, enemy]:
		var seen: Dictionary = CollapserAim.look(collapser, crab, target)
		assert_eq(seen["verdict"], CollapserAim.Verdict.RECHARGES)
		assert_almost_eq(float(seen["left_s"]), 60.0, 0.5)
	assert_false(CollapserAim.fire(collapser, crab, enemy))
	assert_eq(collapser.shots().size(), 1)
