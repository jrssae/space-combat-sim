extends GutTest
## The defense grid's showcase from the console in the real main scene (`StationGridShowcase`, `grid showcase ...`): it calls the
## turrets out and in, parks the player and a camera, and gives them drones, a pair of drones for the small turret's two guns, a
## raider or missiles while the station's own mounts stand down. The turrets' own behavior is `test_station_grid_showcase`.

var station: Station
var showcase: StationGridShowcase
var main: Main


func after_each() -> void:
	station = null
	showcase = null
	main = null
	get_tree().paused = false
	ContactScan.invalidate()


# The real main scene in free flight at the station; false (pending) without the station or the turret models.
func _start_main() -> bool:
	get_tree().paused = false
	ContactScan.invalidate()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	add_child_autofree(main)
	await _ticks(2)
	station = main.far_props.station
	if station == null or station.grid == null or station.grid.showcase == null:
		pending("the station or the showcase's turret models are not generated")
		return false
	showcase = station.grid.showcase
	if main.traffic != null:
		main.traffic.auto = false
	return true


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _until(done: Callable, limit_ticks: int) -> bool:
	for i: int in limit_ticks:
		if done.call():
			return true
		await _ticks(1)
	return bool(done.call())


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _ready_to_fire(m: TurretMount) -> bool:
	return bool(m.rig_state().get("ready", false))


func test_the_console_calls_the_showcase_out_and_in_and_parks_the_player_and_a_camera() -> void:
	if not await _start_main():
		return
	assert_true(_run("grid showcase").ok)
	assert_string_contains(_run("grid showcase info").text(), "SC1 small (stowed")
	assert_true(_run("grid showcase on rapid").ok)
	var rapid: TurretMount = showcase.mount("rapid")
	assert_true(await _until(func() -> bool: return _ready_to_fire(rapid), 300), "the rapid gun comes out")
	assert_false(_ready_to_fire(showcase.mount("small")), "the others stay in")
	assert_string_contains(_run("grid").text(), "SC2 rapid (out")
	assert_true(_run("grid showcase off rapid").ok)
	assert_true(await _until(func() -> bool: return float(rapid.rig_state()["deploy"]) <= 0.0, 400), "and goes back in")
	assert_false(_run("grid showcase on tank").ok, "an unknown turret")
	assert_false(_run("grid showcase dance").ok, "an unknown action")
	# The whole grid's switch leaves the showcase as it is.
	assert_true(_run("grid on").ok)
	assert_eq(showcase.out_count(), 0, "grid on calls no showcase turret out")
	assert_true(_run("grid showcase on").ok)
	assert_eq(showcase.out_count(), 4)
	assert_true(_run("grid off").ok)
	assert_false(station.grid.is_on())
	assert_eq(showcase.out_count(), 4, "grid off stows none")
	assert_true(_run("grid on").ok)
	assert_true(station.grid.is_on())
	assert_true(_run("grid showcase off").ok)
	assert_eq(showcase.out_count(), 0)
	# The viewing spots.
	assert_true(_run("grid showcase view").ok)
	var spot: Vector3 = station.frame_piece.global_transform * StationGridShowcase._vec3(showcase.data["view"]["position"])
	assert_lt(main.services.ship.global_position.distance_to(spot), 1.0, "the player is at the row's viewing spot")
	assert_true(_run("grid showcase view heavy").ok)
	var heavy: TurretMount = showcase.mount("heavy")
	assert_between(main.services.ship.global_position.distance_to(heavy.global_position), 60.0, 240.0, "close on the heavy gun")
	assert_lt((-main.services.ship.global_basis.z).angle_to(heavy.global_position - main.services.ship.global_position), 0.2,
			"looking at it")
	assert_false(_run("grid showcase view tank").ok)
	assert_true(_run("grid showcase film interceptor").ok)
	assert_true(main.services.camera_rig.is_playing_shot(), "a held camera")
	assert_true(showcase.filming)
	assert_true(_run("grid showcase film off").ok)
	assert_false(main.services.camera_rig.is_playing_shot())
	assert_false(_run("grid showcase film tank").ok)


