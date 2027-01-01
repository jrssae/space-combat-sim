extends TestSteps
## The mass driver in the game's own scene, over Epsilon III beside an asteroid field (`mass_driver_showcase`): the trigger's run of lamps, the
## shot and the pause after it, the next rock out of the field and none without one, what keeps it from firing, the rock's flight through a
## rebase and a pause to the ground, what it crushes on its way, the driver shot off its ship, and a crew's order.

const SCENARIO: String = "res://data/scenarios/mass_driver_showcase.json"
const DRIVER_SHIP: StringName = &"centauri_primus_driver"
const PLANET: StringName = &"epsilon_iii"

var main: Main
var seat: FlownCapital
var ship: CapitalShip
var drivers: MassDrivers
var driver: MassDriver
var _engine: Array = []
var _stock: bool = true


func before_each() -> void:
	get_tree().paused = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	_stock = CapitalHangar.stocked_on_spawn
	CapitalHangar.stocked_on_spawn = false
	await _start()


func after_each() -> void:
	get_tree().paused = false
	CapitalHangar.stocked_on_spawn = _stock
	main.debug_fire = false
	_speed(1.0)
	ContactScan.invalidate()


func _start(seed_value: int = 5) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO
	main.scenario_seed = seed_value
	main.waves_auto_start = false
	main.raider_pool_size = 2
	add_child_autofree(main)
	await _ticks(3)
	seat = main.ship as FlownCapital
	ship = seat.capital
	drivers = MassDrivers.of(main.world)
	driver = drivers.driver_of(ship)


func _speed(times: float, ticks: int = 60) -> void:
	Engine.physics_ticks_per_second = _engine[0] if times == 1.0 else roundi(ticks * times)
	Engine.time_scale = _engine[1] if times == 1.0 else times
	Engine.max_physics_steps_per_frame = _engine[2] if times == 1.0 else maxi(_engine[2], roundi(times))


# Waits `seconds` of the sim, sped up, or until `done`; how long it took.
func _wait(seconds: float, done: Callable = Callable(), times: float = 8.0) -> float:
	_speed(times)
	var from: float = SimClock.now()
	while SimClock.now() - from < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	_speed(1.0)
	return SimClock.now() - from


func _enemy(type: StringName, at: Vector3, faction: StringName = Factions.RAIDERS) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "TARGET", rest)
	main.world.spawn(cap, main.world.to_universe(at), Basis(Vector3.UP, 0.5 * PI))
	cap.set_course(-cap.global_basis.z, rest)
	CapitalGuns.of(main.world).hold(cap, true)
	return cap


# Turns the ship `deg` to its left where it stands.
func _turn(deg: float) -> void:
	_put(Transform3D(ship.global_basis.rotated(Vector3.UP, deg_to_rad(deg)), ship.global_position))


# Puts the ship at `pose`, turning no more, its speed kept.
func _put(pose: Transform3D) -> void:
	var speed: Vector3 = ship.linear_velocity
	seat.reset_to(pose)
	seat.linear_velocity = speed
	seat.angular_velocity = Vector3.ZERO


func test_the_showcase_puts_the_ship_beside_a_field_with_the_planet_ahead() -> void:
	assert_eq(ship.type_id, DRIVER_SHIP)
	await _ticks(20)
	assert_eq(driver.wait_text(SimClock.now()), "ready")
	assert_eq(driver.ahead, PLANET)
	assert_almost_eq(driver.ahead_m / 1000.0, 4000.0, 120.0, "the ground ahead, km")
	assert_true(driver.in_field, "the field is near enough to load from")
	assert_true(driver.loaded, "one rock in the cradle")
	var weapons: FlownWeapons = seat.weapons
	assert_eq(weapons.mode, FlownWeapons.Mode.DRIVER, "the one thing on its trigger")
	var row: Dictionary = CapitalStatus.driver_row(driver, SimClock.now())
	assert_string_contains(str(row["state"]), "EPSILON III")


