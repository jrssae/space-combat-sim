extends GutTest
## The wall of a standing jump vortex destroys who flies through it: from outside and from inside, slow and fast, at a gate and at a ship's
## own point, the player's ship as well as a computer pilot's. The mouth is open, and a ship in its passage, one the jump's autopilot
## flies and a computer pilot on its way in are let off.

const RAIDER_SPEC: String = "res://assets/ships/raider_delta_v.tres"


var world: WorldFrame
var projectiles: Node3D
var walls: VortexWalls
var _n: int = 0


func before_each() -> void:
	ContactScan.invalidate()
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	SimCore.attach(world)
	VortexTransits.attach(world)
	walls = VortexWalls.wake(world)
	_n = 0


func after_each() -> void:
	ContactScan.invalidate()


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


# A raider at `at` flying at `velocity`; flown by hand unless `computer`.
func _raider(at: Vector3, velocity: Vector3, computer: bool = false) -> Combatant:
	_n += 1
	var made: Combatant = ShipAssembly.build(load(RAIDER_SPEC) as ShipSpec, world, projectiles, {
			ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_DISPLAY_NAME: "RAIDER %d" % _n, ShipAssembly.OPT_AI: computer})
	world.spawn(made.ship, world.to_universe(at))
	made.ship.assist_on = false
	made.ship.linear_velocity = velocity
	if computer:
		made.driver.brain = IdleBrain.new()
	return made


# A vortex standing open at the origin, its funnel down +z.
func _open(own: bool) -> JumpVortex:
	var fit: VortexFit = VortexFit.new(500.0, 900.0) if own else VortexFit.for_gate(
			JSON.parse_string(FileAccess.get_file_as_string("res://assets/generated/jumpgate/hardpoints.json")))
	var vortex: JumpVortex = JumpVortex.create({}, own, false)
	world.add_child(vortex)
	vortex.open_at(Transform3D.IDENTITY, fit, JumpVortex.Direction.DEPARTURE, 120.0)
	while not vortex.is_open_for(JumpVortex.Direction.DEPARTURE):
		await _frames(1)
	return vortex


func _dies(c: Combatant, within_s: float) -> bool:
	for i: int in ceili(within_s * 60.0):
		if c.damageable.hull.destroyed:
			return true
		await _frames(1)
	return c.damageable.hull.destroyed


func test_the_wall_kills_from_outside_and_inside_at_any_speed() -> void:
	for own: bool in [false, true]:
		var vortex: JumpVortex = await _open(own)
		var where: String = "a ship's point" if own else "a gate"
		var half: Vector2 = vortex.fit.semi_axes()
		var deep: float = 0.4 * vortex.fit.depth_m
		var wall_x: float = VortexTransit.radius_share_at(0.4) * half.x
		for mps: float in [60.0, 300.0, 1500.0, 6000.0]:
			for case: Array in [["from outside", Vector3(-wall_x - 60.0 - mps * 0.05, 0.0, deep), Vector3.RIGHT],
					["from inside", Vector3(wall_x - 60.0 - minf(mps * 0.05, 0.5 * wall_x), 0.0, deep), Vector3.RIGHT],
					["from behind the base", Vector3(20.0, 0.0, vortex.fit.depth_m + 60.0 + mps * 0.05), Vector3.FORWARD]]:
				var c: Combatant = _raider(case[1], (case[2] as Vector3) * mps)
				var causes: Array[StringName] = []
				c.damageable.hit_taken.connect(func(info: HitInfo) -> void: causes.append(info.cause))
				var label: String = "%s, %s at %.0f m/s" % [where, case[0], mps]
				assert_true(await _dies(c, 200.0 / mps + 0.5), "%s: destroyed" % label)
				assert_eq(causes, [HitInfo.CAUSE_VORTEX] as Array[StringName], "%s: by the vortex" % label)
				c.ship.queue_free()
				await _frames(1)
		vortex.stop()
		vortex.queue_free()
		await _frames(2)


