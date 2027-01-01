extends DockingCase
## All four wings of Babylon 5 out in free flight with its traffic about, then all called home at once: every one of them docks, none touches
## anything on the way, and the bay takes them in a few minutes. Also while the player docks among them and wings launch again meanwhile.

## The longest a recall of all 47 may take, sim s: about four minutes as built.
const HOME_S: float = 360.0

var _hits: PackedStringArray = PackedStringArray()
var _saved: Variant = null


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	super()
	_hits.clear()
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, "starfury_aurora")


func after_each() -> void:
	super()
	Settings.set_value(FreeFlightShips.SETTING, _saved)


# Every wing out, the player's own among them. Whether there is a station.
func _all_out(seed_value: int) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	station = main.far_props.station
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return false
	main.scenario_seed = seed_value
	assert_eq(main.services.start_with_hull_launch(), "")
	await _ticks(2)
	main.launches.skip()
	_fast()
	assert_true(await _until(func() -> bool: return main.launches.launches.is_empty(), 60.0))
	assert_true(main.station_commands.run(&"launch", "all")["ok"])
	assert_true(await _until(func() -> bool: return main.launches.launches.is_empty(), 120.0), "all are away")
	await _until(func() -> bool: return false, 5.0)
	for c: Combatant in main.ships.alive(ShipPool.ALLY_TYPE):
		c.damageable.hit_taken.connect(func(info: HitInfo) -> void: _hits.append("%s %s (%s)" % [c.display_name, info, main.docking.describe()]))
	assert_eq(main.ships.alive(ShipPool.ALLY_TYPE).size(), 47)
	return true


func _is_all_home() -> bool:
	return main.docking.passage.entries.is_empty()


func _check_home() -> void:
	assert_eq(_hits, PackedStringArray(), "nobody touched anything")
	assert_eq(main.wings.hud_roster(), [] as Array[Dictionary], "nobody is down, and none is a wingman any more")
	await _until(func() -> bool: return false, LaunchWings.MADE_READY_S + 0.5)
	for wing: String in LaunchDirector.WINGS:
		assert_eq(main.launches.wings.left(wing), 11 if wing == "alpha" else 12, "%s is ready again" % wing)


func test_all_wings_come_home_unharmed() -> void:
	if not await _all_out(1):
		return
	assert_true(main.station_commands.run(&"recall")["ok"])
	assert_true(await _until(_is_all_home, HOME_S), "all are in: %s" % main.docking.describe())
	assert_eq(main.docking.stowed_count, 47)
	assert_false(main.docking.last_visit.skipped, "flown in, not put there by the time limit")
	await _check_home()


func test_the_player_docks_among_them_and_is_launched_again() -> void:
	if not await _all_out(3):
		return
	assert_true(main.station_commands.run(&"recall")["ok"])
	await _until(func() -> bool: return main.docking.stowed_count >= 4, HOME_S)
	assert_eq(main.docking.start_player(), "")
	assert_true(await _until(_is_all_home, 1.5 * HOME_S), "all are in: %s" % main.docking.describe())
	assert_true(await _until(func() -> bool: return not main.launches.locks_controls(), 60.0))
	assert_true(main.services.player_alive)
	assert_eq(rams, 0, "the player touched nobody")
	await _check_home()
	assert_true(main.station_commands.run(&"launch", "alpha", PackedStringArray(), 3)["ok"])
	assert_eq(main.wings.player_wing().members().size(), 3, "they fly with him again")