func test_a_pull_of_the_trigger_throws_a_rock_after_four_seconds_and_the_next_after_twenty() -> void:
	await _ticks(20)
	watch_signals(drivers)
	main.debug_fire = true
	await _ticks(2)
	main.debug_fire = false  # a chase that has begun needs no hand on it
	assert_true(driver.is_chasing())
	var began: float = driver.chase_at
	await _wait(3.75 - (SimClock.now() - began), Callable(), 4.0)
	assert_eq(driver.lamps_lit(SimClock.now()), 16, "every lamp burns before the shot")
	await _wait(2.0, func() -> bool: return driver.shots == 1, 4.0)
	assert_almost_eq(driver.fired_at - began, 4.0, 0.03, "seconds from the trigger to the shot")
	assert_eq(drivers.rocks().size(), 1)
	var rock: MassDriverRock = drivers.rocks()[0]
	assert_eq(rock.target, PLANET)
	assert_almost_eq(rock.flight_s, 51.0, 1.0, "seconds of flight from 4,000 km")
	var left_at: float = rock.fired_at
	main.debug_fire = true  # held: the next one follows by itself
	await _wait(3.0)
	assert_true(driver.is_loading(), "the next rock is on the rails")
	assert_eq(driver.lamps_lit(SimClock.now()), 0, "the lamps rest")
	var flash: float = driver.flash(SimClock.now())
	assert_eq(flash, 0.0)
	await _wait(25.0, func() -> bool: return driver.shots == 2)
	main.debug_fire = false
	assert_almost_eq(driver.fired_at - left_at, 20.0, 0.6, "seconds from shot to shot")
	assert_signal_emit_count(drivers, "load_began", 1)
	await _wait(60.0, func() -> bool: return drivers.landed_count == 1)
	assert_eq(drivers.landed_count, 1)
	assert_almost_eq(SimClock.now() - left_at, 51.0, 1.5, "it lands when it should")
	assert_between(drivers.last_off_m, 0.0, 75000.0, "within a degree of the point aimed at")
	assert_eq(drivers.hits.burning(PLANET, SimClock.now()).size(), 1, "and burns there")


func test_it_does_not_fire_without_a_planet_ahead_and_breaks_off_when_the_bow_leaves_it() -> void:
	_turn(90.0)
	await _ticks(20)
	drivers.trigger(ship)
	assert_eq(driver.waits, MassDriver.Wait.NO_PLANET)
	assert_false(driver.is_chasing())
	_turn(-90.0)
	await _ticks(2)
	drivers.trigger(ship)
	assert_true(driver.is_chasing())
	await _wait(2.0, Callable(), 4.0)
	_turn(90.0)
	await _ticks(2)
	assert_false(driver.is_chasing(), "broken off")
	assert_true(driver.loaded, "its rock stays")
	assert_eq(driver.shots, 0)
	await _wait(1.1, Callable(), 4.0)
	assert_eq(driver.lamps_lit(SimClock.now()), 0, "the lamps have wound down")


func test_it_loads_only_in_an_asteroid_field() -> void:
	await _ticks(20)
	_put(ship.global_transform.translated(Vector3(-9000.0, 0.0, 0.0)))
	await _ticks(20)
	assert_false(driver.in_field)
	assert_eq(driver.waits, MassDriver.Wait.NONE, "the rock it came with can still go")
	drivers.trigger(ship)
	await _wait(30.0)
	assert_eq(driver.shots, 1)
	assert_false(driver.loaded or driver.is_loading(), "nothing comes in out here")
	assert_eq(driver.wait_text(SimClock.now()), "no rock: fly into an asteroid field")
	for place: int in MassDriverRules.LAMPS:
		assert_eq(driver.lamp_level(place, SimClock.now()), 0.0, "the lamps are dark")
	drivers.trigger(ship)
	assert_false(driver.is_chasing())
	_put(ship.global_transform.translated(Vector3(9000.0, 0.0, 0.0)))
	await _ticks(20)
	assert_true(driver.is_loading(), "back at the field, one sets off")
	_put(ship.global_transform.translated(Vector3(-9000.0, 0.0, 0.0)))
	await _wait(16.0)
	assert_true(driver.loaded, "and comes in, whatever the ship did since")


