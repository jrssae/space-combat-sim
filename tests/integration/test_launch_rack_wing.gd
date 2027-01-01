extends TestSteps
## Free flight's launch bay holds the rest of the player's wing: a parked Starfury on every other carriage of the arm, whatever the
## player flies, in the wing's paint, numbered 2 to 12. They stay when the player leaves, follow a change of ship or livery, are nothing to target,
## and give their carriages to real fighters.

const STARFURY: StringName = &"starfury_aurora"
const THUNDERBOLT: StringName = &"ea_thunderbolt"
const SHUTTLE: StringName = &"ea_shuttle"

var main: Main = null
var _saved: Variant = null
var _saved_liveries: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	_saved_liveries = Settings.get_value(FreeFlightLivery.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(STARFURY))
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	Settings.set_value(FreeFlightLivery.SETTING, _saved_liveries)


func _main(scenario: String = ScenarioLoader.FREE_FLIGHT_PATH, ship: StringName = &"") -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = scenario
	main.player_ship = ship
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = 12
	add_child_autofree(main)
	await _ticks(2)


func _launch() -> void:
	assert_eq(main.services.start_with_hull_launch(), "")
	await _ticks(2)


func _parked() -> Array[MeshInstance3D]:
	return (main.services.scene_root.get_node(NodePath(LaunchRackWing.NODE_NAME)) as LaunchRackWing).parked()


func _numbers() -> Array:
	return _parked().map(func(m: MeshInstance3D) -> int: return int(m.get_instance_shader_parameter(&"livery_number")))


# Every parked fighter stands in a stored place of `wing`'s arm that the player's own (door 1, first wave) does not take.
func _assert_hangs_on(wing: String, key: String) -> void:
	var parked: Array[MeshInstance3D] = _parked()
	assert_eq(parked.size(), 11, "the other eleven of the wing")
	if parked.size() != 11:
		return
	var station: Station = main.launches.station()
	var free: Array[Vector3] = []
	for bay: Dictionary in station.hardpoints.bays_of(wing):
		free.append(bay["staging"])
		if int(bay["door_number"]) != main.docking.relaunch_door:
			free.append(bay["rail_start"])
	for one: MeshInstance3D in parked:
		var at: Vector3 = (one.get_parent().get_parent() as Node3D).transform * one.position  # the drum's frame, from the section's
		var found: int = free.find_custom(func(p: Vector3) -> bool: return p.distance_to(at) < 0.05)
		assert_gt(found, -1, "%s hangs in a free place of %s's arm" % [one.name, wing])
		if found >= 0:
			free.remove_at(found)
		assert_eq(one.mesh, MeshAssets.for_asset(ShipCatalog.hull_spec(STARFURY).asset_id), "a Starfury")
		assert_eq(one.get_instance_shader_parameter(&"livery_primary"),
				Livery.shader_value(FreeFlightLivery.paint(STARFURY, key).primary), "in the wing's paint")
		assert_eq(one.layers, LightRig.INTERIOR_LAYER, "lit as the hall is")
	assert_eq(_numbers(), range(2, 13), "their own numbers")


func test_the_rest_of_the_wing_hangs_on_the_arm_and_stays() -> void:
	FreeFlightLivery.store(STARFURY, "beta")
	await _main()
	var ships: int = main.services.ships.all_ships().size()
	var targets: int = get_tree().get_nodes_in_group(Targetable.GROUP).size()
	await _launch()
	_assert_hangs_on("beta", "beta")
	assert_eq(main.services.ships.all_ships().size(), ships, "no ship")
	assert_eq(get_tree().get_nodes_in_group(Targetable.GROUP).size(), targets, "nothing to target")
	var first: MeshInstance3D = _parked()[0]
	var at: Vector3 = first.position
	main.launches.skip()
	await _ticks(400)
	assert_true(main.launches.launches.is_empty(), "the player is away and the doors shut")
	assert_eq(_parked().size(), 11, "they stay")
	assert_eq(_parked()[0].position, at, "where they hang")


func test_a_change_of_ship_or_livery_redraws_them_and_a_respawn_does_not_double_them() -> void:
	await _main()
	await _launch()
	_assert_hangs_on("alpha", "alpha")
	main.launches.skip()
	await _ticks(400)
	assert_eq(main.ship_swap.swap_to(THUNDERBOLT, "delta"), "")
	await _ticks(2)
	_assert_hangs_on("delta", "delta")
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	await _ticks(2)
	assert_eq(_parked().size(), 0, "a shuttle has no wing in the bay")
	assert_eq(main.ship_swap.swap_to(STARFURY, "zeta"), "")
	await _ticks(2)
	_assert_hangs_on("zeta", "zeta")
	main.respawn()
	await _ticks(2)
	await _launch()
	_assert_hangs_on("zeta", "zeta")


func test_a_thunderbolt_launches_among_starfuries() -> void:
	await _main(ScenarioLoader.FREE_FLIGHT_PATH, THUNDERBOLT)
	assert_eq(main.services.player_type(), THUNDERBOLT)
	await _launch()
	_assert_hangs_on("alpha", "alpha")
	main.launches.skip()
	await _ticks(400)
	assert_eq(main.launches.launch_wing("beta"), "")
	await _ticks(2)
	var beta: Array[Combatant] = main.services.ships.alive(ShipPool.ALLY_TYPE)
	assert_false(beta.is_empty(), "the station's wing is Starfuries")
	for one: Combatant in beta:
		assert_eq(one.ship.spec.asset_id, ShipCatalog.hull_spec(STARFURY).asset_id)


func test_real_fighters_take_their_carriages() -> void:
	await _main()
	await _launch()
	main.launches.skip()
	await _ticks(400)
	assert_eq(main.launches.launch_wing("beta"), "")
	await _ticks(2)
	assert_eq(_parked().size(), 11, "another arm's launch leaves them")
	assert_eq(main.launches.launch_wing("alpha"), "")
	await _ticks(2)
	assert_eq(_parked().size(), 0, "none doubled on a carriage a real one hangs on")


func test_a_scenario_outside_free_flight_has_none() -> void:
	await _main("res://data/scenarios/station_launch.json")
	await _ticks(2)
	assert_false(main.launches.launches.is_empty(), "it starts on the rack")
	assert_eq(_parked().size(), 0)


func test_they_go_with_the_station() -> void:
	await _main()
	await _launch()
	main.launches.skip()
	await _ticks(400)
	assert_eq(_parked().size(), 11)
	main.services.far_props.lose_station()
	await _ticks(5)
	assert_eq(_parked().size(), 0, "none left")
	assert_engine_error_count(0, "nothing reaches for the freed pictures")