func test_the_mouth_is_open_and_so_is_the_space_around() -> void:
	var vortex: JumpVortex = await _open(false)
	var half: Vector2 = vortex.fit.semi_axes()
	var free: Array[Combatant] = [
			_raider(Vector3(0.3 * half.x, 0.2 * half.y, -300.0), Vector3(0.0, 0.0, 300.0)),  # in through the mouth
			_raider(Vector3(half.x + 60.0, 0.0, -300.0), Vector3(0.0, 0.0, 600.0)),  # past the rim
			_raider(Vector3(-half.x - 200.0, 0.0, -20.0), Vector3(900.0, 0.0, 0.0)),  # across before the mouth
			_raider(Vector3(100.0, 0.0, 250.0), Vector3.ZERO)]  # waits in it
	await _frames(80)
	for k: int in free.size():
		assert_false(free[k].damageable.hull.destroyed, "ship %d is whole" % k)
	assert_gt(free[0].ship.global_position.z, 60.0, "the first is in the funnel")
	assert_eq(walls.kills, 0)


func test_a_computer_pilot_dies_of_it_too_but_not_on_its_way_in_nor_one_the_jump_flies() -> void:
	var vortex: JumpVortex = await _open(true)
	var from := Vector3(-560.0, 0.0, 300.0)
	var stray: Combatant = _raider(from, Vector3(300.0, 0.0, 0.0), true)
	assert_true(await _dies(stray, 3.0), "a computer pilot that strays into it")
	assert_eq([walls.kills, walls.let_off], [1, 0])
	var expected: Combatant = _raider(from, Vector3(300.0, 0.0, 0.0), true)
	vortex.spare(expected.ship)
	assert_false(await _dies(expected, 2.0), "one it is to take away")
	assert_gt(walls.let_off, 0, "counted")
	vortex.came_out(expected.ship)
	expected.ship.reset_to(Transform3D(Basis.IDENTITY, from))
	expected.ship.linear_velocity = Vector3(300.0, 0.0, 0.0)
	assert_true(await _dies(expected, 3.0), "one that has come out of it is let off no more")
	var opener: Combatant = _raider(from, Vector3(300.0, 0.0, 0.0))
	vortex.hold_by(opener.ship, 1.0e6)
	assert_true(await _dies(opener, 3.0), "a player who opened it and flies into its side")
	var flown: Combatant = _raider(from, Vector3(300.0, 0.0, 0.0))
	for i: int in 120:
		VortexWalls.let_pass(world, flown.ship)
		await _frames(1)
	assert_false(flown.damageable.hull.destroyed, "the jump's autopilot")


func test_a_long_hull_dies_as_its_bow_goes_through() -> void:
	var vortex: JumpVortex = await _open(true)
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "HYPERION", Vector3.ZERO)
	var half_m: float = 550.0
	world.spawn(cap, world.to_universe(Vector3(0.0, 0.0, vortex.fit.depth_m + half_m + 200.0)), Basis.IDENTITY)
	half_m = cap.half_extents().z
	await _frames(VortexWalls.LONG_EVERY + 2)
	assert_eq(walls.kills, 0, "behind it, nothing happens")
	cap.set_course(Vector3.FORWARD, Vector3(0.0, 0.0, -150.0), true)  # close in, or its captain would turn it away
	for i: int in 240:
		cap.linear_velocity = Vector3(0.0, 0.0, -150.0)
		await _frames(1)
		if cap.damageable.hull.destroyed:
			break
	assert_true(cap.damageable.hull.destroyed)
	assert_gt(cap.global_position.z, vortex.fit.depth_m + 0.5 * half_m, "long before its middle was there")


func test_a_computers_warship_on_its_way_in_is_let_off() -> void:
	var vortex: JumpVortex = await _open(true)
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "HYPERION", Vector3.ZERO)
	vortex.spare(cap)
	world.spawn(cap, world.to_universe(Vector3(0.0, 0.0, vortex.fit.depth_m + cap.half_extents().z + 100.0)), Basis.IDENTITY)
	await _frames(VortexWalls.LONG_EVERY + 2)
	for i: int in 150:
		cap.linear_velocity = Vector3(0.0, 0.0, -150.0)
		await _frames(1)
	assert_false(cap.damageable.hull.destroyed)
	assert_gt(walls.let_off, 0, "it touched the wall")
	assert_true(VortexWalls.is_computer_flown(cap))
	var seat := FlownCapital.new()
	cap.pilot = seat
	assert_false(VortexWalls.is_computer_flown(cap), "a player's is not let off")
	cap.pilot = null
	seat.free()