func test_a_friend_ahead_keeps_the_rock_and_an_enemy_does_not() -> void:
	var ahead: Vector3 = ship.global_transform * driver.cradle - ship.global_basis.z * 6000.0
	var other: CapitalShip = _enemy(&"centauri_vorchan", ahead, &"centauri")
	await _ticks(20)
	drivers.trigger(ship)
	assert_eq(driver.waits, MassDriver.Wait.IN_THE_WAY)
	other.global_position += ship.global_basis.x * 1500.0
	SimCore.touch_moved(other)
	await _ticks(20)
	assert_eq(driver.waits, MassDriver.Wait.NONE, "clear of the line")


func test_a_rock_crushes_what_is_in_its_way_at_sixty_ticks_and_at_thirty() -> void:
	for ticks: int in [60, 30]:
		driver.fill()
		var ahead: Vector3 = ship.global_transform * driver.cradle - ship.global_basis.z * 2500.0
		var foe: CapitalShip = _enemy(&"centauri_vorchan", ahead)
		var by: Array[int] = []
		foe.damageable.destroyed.connect(func(info: HitInfo) -> void: by.append(info.shooter_id))
		await _ticks(20)
		var struck: int = drivers.ships_struck
		drivers.trigger(ship)
		assert_true(driver.is_chasing(), driver.wait_text(SimClock.now()))
		_speed(2.0, ticks)
		var from: float = SimClock.now()
		while SimClock.now() - from < 8.0:
			await get_tree().physics_frame
		_speed(1.0)
		assert_eq(drivers.ships_struck, struck + 1, "it met the one ship at %d ticks" % ticks)
		assert_true(foe.damageable.hull.destroyed, "which is no more")
		assert_eq(by, [ship.get_instance_id()] as Array[int], "for the thrower's account")
		assert_false(ship.damageable.hull.destroyed, "the thrower is whole")
		foe.queue_free()
		DebugConsole.registry.execute("wrecks clear")  # the next one is put where this one broke up
		await _ticks(2)


func test_a_rebase_and_a_pause_do_not_move_a_rock() -> void:
	await _ticks(20)
	drivers.trigger(ship)
	await _wait(9.0, func() -> bool: return driver.shots == 1 and SimClock.now() - driver.fired_at > 2.0, 4.0)
	var rock: MassDriverRock = drivers.rocks()[0]
	var from_ship: Vector3 = rock.local_at(main.world, SimClock.now()) - ship.global_position
	main.world.rebase(Vector3(3000.0, -1200.0, 5000.0))
	assert_lt((rock.local_at(main.world, SimClock.now()) - ship.global_position).distance_to(from_ship), 2.0, "a rebase carries it along")
	var way: float = rock.way_done(SimClock.now())
	get_tree().paused = true
	await get_tree().create_timer(0.3, true).timeout
	assert_eq(rock.way_done(SimClock.now()), way, "it hangs still in a pause")
	get_tree().paused = false
	await _ticks(5)
	assert_gt(rock.way_done(SimClock.now()), way)


func test_a_driver_shot_off_in_the_chase_is_gone_with_its_rock_until_the_ship_is_made_whole() -> void:
	await _ticks(20)
	drivers.trigger(ship)
	await _wait(1.0, Callable(), 4.0)
	ship.damage.hit("prong_r", Vector3.ZERO, 1.0e4)
	await _wait(1.0, Callable(), 4.0)
	assert_true(driver.is_chasing(), "another section's loss does not touch it")
	var rotor: CapitalRotor = null
	for each: CapitalRotor in ship.rotors:
		if each.piece_name == driver.piece:
			rotor = each
	assert_not_null(rotor, "it is a piece of the hull")
	ship.damage.hit(driver.section, driver.cradle, 1.0e5)
	await _ticks(3)
	assert_true(driver.is_off)
	assert_false(driver.is_chasing())
	assert_false(rotor.visual_pivot.visible, "the hull is drawn without it")
	assert_false(ship.damage.is_destroyed, "the ship fights on")
	var loose: Array[Node] = CapitalWrecks.of(main.world).get_children().filter(func(n: Node) -> bool: return n is CapitalChunk)
	assert_eq(loose.size(), 2, "the driver and its rock drift off")
	await _wait(6.0)
	assert_eq(driver.shots, 0, "no shot")
	drivers.trigger(ship)
	assert_eq(driver.wait_text(SimClock.now()), "shot off")
	for chunk: Node in loose:
		assert_gt((chunk as CapitalChunk).global_position.distance_to(ship.global_position), 0.0)
	assert_false(ship.damageable.hull.destroyed)
	ship.damageable.restore()
	await _ticks(20)
	assert_false(driver.is_off, "back on a ship made whole")
	assert_true(rotor.visual_pivot.visible)
	assert_true(driver.loaded)


