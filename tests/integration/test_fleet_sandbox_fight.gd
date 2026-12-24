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
