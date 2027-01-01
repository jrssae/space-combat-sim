extends TestSteps
## A recalled Starfury that docks is home, not lost: it leaves its wing, is ready to launch again a few seconds later, and Babylon 5 counts
## every one of a wing's twelve whatever launches, docks, or is shot down meanwhile. The flight in is `test_recall_all_wings`'s.

const STARFURY: StringName = &"starfury_aurora"

var main: Main = null
var _saved: Variant = null
var _saved_liveries: Variant = null


func before_each() -> void:
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	_saved_liveries = Settings.get_value(FreeFlightLivery.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(STARFURY))
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	Settings.set_value(FreeFlightLivery.SETTING, _saved_liveries)


# The player of Alpha in free flight, launched and alone.
func _start() -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = 24
	add_child_autofree(main)
	await _ticks(2)
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return false
	assert_eq(main.services.start_with_hull_launch(), "")
	await _ticks(2)
	main.launches.skip()
	await _all_away()
	return true


func _all_away() -> void:
	for i: int in 60:
		if main.launches.launches.is_empty():
			return
		await _ticks(60)
	assert_true(main.launches.launches.is_empty(), "every fighter is away")


func _launch(wing: String, count: int = 0) -> bool:
	return bool(main.station_commands.run(&"launch", wing, PackedStringArray(), count)["ok"])


# Control calls everybody home, and they have turned: one just launched flies clear of the station first.
func _recall() -> void:
	assert_true(main.station_commands.run(&"recall")["ok"])
	for i: int in 60:
		await _ticks(30)
		if main.docking.wingmen.called.is_empty():
			return
	fail_test("all turn for home")


# The recalled fighters of `wing` are through the doors, `most` of them at most.
func _dock(wing: String, most: int = 12) -> void:
	for entry: Dictionary in main.docking.passage.entries.duplicate():
		if entry["wing"] == wing and most > 0:
			main.docking.passage.dock_now(entry)
			most -= 1


# Where the wing's twelve are; they always add up.
func _tally(wing: String) -> Array:
	var where: Dictionary[String, int] = main.launches.wings.tally(wing)
	assert_eq(where.values().reduce(func(a: int, b: int) -> int: return a + b), LaunchDirector.WING_SIZE, "%s adds up: %s" % [wing, where])
	var count: Vector2i = main.launches.wings.state(wing)["recalled"]
	assert_eq(count.y - count.x, where["docking"], "%s: the recall waits for those the sitrep has docking" % wing)
	return [where["out"], where["docking"], where["arming"], where["ready"]]


# What the HUD's rows say of the station's wings.
func _rows() -> Dictionary:
	var out: Dictionary = {}
	for row: Dictionary in main._build_hud_input().ship_rows:
		out[row["label"]] = row["state"]
	return out


func _down() -> Array:
	return main.wings.hud_roster().filter(func(row: Dictionary) -> bool: return row["down"])


func _flying(wing: String) -> int:
	return main.ships.alive(ShipPool.ALLY_TYPE).filter(func(c: Combatant) -> bool:
			return c.display_name.begins_with(wing) and WingDirector.is_in_play(c)).size()


func test_a_recalled_wingman_that_docks_is_home_and_flies_again_in_seconds() -> void:
	if not await _start():
		return
	assert_eq(_tally("alpha"), [1, 0, 0, 11], "the player's own ship is out")
	assert_true(_launch("alpha", 3))
	await _all_away()
	assert_eq(_tally("alpha"), [4, 0, 0, 8])
	await _recall()
	assert_eq(_tally("alpha"), [1, 3, 0, 8])
	assert_eq(main.wings.hud_roster().map(func(row: Dictionary) -> String: return row["behaviour"]), ["docking", "docking", "docking"])
	_dock("alpha", 1)
	var home: String = main.docking.last_visit.ship_name
	assert_eq(main.docking.last_notice, "%s DOCKED" % home)
	await _ticks(3)
	assert_eq(_down(), [], "nobody is down")
	assert_eq(main.wings.player_wing().members().size(), 2, "it is no wingman any more")
	assert_false(main.wings.hud_roster().any(func(row: Dictionary) -> bool: return row["callsign"] == home), "nor on the HUD")
	assert_eq(_tally("alpha"), [1, 2, 1, 8])
	_dock("alpha")
	await _ticks(3)
	assert_eq(main.wings.hud_roster(), [] as Array[Dictionary], "no wingman is left")
	assert_eq(main.services.ship.get_instance_id(), main.wings.player_wing().leader.ship.get_instance_id(), "the player still leads the wing")
	await _ticks(ceili(60.0 * LaunchWings.MADE_READY_S))
	assert_eq(_tally("alpha"), [1, 0, 0, 11], "ready again")
	assert_true(_launch("alpha"))
	assert_eq(main.wings.player_wing().members().size(), 11, "the whole wing flies with him again")
	assert_eq(_tally("alpha"), [12, 0, 0, 0])