func test_no_crew_fires_by_itself_and_an_order_fires_one_shot() -> void:
	var beside: Vector3 = ship.global_position - ship.global_basis.x * 3000.0
	var rest: Vector3 = main.world.rest_velocity()
	var ai: CapitalShip = CapitalShip.create(DRIVER_SHIP, &"centauri", "VALERIUS", rest)
	main.world.spawn(ai, main.world.to_universe(beside), ship.global_basis)
	ai.set_course(-ai.global_basis.z, rest)
	await _wait(3.0)
	var theirs: MassDriver = drivers.driver_of(ai)
	assert_not_null(theirs)
	assert_eq(theirs.waits, MassDriver.Wait.NONE, "it could")
	assert_false(theirs.is_chasing(), "and does not")
	assert_true(drivers.order(ai))
	assert_between(theirs.ordered_at - SimClock.now(), 0.0, MassDrivers.STAGGER_S)
	assert_true(drivers.order(ai, true))
	drivers.trigger(ship)
	await _wait(6.0, func() -> bool: return drivers.rocks().size() == 2, 4.0)
	assert_eq(drivers.rocks().size(), 2)
	if drivers.rocks().size() == 2:
		var a: MassDriverRock = drivers.rocks()[0]
		var b: MassDriverRock = drivers.rocks()[1]
		assert_gt(a.lands_at.angle_to(b.lands_at) * 4780.0, 1.0, "two ships beside each other land km apart")
	await _wait(25.0)
	assert_eq(theirs.shots, 1, "one shot for one order")


func test_one_thread_six_and_a_delayed_step_land_the_same() -> void:
	var backup: Array = [Settings.get_value(&"perf_threads"), Settings.get_value(&"sim_step")]
	var runs: Array[Vector3] = []
	for how: Array in [[1, &"threaded"], [6, &"threaded"], [6, &"delayed"]]:
		Settings.set_value(&"perf_threads", how[0])
		Settings.set_value(&"sim_step", how[1])
		main.queue_free()
		await _ticks(3)
		await _start(11)
		await _ticks(20)
		drivers.trigger(ship)
		await _wait(6.0, func() -> bool: return driver.shots == 1, 4.0)
		runs.append(drivers.rocks()[0].lands_at)
	Settings.set_value(&"perf_threads", backup[0])
	Settings.set_value(&"sim_step", backup[1])
	assert_lt(runs[0].distance_to(runs[1]) * 4.78e6, 5.0, "m apart on the ground, one thread and six")
	assert_lt(runs[0].distance_to(runs[2]) * 4.78e6, 5.0, "threaded and delayed")


func test_the_console_tells_and_fires() -> void:
	await _ticks(20)
	assert_true(_console("driver info").ok)
	assert_eq(DebugConsole.registry.read("mass_driver.state")["value"], "ready")
	assert_true(_console("driver fire").ok)
	assert_true(driver.is_chasing())
	await _wait(6.0, func() -> bool: return driver.shots == 1, 4.0)
	assert_eq(int(DebugConsole.registry.read("mass_driver.flying")["value"]), 1)
	assert_true(_console("driver load").ok)
	assert_true(driver.loaded)
	assert_true(_console("driver hit").ok)
	await _ticks(3)
	await wait_process_frames(2)
	assert_eq(drivers.hits.burning(PLANET, SimClock.now()).size(), 1)
	var shown: Array[Node] = main.find_children("*", "MeshInstance3D", true, false).filter(func(n: Node) -> bool:
		var paint := (n as MeshInstance3D).material_override as ShaderMaterial
		return paint != null and paint.get_shader_parameter(&"hit_count") == 1)
	assert_eq(shown.size(), 1, "the planet's own surface shows the fire")