func test_the_console_gives_the_showcase_a_drone_and_missiles_while_the_stations_own_mounts_stand_down() -> void:
	if not await _start_main():
		return
	var sim: SimCore = showcase.mounts[0].bound_sim()
	if sim == null:
		pending("no native core in the main scene")
		return
	var core: Object = sim.core
	assert_false(_run("grid showcase target tank").ok)
	assert_false(_run("grid showcase target drone tank").ok)
	assert_true(_run("grid showcase view").ok)
	assert_true(_run("grid showcase target drone rapid").ok)
	var rapid: TurretMount = showcase.mount("rapid")
	assert_eq(showcase.target_kind, "drone")
	assert_eq(showcase.out_count(), 1, "only the gun the drone is for is called out")
	assert_false(station.grid.free_sides().has(String(Factions.RAIDERS)), "the grid itself goes on holding fire")
	for m: TurretMount in station.grid.mounts:
		assert_false(bool(core.turret_state(m.slot())["live"]), "%s stands down" % m.mount_name)
	assert_true(await _until(func() -> bool: return rapid.shots > 0, 900), "the rapid gun fires at the drone")
	var drones: Array = main.services.ships.alive().filter(func(c: Combatant) -> bool: return c.display_name.begins_with("DRONE"))
	assert_eq(drones.size(), 1, "one drone out")
	assert_true((drones[0] as Combatant).damageable.invulnerable, "which no hit harms")
	assert_eq(showcase.mount("small").shots, 0, "the stowed turrets do not fire")
	assert_string_contains(_run("grid showcase").text(), "target drone for rapid, pass 1")
	assert_true(_run("grid showcase target off").ok)
	assert_eq(showcase.target_kind, "")
	assert_false(station.grid.free_sides().has(String(Factions.RAIDERS)), "the grid held fire throughout")
	assert_eq(rapid.only_id, TurretMount.ONLY_NOTHING, "with no target the turrets may shoot at nothing")
	assert_eq(main.services.ships.alive().filter(func(c: Combatant) -> bool: return c.display_name.begins_with("DRONE")).size(), 0)
	for m: TurretMount in station.grid.mounts:
		assert_true(bool(core.turret_state(m.slot())["live"]), "%s is back" % m.mount_name)
	# Missiles: the interceptor alone comes out and shoots them down.
	assert_true(_run("grid showcase target missile").ok)
	var interceptor: TurretMount = showcase.mount("interceptor")
	assert_true(await _until(func() -> bool: return showcase.missiles_launched >= 3 and interceptor.shots > 0, 1500),
			"missiles fly and the interceptor fires at them")
	assert_eq(showcase.out_count(), 1)
	assert_true(await _until(func() -> bool: return station.grid.readouts()[3] > 0, 600), "it shoots a missile down")
	assert_true(_run("grid showcase off").ok)
	assert_eq(showcase.target_kind, "", "calling every turret in ends the target")


func test_a_pair_of_drones_shows_the_small_turrets_two_guns_each_on_its_own() -> void:
	if not await _start_main():
		return
	var small: TurretMount = showcase.mount("small")
	var sim: SimCore = small.bound_sim()
	if sim == null:
		pending("no native core in the main scene")
		return
	assert_gt(small.twin_slot(), -1, "the twin's second gun has a slot of its own")
	assert_true(_run("grid showcase view").ok)
	assert_true(_run("grid showcase target pair small").ok)
	var drones := func() -> Array:
		return main.services.ships.alive().filter(func(c: Combatant) -> bool: return c.display_name.begins_with("DRONE"))
	assert_true(await _until(func() -> bool: return drones.call().size() == 2, 900), "two drones out")
	var ids: Array = (drones.call() as Array).map(func(c: Combatant) -> int: return c.ship.get_instance_id())
	var shots := func(s: int) -> int: return int(sim.core.turret_state(s)["shots"])
	assert_true(await _until(func() -> bool: return shots.call(small.slot()) >= 2 and shots.call(small.twin_slot()) >= 2, 1800),
			"both guns fire")
	var first: int = int(sim.core.turret_state(small.slot())["aimed_at"])
	var second: int = int(sim.core.turret_state(small.twin_slot())["aimed_at"])
	assert_true(ids.has(first) and ids.has(second), "each gun on a drone")
	assert_ne(first, second, "a drone each")
	assert_true(_run("grid showcase target off").ok)
	assert_eq((drones.call() as Array).size(), 0, "both drones go back")