func test_part_of_a_wing_launches_while_others_of_it_dock() -> void:
	if not await _start():
		return
	assert_true(_launch("beta"))
	assert_eq(_tally("beta"), [12, 0, 0, 0])
	await _all_away()
	await _recall()
	assert_eq(_tally("beta"), [0, 12, 0, 0])
	assert_eq(main.wings.flights_of("BETA").size(), 0, "nobody leads a flight into the bay")
	assert_false(_launch("beta"), "none is aboard")
	assert_eq(main.station_commands.last_line, "Negative. Beta Wing is still coming aboard. Call again in a moment.")
	_dock("beta", 5)
	await _ticks(2)
	assert_eq(_tally("beta"), [0, 7, 5, 0])
	assert_eq(main.station_commands.run(&"sitrep")["lines"][1], "Alpha: 1 out, 11 ready. Beta: 0 out, 7 docking, 5 arming, 0 ready.")
	assert_false(_launch("beta"), "they are being made ready")
	await _ticks(ceili(60.0 * LaunchWings.MADE_READY_S))
	assert_eq(_tally("beta"), [0, 7, 0, 5])
	assert_true(_launch("beta"))
	assert_eq(main.station_commands.last_line, "Rest of Beta Wing, cleared to launch.")
	assert_eq(_tally("beta"), [5, 7, 0, 0])
	assert_eq(_flying("BETA"), 12, "no two of them are one ship")
	await _all_away()
	_dock("beta")
	await _ticks(ceili(60.0 * LaunchWings.MADE_READY_S) + 2)
	assert_eq(_tally("beta"), [5, 0, 0, 7])
	assert_eq(_flying("BETA"), 5)
	assert_true(_launch("all"))
	assert_eq(_tally("beta"), [12, 0, 0, 0])


func test_one_shot_down_is_lost_and_its_successor_is_aboard() -> void:
	if not await _start():
		return
	assert_true(_launch("alpha", 2))
	await _all_away()
	var lost: Combatant = main.wings.player_wing().members()[0]
	var its_name: String = lost.display_name
	await _recall()
	lost.damageable.kill()
	await _ticks(5)
	assert_eq(_down().map(func(row: Dictionary) -> String: return row["callsign"]), [its_name], "a real loss reads down")
	assert_eq(_tally("alpha"), [1, 1, 0, 10])
	_dock("alpha")
	await _ticks(3)
	assert_eq(_down().size(), 1, "and only that one")


func test_the_recall_counts_up_wing_by_wing_as_the_launch_does() -> void:
	if not await _start():
		return
	assert_eq(_rows(), {}, "nothing is launched or recalled")
	assert_true(_launch("beta"))
	assert_true(_launch("alpha", 3))
	await _ticks(20)
	assert_eq(_rows(), {"ALPHA WING": "LAUNCHING 1 OF 4", "BETA WING": "LAUNCHING 0 OF 12"}, "the player's own ship is out")
	await _all_away()
	await _ticks(20)
	assert_eq(_rows(), {})
	await _recall()
	await _ticks(20)
	assert_eq(_rows(), {"ALPHA WING": "RECALLED 0 OF 3", "BETA WING": "RECALLED 0 OF 12"})
	_dock("beta", 5)
	await _ticks(20)
	assert_eq(_rows()["BETA WING"], "RECALLED 5 OF 12")
	assert_eq(main.station_commands.current_page()[1]["sub"], "recalled 5 of 15")
	_tally("beta")
	# One is shot down on its way in: the count ends without it.
	for entry: Dictionary in main.docking.passage.entries:
		if entry["wing"] == "beta":
			(entry["combatant"] as Combatant).damageable.kill()
			break
	await _ticks(20)
	assert_eq(_rows()["BETA WING"], "RECALLED 5 OF 11")
	assert_eq(main.station_commands.current_page()[1]["sub"], "recalled 5 of 14", "nor does the line for all of them wait for it")
	_tally("beta")
	# Some launch again meanwhile.
	await _ticks(ceili(60.0 * LaunchWings.MADE_READY_S))
	assert_true(_launch("beta"))
	await _ticks(20)
	assert_eq(_rows()["BETA WING"], "RECALLED 5 OF 11, LAUNCHING 0 OF 6")
	_dock("beta")
	_dock("alpha")
	await _ticks(20)
	assert_string_starts_with(_rows()["BETA WING"], "RECALLED 11 OF 11")
	assert_eq(_rows()["ALPHA WING"], "RECALLED 3 OF 3")
	await _all_away()
	await _ticks(ceili(60.0 * RecallCount.SHOWN_S) + 20)
	assert_eq(_rows(), {}, "all home")


