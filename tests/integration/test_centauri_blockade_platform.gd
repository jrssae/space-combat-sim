extends GutTest
## The Centauri blockade platform (100 m) in the real main scene, on its generated asset: it spawns on its post with four pulse cannons on one
## turning ring; a push does not move it for long; it fires at capitals first and at fighters too, on every side, its whole hull leaning for
## what the ring cannot reach; its bolts meet at a fighter; it never leaves; a group is laid out by the console and by a scenario.

const PLATFORM: StringName = &"centauri_blockade_platform"
const PULSE: String = "centauri_platform_pulse"
const TARGET: StringName = &"ea_omega"  # big enough to outlast the whole round
const SCENARIO: String = "res://data/scenarios/centauri_blockade.json"
const FAR_M: float = 60000.0  # off the player and Babylon 5
const SPEED_UP: float = 4.0

var main: Main
var _rate: int = 60
var _scale: float = 1.0
var _steps: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate = Engine.physics_ticks_per_second
	_scale = Engine.time_scale
	_steps = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_pace(1.0)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _pace(speed_up: float) -> void:
	Engine.physics_ticks_per_second = _rate if speed_up == 1.0 else roundi(60.0 * speed_up)
	Engine.time_scale = _scale if speed_up == 1.0 else speed_up
	Engine.max_physics_steps_per_frame = maxi(_steps, roundi(speed_up))


func _fly(seconds: float, done: Callable = Callable()) -> void:
	_pace(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_pace(1.0)


func _platform() -> CapitalShip:
	var made: CapitalShip = CapitalShip.create(PLATFORM, &"centauri", "PLATFORM", main.world.rest_velocity())
	assert_not_null(made, "%s is generated (scripts/gen_assets.sh)" % PLATFORM)
	if made != null:
		made.tier_exempt = true  # a real body, this far from the player
		main.world.spawn(made, main.world.to_universe(Vector3(0.0, FAR_M, 0.0)))
	return made


# A raider ship at `at` in the platform's frame that holds still and fires at nothing.
func _visitor(platform: CapitalShip, at: Vector3, type: StringName = TARGET) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.RAIDERS, "VISITOR", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(platform.to_global(at)))
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold_interceptors(cap, true)
	return cap


# A raider fighter that drifts at `mps` along the platform's x axis from `at` in its frame.
func _fighter(platform: CapitalShip, at: Vector3, mps: float) -> Combatant:
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/raider_delta_v.tres") as ShipSpec, main.world, main.projectiles, {
			ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_DISPLAY_NAME: "Runner"})
	main.world.spawn(c.ship, main.world.to_universe(platform.to_global(at)))
	c.ship.linear_velocity = main.world.rest_velocity() + platform.global_basis.x * mps
	c.damageable.hull.max_hp = 1.0e5
	c.damageable.hull.hp = 1.0e5
	return c


func test_it_spawns_on_its_post_with_four_cannons_on_one_ring() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	assert_not_null(platform.post)
	assert_null(platform.mooring)
	assert_eq([platform.faction, platform.capital_class], [&"centauri", &"platform"])
	assert_eq(platform.spec.hull_max, 2100.0)
	assert_eq(platform.damage.sections.size(), 3)
	var mounts: Array[Dictionary] = CapitalGunMounts.of_hardpoints(platform.hardpoints(), PLATFORM)
	assert_eq(mounts.size(), 1)
	var spec: WeaponSpec = mounts[0]["spec"]
	assert_eq([str(mounts[0]["weapon"]), spec.barrels, spec.turret_range_m], [PULSE, 4, 5000.0])
	assert_almost_eq(spec.damage * spec.barrels / spec.shot_interval_s, 44.4, 0.1, "damage a second")
	assert_false(FreeFlightShips.has(PLATFORM), "nobody flies it")
	assert_almost_eq(platform.post.off_m(), 0.0, 0.01)


func test_a_push_and_a_spin_do_not_move_it_for_long() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var lies: Basis = platform.global_basis
	platform.linear_velocity += Vector3(6.0, 3.0, -4.0)
	platform.angular_velocity += Vector3(0.05, 0.1, 0.0)
	var worst: Array[float] = [0.0]
	await _fly(6.0, func() -> bool:
		worst[0] = maxf(worst[0], platform.post.off_m())
		return false)
	assert_gt(worst[0], 5.0, "it was pushed off")
	await _fly(150.0, func() -> bool: return platform.post.off_m() < 1.0 and platform.linear_velocity.distance_to(main.world.rest_velocity()) < 0.1)
	assert_lt(platform.post.off_m(), 1.0, "and comes back")
	assert_lt(platform.global_basis.get_rotation_quaternion().angle_to(lies.get_rotation_quaternion()), deg_to_rad(2.0), "lying as it lay")