func test_each_gives_every_turret_its_pass_and_the_interceptor_a_salvo_of_missiles() -> void:
	if not await _start_main():
		return
	assert_true(_run("grid showcase view").ok)
	# Short passes and a short salvo, so the turns come round quickly.
	var spec: Dictionary = showcase.data["target"]
	var from: Array = spec["pass_from"]
	spec["pass_to"] = [float(from[0]) + 90.0, from[1], from[2]]
	spec["missiles"] = 3
	assert_true(_run("grid showcase target drone each").ok)
	var interceptor: TurretMount = showcase.mount("interceptor")
	var turns: Array[String] = []
	var drones_in_the_salvo: Array[int] = []
	var seen: Callable = func() -> bool:
		if turns.is_empty() or turns[-1] != showcase.turn:
			turns.append(showcase.turn)
		if showcase.turn == "interceptor" and showcase.missiles_launched > 0 and drones_in_the_salvo.is_empty():
			drones_in_the_salvo.append(_drones())
			assert_eq(showcase.out_count(), 1, "the interceptor alone is called out for its pass")
		return showcase.passes >= 4
	assert_true(await _until(seen, 3000), "the turns come round to the fourth turret")
	assert_eq(turns, ["small", "rapid", "interceptor", "heavy"] as Array[String], "every turret gets its pass, in the row's order")
	assert_eq(showcase.missiles_launched, 3, "the interceptor's pass is a salvo of missiles")
	assert_eq(drones_in_the_salvo, [0] as Array[int], "with no drone out")
	assert_gt(interceptor.shots, 0, "and it fires at them")
	assert_eq(interceptor.only_id, TurretMount.ONLY_NOTHING, "once the salvo is over it may shoot at nothing again")
	assert_string_contains(_run("grid showcase").text(), "target drone for each, pass 4, 3 missiles")
	# A drone for the interceptor alone is the same salvo.
	assert_true(_run("grid showcase target drone interceptor").ok)
	assert_true(await _until(func() -> bool: return showcase.missiles_launched >= 1, 600), "missiles for the interceptor's own pass")
	assert_eq(_drones(), 0)
	assert_true(_run("grid showcase target off").ok)


func test_a_target_for_all_brings_the_ship_and_a_salvo_so_all_four_turrets_fire() -> void:
	if not await _start_main():
		return
	assert_true(_run("grid showcase view").ok)
	assert_true(_run("grid showcase target drone all").ok)
	assert_eq(showcase.out_count(), 4, "every turret is called out")
	var together: Array[bool] = []
	var seen: Callable = func() -> bool:
		if together.is_empty() and showcase.missiles_launched > 0 and _drones() == 1:
			together.append(true)
		for m: TurretMount in showcase.mounts:
			if m.shots == 0:
				return false
		return true
	assert_true(await _until(seen, 2400), "the guns fire at the drone and the interceptor at the missiles: %s" % showcase.text())
	assert_eq(together, [true] as Array[bool], "the drone and the missiles are out in the same pass")
	assert_eq(showcase.passes, 1)
	assert_string_contains(_run("grid showcase").text(), "target drone for all, pass 1, ")
	assert_true(_run("grid showcase target off").ok)
	for m: TurretMount in showcase.mounts:
		assert_eq(m.only_id, TurretMount.ONLY_NOTHING, "%s: the target gone, it may shoot at nothing" % m.mount_name)


# How many practice drones are out.
func _drones() -> int:
	return main.services.ships.alive().filter(func(c: Combatant) -> bool: return c.display_name.begins_with("DRONE")).size()
