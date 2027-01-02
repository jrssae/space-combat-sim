class_name FighterSupportCase
extends TestSteps
## What the tests of Babylon 5's fighter support share: free flight off the station in a ship of one type, a wing called to it, and an
## enemy near it. Time runs fast while a wing is on its way.

const SPEED_UP: float = 8.0
const WING: String = "beta"

var main: Main = null
var support: FighterSupport = null
var _saved: Dictionary = {}
var _engine: Array = []


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	for key: StringName in [FreeFlightShips.SETTING, FreeFlightLivery.SETTING]:
		_saved[key] = Settings.get_value(key)
	Settings.set_value(FreeFlightShips.SETTING, "starfury_aurora")
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]
	get_tree().paused = false
	DebugConsole.flags.invulnerable = false
	for key: StringName in _saved:
		Settings.set_value(key, _saved[key])


# Free flight in a `type`, `off_m` ahead of the station's bow and clear of its lanes.
func _start(type: StringName, off_m: float = 16000.0) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 24
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return false
	DebugConsole.flags.invulnerable = true
	support = main.station_commands.fighters
	var s: Station = main.far_props.station
	main.ship.reset_to(Transform3D(s.global_basis, s.global_transform * Vector3(3000.0, 1500.0, -off_m)))
	await _ticks(3)
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(int(_engine[2]), roundi(SPEED_UP))
	return true


func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await _ticks(6)
	return bool(done.call())


func _call_wing(wing: String = WING) -> bool:
	return bool(main.station_commands.run(&"fighters", wing)["ok"])


func _row(wing: String = WING) -> String:
	for row: Dictionary in main._build_hud_input().ship_rows:
		if row["label"] == wing.to_upper() + " WING":
			return String(row["state"]).trim_prefix(Station.DISPLAY_NAME.to_upper() + ": ")
	return ""


func _flying(wing: String = WING) -> Array[Combatant]:
	return support._flying(wing)


func _farthest_m() -> float:
	return _flying().reduce(func(most: float, c: Combatant) -> float: return maxf(most, support._off_hull(c.ship.global_position)), 0.0)


# The wing is called and all of it reaches the ship.
func _bring() -> bool:
	assert_true(_call_wing(), main.station_commands.last_line)
	assert_eq(main.station_commands.last_line, "Beta Wing, cleared to launch. Cover the caller.")
	var there: bool = await _until(func() -> bool: return _row() == "COVERING YOU" and _farthest_m() < 2500.0, 240.0)
	assert_true(there, "the wing is with the player: %s, farthest %.0f m" % [_row(), _farthest_m()])
	assert_eq(_flying().size(), LaunchDirector.WING_SIZE)
	return there


# A raider `off_m` from the ship.
func _enemy(off_m: float) -> Combatant:
	var at: UniversePos = main.world.to_universe(main.ship.flown_body().global_position + main.ship.global_basis * Vector3(0.0, 0.0, -off_m))
	var made: Dictionary = BrainFactory.from_behaviour(EncounterPlacer.RAIDER_AI.duplicate(), at, 5)
	return main.ships.acquire("RAIDER 1", at, Basis.IDENTITY, main.world.rest_velocity(), made["brain"], ShipPool.DEFAULT_TYPE)


# All of the wing turns for home to dock for good; with `docks` it is watched until every one is in.
func _goes_home(docks: bool = false) -> void:
	assert_false(support.is_with(WING))
	assert_true(await _until(func() -> bool: return _flying().is_empty(), 60.0), "all have turned for home")
	assert_true(await _until(func() -> bool: return _row().begins_with("RECALLED "), 1.0), _row())
	for c: Combatant in main.ships.alive(ShipPool.ALLY_TYPE):
		if c.display_name.begins_with("BETA"):
			assert_true(main.docking.is_returning(c), c.display_name)
	if docks:
		await _all_dock(LaunchDirector.WING_SIZE, 300.0)


# `count` of the wing are home within `limit_s`, and no more of them on their way.
func _all_dock(count: int, limit_s: float) -> void:
	var most: Array[int] = [0]
	assert_true(await _until(func() -> bool:
		var home: Vector2i = main.launches.wings.state(WING)["recalled"]
		most[0] = maxi(most[0], home.x)
		return home.x == count and home.y == count, limit_s), "%d of %d dock" % [most[0], count])


# An enemy comes, the wing fights it, and goes home 20 s after it is gone.
func _check_fight_and_leave() -> void:
	if not await _bring():
		return
	await _until(func() -> bool: return false, support.clear_s + 5.0)
	assert_true(support.is_with(WING), "with no enemy met it stays")
	var raider: Combatant = _enemy(1800.0)
	var hull: float = raider.damageable.hull.fraction()
	assert_true(await _until(func() -> bool: return _row() == "ENGAGING", 5.0), _row())
	assert_true(await _until(func() -> bool: return not WingDirector.is_in_play(raider) or raider.damageable.hull.fraction() < hull, 90.0),
			"the wing shoots at it: the player has not fired")
	if WingDirector.is_in_play(raider):
		main.ships.release(raider)
	var gone_s: float = SimClock.now()
	await _until(func() -> bool: return false, support.clear_s - 3.0)
	assert_true(support.is_with(WING), "not before its time")
	assert_true(await _until(func() -> bool: return not support.is_with(WING), 8.0))
	assert_between(SimClock.now() - gone_s, support.clear_s - 1.0, support.clear_s + 3.0)
	assert_eq(main.station_commands.last_line, "The area is clear. Beta Wing, return to Babylon 5.")
	await _goes_home(true)


func _check_sent_home() -> void:
	if not await _bring():
		return
	assert_true(_call_wing(), "the same order again")
	assert_eq(main.station_commands.last_line, "Beta Wing, break off and return to Babylon 5.")
	await _goes_home()