func test_it_reaches_a_capital_on_every_side_and_never_touches_itself() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var visitor: CapitalShip = _visitor(platform, Vector3(0.0, 0.0, -2000.0))
	for way: Vector3 in [Vector3(0.0, 0.0, -2000.0), Vector3(1900.0, -300.0, 500.0), Vector3(100.0, 2000.0, 100.0), Vector3(-200.0, -2000.0, 0.0)]:
		visitor.global_position = main.world.universe_to_local(platform.post.place) + platform.post.lies * way
		visitor.linear_velocity = main.world.rest_velocity()
		visitor.reset_physics_interpolation()
		SimCore.touch_moved(visitor)
		await _fly(1.5)
		var before: float = visitor.damage.hull_fraction()
		await _fly(30.0, func() -> bool: return visitor.damage.hull_fraction() < before - 0.005)
		assert_lt(visitor.damage.hull_fraction(), before - 0.005, "at %s" % way)
	assert_eq(platform.damage.hull_fraction(), 1.0, "its own hull is untouched")
	assert_lt(platform.post.off_m(), 1.0, "and it stayed where it was")


func test_it_hits_a_capital_at_its_full_reach_near_and_far() -> void:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for far: bool in [false, true]:
		var platform: CapitalShip = _platform()
		if platform == null:
			return
		platform.tier_exempt = not far
		await wait_physics_frames(3)
		var visitor: CapitalShip = _visitor(platform, Vector3(0.0, 0.0, -4900.0))
		visitor.tier_exempt = not far
		var bolts: int = guns.readouts()[0]
		var rolled: int = guns.far_readouts()[1]
		await _fly(30.0, func() -> bool: return visitor.damage.hull_fraction() < 0.99)
		assert_lt(visitor.damage.hull_fraction(), 0.99, "hit at 4.9 km, far %s" % far)
		assert_gt(guns.far_readouts()[1] - rolled if far else guns.readouts()[0] - bolts, 0, "by the %s guns" % ("far" if far else "near"))
		platform.queue_free()
		visitor.queue_free()
		await wait_physics_frames(3)


func test_a_fighter_is_hit_and_a_capital_comes_first() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var runner: Combatant = _fighter(platform, Vector3(-600.0, 200.0, -1200.0), 40.0)
	await _fly(12.0, func() -> bool: return runner.damageable.hull.hp < 1.0e5 - 20.0)
	assert_lt(runner.damageable.hull.hp, 1.0e5 - 20.0, "the four bolts meet on it")
	var visitor: CapitalShip = _visitor(platform, Vector3(0.0, 0.0, 2200.0))
	await _fly(12.0, func() -> bool: return visitor.damage.hull_fraction() < 1.0)
	assert_lt(visitor.damage.hull_fraction(), 1.0, "it turns to the warship")
	var left: float = runner.damageable.hull.hp
	await _fly(4.0)
	assert_eq(runner.damageable.hull.hp, left, "and leaves the fighter")


func test_it_never_leaves_however_badly_hurt() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	_visitor(platform, Vector3(0.0, 0.0, -2000.0))
	_visitor(platform, Vector3(500.0, 0.0, -2000.0))
	platform.damage.hull_hp = 0.1 * platform.damage.hull_max
	await _fly(20.0)
	assert_lt(platform.post.off_m(), 1.0)


func test_the_console_lays_a_group_that_covers_itself() -> void:
	for result: ConsoleResult in DebugConsole.registry.execute("platform lay %s 6 mesh 800 5000" % PLATFORM):
		assert_true(result.ok, result.error)
	await wait_physics_frames(3)
	var laid: Array[Node] = get_tree().get_nodes_in_group(CapitalPost.GROUP)
	assert_eq(laid.size(), 6)
	for one: CapitalPost in laid:
		var near: float = INF
		for other: CapitalPost in laid:
			if other != one:
				near = minf(near, one.ship.global_position.distance_to(other.ship.global_position))
		assert_almost_eq(near, 800.0, 2.0)
	for result: ConsoleResult in DebugConsole.registry.execute("platform clear"):
		assert_true(result.ok, result.error)
	await wait_physics_frames(3)
	assert_eq(get_tree().get_nodes_in_group(CapitalPost.GROUP).size(), 0)


func test_the_sandbox_has_its_platforms() -> void:
	var read: Dictionary = ScenarioLoader.load(SCENARIO)
	assert_true(read["ok"], str(read.get("error", "")))
	assert_eq((read["platforms"] as Array).size(), 1)
	assert_eq((read["capitals"] as Array).size(), 1)
	var comer: Dictionary = (read["capitals"] as Array)[0]
	assert_eq([comer["type"], comer["helm"], comer["hangar"]], [&"narn_gquan", ScenarioLoader.HELM_FREE, false], "it flies and fights, without fighters")
