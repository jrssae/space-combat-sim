extends FleetCase
## The fleet sandbox's fight in the real scene: the chosen fleets come as chosen, the player flies for its own in any hull, and
## both sides fight.


func _fight(extra: Dictionary, ship: StringName = &"") -> void:
	await _start(GameFlow.scenario_path(FleetSandbox.SCENARIO), func(scene: Main) -> void:
		scene.player_ship = ship
		scene.fleet_choice = FleetSandbox.defaults().merged(extra, true))


func _clear_of_everyone() -> bool:
	var me: Vector3 = main.services.ship.global_position
	for group: FleetGroup in spawner.groups:
		for ship: CapitalShip in group.live_capitals():
			if ship.global_position.distance_to(me) < ship.half_extents().length() * 0.6:
				return false
	return true


func test_the_file_alone_makes_the_default_fight() -> void:
	await _start(GameFlow.scenario_path(FleetSandbox.SCENARIO))
	assert_eq(spawner.groups.size(), 2)
	assert_eq([spawner.groups[0].faction, spawner.groups[1].faction], [&"earth_alliance", &"renegades"])
	assert_eq([_is_here(spawner.groups[0]), _is_here(spawner.groups[1])], [true, true])


func test_the_player_flies_for_its_fleet_in_any_hull(hull: StringName = use_parameters([&"starfury_aurora", &"ea_shuttle", &"ea_omega"])) -> void:
	await _fight({"own": &"minbari_guard", "enemy": &"minbari_guard", "range_m": 8000.0}, hull)
	assert_eq(main.services.player_hull, hull)
	assert_eq(main.services.combatant.faction, &"minbari")
	assert_eq(main.services.combatant.faction, &"minbari")
	assert_eq([spawner.groups[0].faction, spawner.groups[1].faction], [&"minbari", &"raiders"], "the same fleet on both sides: two flags")
	assert_true(_clear_of_everyone())


func test_both_fleets_come_by_jump_and_fight() -> void:
	await _fight({"own": &"centauri_squadron", "enemy": &"ea_picket", "range_m": 8000.0, "arrive": FleetData.JUMP})
	assert_eq(spawner.groups[0].live_capitals().size() + spawner.groups[1].live_capitals().size(), 0, "nobody at first")
	await _fly(100.0, func() -> bool: return _is_here(spawner.groups[0]) and _is_here(spawner.groups[1]))
	for group: FleetGroup in spawner.groups:
		assert_true(_is_here(group), group.describe())
		assert_eq(group.points_opened, 1, "one point a fleet")


# From 25 km a fight opens after a good two minutes at most, in formation, with nobody run into.
func test_placed_fleets_start_under_way_and_open_fire_soon(own: StringName = use_parameters([&"ea_line", &"centauri_squadron"])) -> void:
	await _fight({"own": own, "enemy": &"ea_picket", "range_m": 25000.0})
	var rams: Array[String] = _count_rams()
	var began: Array[float] = []
	for group: FleetGroup in spawner.groups:
		var mps: float = group.closing.speed_mps
		began.append(mps)
		assert_between(mps, 60.0, FleetClosing.MAX_MPS)
		for ship: CapitalShip in group.live_capitals():
			assert_almost_eq(_way_of(group, ship), Vector3(0.0, 0.0, -mps), Vector3.ONE * 2.0, "%s: along its bow" % ship.name)
		for c: Combatant in group.live_craft():
			var way: Vector3 = group.basis.inverse() * (TierDirector.flying_velocity(c.ship) - main.world.rest_velocity())
			assert_almost_eq(way, Vector3(0.0, 0.0, -mps), Vector3.ONE * 10.0, "its wings in step")
	await _fly(45.0)
	for group: FleetGroup in spawner.groups:
		assert_lt(_off_places(group), 300.0, "the formation holds: %s" % group.describe())
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var t0: float = SimClock.now()
	await _fly(TIME_LIMIT_S, func() -> bool: return guns.shots > 0 or guns.far.landing.hits > 0)
	assert_lt(SimClock.now() - t0, 85.0, "the first shots within 130 s")
	var slowing: Callable = func(ship: CapitalShip, i: int) -> bool: return -_way_of(spawner.groups[i], ship).z < began[i] - 5.0
	await _fly(45.0, func() -> bool: return range(2).all(func(i: int) -> bool: return spawner.groups[i].live_capitals().all(slowing.bind(i))))
	for i: int in 2:
		for ship: CapitalShip in spawner.groups[i].live_capitals():
			assert_true(slowing.call(ship, i), "%s is slowing down" % ship.name)
	assert_eq(rams, [] as Array[String])


func test_fleets_that_jump_in_keep_their_speed_and_open_out() -> void:
	await _fight({"own": &"ea_line", "enemy": &"ea_picket", "range_m": 25000.0, "arrive": FleetData.JUMP})
	var rams: Array[String] = _count_rams()
	var own: FleetGroup = spawner.groups[0]
	await _fly(30.0, func() -> bool: return _is_here(own))
	assert_true(_is_here(own), own.describe())
	await _fly(5.0)
	var off: float = _off_places(own)
	for ship: CapitalShip in own.live_capitals():
		assert_gt(-_way_of(own, ship).z, 50.0, "%s keeps its speed" % ship.name)
		assert_gt((-ship.global_basis.z).dot(own.basis * Vector3.FORWARD), 0.95, "%s: its bow leads" % ship.name)
	await _fly(80.0)
	assert_lt(_off_places(own), 0.5 * off, "on their way to their places")
	assert_eq(rams, [] as Array[String])


# Two kilometer-long hulls that turn about to brake come out of the point side by side.
func test_long_hulls_that_turn_about_have_room_for_it() -> void:
	await _fight({"own": &"brakiri_convoy", "enemy": &"raider_band", "range_m": 8000.0, "arrive": FleetData.JUMP})
	var rams: Array[String] = _count_rams()
	await _fly(60.0)
	assert_eq(rams, [] as Array[String])
	assert_eq(spawner.groups[0].live_capitals().size(), 2, spawner.groups[0].describe())