func test_a_wing_recalled_on_its_racks_is_counted_whole() -> void:
	if not await _start():
		return
	assert_true(_launch("zeta"))
	await _ticks(30)
	assert_true(main.station_commands.run(&"recall")["ok"])
	await _ticks(20)
	assert_eq(_rows(), {"ZETA WING": "RECALLED 0 OF 12"})
	assert_eq(_tally("zeta"), [0, 12, 0, 0])


func test_one_called_home_while_it_is_repaired_stays_inside() -> void:
	if not await _start():
		return
	assert_true(_launch("alpha", 1))
	await _all_away()
	var wingman: Combatant = main.wings.player_wing().members()[0]
	assert_eq(main.docking.start_wingman(wingman), "")
	main.docking.passage.dock_now(main.docking.passage.entry_named(wingman.display_name))
	await _ticks(2)
	assert_eq(main.docking.visit_of(wingman.display_name).state, DockVisit.State.REPAIR)
	assert_true(main.station_commands.run(&"recall")["ok"])
	await _ticks(2)
	assert_eq(_tally("alpha"), [1, 0, 1, 10])
	assert_eq(main.wings.hud_roster(), [] as Array[Dictionary])


func test_a_recall_called_off_gives_the_station_its_wing_back() -> void:
	if not await _start():
		return
	assert_true(_launch("delta"))
	await _all_away()
	await _recall()
	for entry: Dictionary in main.docking.passage.entries.duplicate():
		main.docking.passage.end(entry, DockingPassage.POWER_LOST)
	await _ticks(2)
	assert_eq(main.wings.flight_strength("DELTA"), 12)
	assert_eq(_tally("delta"), [12, 0, 0, 0])


func test_one_called_home_on_its_rack_flies_clear_of_the_station_before_it_turns() -> void:
	if not await _start():
		return
	assert_true(_launch("zeta", 0))
	await _ticks(30)
	assert_true(main.station_commands.run(&"recall")["ok"])
	await _ticks(2)
	assert_eq(main.docking.passage.entries.size(), 0, "no way home is laid from a turning rack")
	assert_eq(main.docking.wingmen.called.size(), 12)
	var keep_out: DockKeepOut = main.docking.lane.keep_out
	var turned: Array[String] = []
	var out_m: Dictionary[String, float] = {}
	for i: int in 400:
		await _ticks(10)
		for entry: Dictionary in main.docking.passage.entries:
			var c: Combatant = entry["combatant"]
			var local: Vector3 = main.far_props.station.global_transform.affine_inverse() * c.ship.global_position
			var from_axis: float = Vector2(local.x, local.y).length()
			if entry["stage"] == &"out":
				assert_gt(from_axis, out_m.get(c.display_name, 0.0) - 1.0, "%s never turns back in among the arms" % c.display_name)
				out_m[c.display_name] = from_axis
			elif not turned.has(c.display_name):
				turned.append(c.display_name)
				assert_lt(keep_out.inside(local), 0, "%s turns outside the drum's arms" % c.display_name)
		if turned.size() == 12:
			break
	assert_eq(turned.size(), 12, "all turn for home")
	assert_eq(out_m.size(), 12, "each flew straight out first")


func test_a_wing_launched_by_control_waits_clear_of_the_drum() -> void:
	if not await _start():
		return
	assert_true(_launch("zeta", 0))
	await _all_away()
	await _ticks(15 * 60)
	var seen: int = 0
	for c: Combatant in main.ships.alive(ShipPool.ALLY_TYPE):
		if c.display_name.begins_with("ZETA"):
			seen += 1
			var local: Vector3 = main.far_props.station.global_transform.affine_inverse() * c.ship.global_position
			assert_gt(Vector2(local.x, local.y).length(), 1100.0, "%s does not hover among the turning arms" % c.display_name)
	assert_eq(seen, 12)
