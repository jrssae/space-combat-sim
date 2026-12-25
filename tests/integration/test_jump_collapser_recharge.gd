extends CollapserCase
## A battlecrab whose ball has left it needs 60 s before it can fire another (`JumpCollapser`), hit or miss, on the sim's clock; one broken off
## before costs nothing; each ship has its own, so one that is ready takes the shot; with 1 and 6 threads alike.

const RECHARGE_S: float = 60.0

var second: CapitalShip
var fired_by: Array[CapitalShip] = []
var _threads_backup: Variant


func before_each() -> void:
	_threads_backup = Settings.get_value(&"perf_threads")
	super.before_each()
	_watch()


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads_backup)


func _watch() -> void:
	fired_by = []
	collapser.fired.connect(func(ship: CapitalShip, _vortex: JumpVortex) -> void: fired_by.append(ship))


func _second_crab(at: Vector3) -> void:
	second = CapitalShip.create(CRAB, &"shadows", "CRAB 2", Vector3.ZERO)
	world.spawn(second, world.to_universe(at), Basis.IDENTITY)
	second.set_course(Vector3.ZERO, Vector3.ZERO)


# The cruiser's next point, with nothing left of the last one.
func _next_point() -> JumpVortex:
	pool.stop_all()
	enemy.jump_drive.charge()
	return _open_point(400.0)


# Another cruiser in the place of the first, which the crabs' guns wear down in a minute.
func _new_cruiser() -> void:
	pool.stop_all()
	enemy.queue_free()
	enemy = BoxCapital.create(&"cruiser", Factions.EARTH_ALLIANCE, "CRUISER 2", Vector3.ZERO)
	world.spawn(enemy, world.to_universe(Vector3.ZERO), Basis.IDENTITY)


# Runs until `seconds` after the last ball left.
func _until_after_shot(seconds: float) -> void:
	await _fly(RECHARGE_S + 10.0, func() -> bool: return SimClock.now() - float(at_s["fired"]) >= seconds)


func test_it_is_refused_at_59_seconds_and_allowed_at_60() -> void:
	assert_eq(JumpCollapser.rule("recharge_s"), RECHARGE_S)
	_scene(Vector3(3000.0, 0.0, 3000.0), &"shadows")  # a friend's points: it fires by order alone
	assert_eq(collapser.recharge_left_s(crab), 0.0, "ready from the start")
	assert_eq(collapser.fire_at(crab, _open_point(400.0)), "")
	await _fly(1.0)
	assert_eq(collapser.recharge_left_s(crab), 0.0, "not while the ball grows")
	await _until("fired")
	assert_almost_eq(collapser.recharge_left_s(crab), RECHARGE_S, 0.1, "from the moment the ball leaves")
	await _until_after_shot(59.0)
	var point: JumpVortex = _next_point()
	assert_eq(collapser.fire_at(crab, point), "the vortex collapser recharges, 1 s")
	assert_eq(collapser.shots().size(), 0)
	await _until_after_shot(RECHARGE_S)
	assert_eq(collapser.recharge_left_s(crab), 0.0)
	assert_eq(collapser.fire_at(crab, point), "")


func test_a_captain_waits_for_it_and_one_that_is_ready_takes_the_shot() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	_open_point(400.0)
	await _until("collapsed")
	assert_eq(fired_by, [crab] as Array[CapitalShip])
	var heading: Vector3 = crab.global_basis.z
	_next_point()
	await _fly(12.0)
	assert_eq(fired_by.size(), 1, "alone it has to let the next point go")
	assert_almost_eq(crab.global_basis.z, heading, Vector3.ONE * 0.001, "and does not turn toward it")
	_second_crab(Vector3(-4000.0, 0.0, 3000.0))
	await _fly(1.0)
	_next_point()
	await _fly(12.0)
	assert_eq(fired_by, [crab, second] as Array[CapitalShip], "each ship has its own")
	assert_gt(collapser.recharge_left_s(second), collapser.recharge_left_s(crab))
	await _until_after_shot(RECHARGE_S)
	assert_eq(collapser.recharge_left_s(crab), 0.0)
	_new_cruiser()
	_next_point()
	await _fly(12.0)
	assert_eq(fired_by.size(), 3, "a minute later it fires again")


func test_a_miss_costs_as_much_and_a_ball_that_never_left_nothing() -> void:
	_scene(Vector3(0.0, 0.0, 8000.0))
	_open_point(400.0)
	await _fly(1.0)
	assert_eq(collapser.shots().size(), 1)
	CapitalGuns.of(world).hold(crab, true)
	await _fly(1.5)
	assert_eq([collapser.fizzled, collapser.fired_count], [1, 0], "broken off as it grew")
	assert_eq(collapser.recharge_left_s(crab), 0.0)
	CapitalGuns.of(world).hold(crab, false)
	await _until("fired")
	pool.stop_all()
	await _fly(5.0)
	assert_eq([collapser.fizzled, collapser.hits], [2, 0], "a miss")
	assert_almost_eq(collapser.recharge_left_s(crab), RECHARGE_S - (SimClock.now() - float(at_s["fired"])), 0.05)


func test_the_console_tells_each_ships_seconds() -> void:
	_scene(Vector3(3000.0, 0.0, 3000.0))
	_second_crab(Vector3(20000.0, 0.0, 3000.0))
	_open_point(400.0)
	await _until("collapsed")
	var info: String = DebugConsole.registry.execute("collapser info")[0].text()
	assert_string_contains(info, "CRAB: recharges, ")
	assert_string_contains(info, "CRAB 2: ready")
	assert_string_contains(DebugConsole.registry.execute("state collapser.recharges")[0].text(), "CRAB 2: ready")
	crab.free()
	await _fly(0.5)
	assert_false(DebugConsole.registry.execute("collapser info")[0].text().contains("CRAB: "), "gone with its ship")


func test_it_is_the_same_with_one_and_six_threads() -> void:
	var seen: Array[Array] = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		await _ticks(1)  # both runs start at the same place in a tick
		world.free()
		super.before_each()
		_watch()
		_scene(Vector3(2500.0, 400.0, 3000.0))
		_second_crab(Vector3(-4000.0, 0.0, 3000.0))
		await _ticks(10)
		var t0: float = SimClock.now()
		var row: Array = []
		for _shot: int in 3:
			at_s.erase("fired")
			_next_point()
			await _until("fired", 12.0)
			row.append([roundi((float(at_s.get("fired", -1.0)) - t0) * 60.0) if at_s.has("fired") else -1, collapser.fired_count,
					roundi(collapser.recharge_left_s(crab) * 60.0), roundi(collapser.recharge_left_s(second) * 60.0)])
		seen.append(row)
	gut.p(str(seen))
	assert_eq(seen[0], seen[1])
	assert_eq(seen[0][2][1], 2, "both recharge, so the third point is let go")
