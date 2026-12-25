extends GutTest
## A liner that loses its power with the player's shuttle in its bay, in the real main scene: one still flying in turns back out
## through the open door untouched, and one at rest behind the shut door gets out again.

const SCENARIO: String = "res://data/scenarios/liner_dock.json"
const SPEED_UP: float = 4.0

var main: Main
var liner: CapitalShip
var _engine: Array = []


func before_each() -> void:
	get_tree().paused = false
	_engine = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO
	main.scenario_seed = 5
	add_child_autofree(main)
	await wait_physics_frames(3)
	liner = main.scenario_capitals[0] as CapitalShip if not main.scenario_capitals.is_empty() else null
	assert_not_null(liner, "the scene's liner is generated (scripts/gen_assets.sh)")
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)


func after_each() -> void:
	Engine.physics_ticks_per_second = _engine[0]
	Engine.time_scale = _engine[1]
	Engine.max_physics_steps_per_frame = _engine[2]


func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _free() -> bool:
	return not main.controls_locked()


func test_a_shuttle_flying_into_the_bay_as_the_power_goes_turns_back_out_untouched(left_m: float = use_parameters([100.0, 60.0])) -> void:
	if liner == null:
		return
	var dock: ShipDock = liner.dock
	var deaths: Array[int] = [0]
	main.combatant.damageable.destroyed.connect(func(_info: HitInfo) -> void: deaths[0] += 1)
	assert_eq(main.ship_docks.start_player(dock, "bay"), "")
	assert_true(await _until(func() -> bool: return dock.distance_left(main.ship) < left_m, 300.0), "on its way through the mouth")
	assert_true(liner.scuttle())
	assert_true(await _until(_free, 90.0), "the pilot has it again: %s" % [dock.describe_visits()])
	await _until(func() -> bool: return false, 5.0)
	assert_eq([deaths[0], main.combatant.damageable.hull.fraction()], [0, 1.0], "it met no wall")
	assert_gt(main.ship.global_position.distance_to(liner.global_position), 200.0, "clear of the bay")


func test_a_shuttle_at_rest_in_a_bay_with_no_power_gets_out_again() -> void:
	if liner == null:
		return
	var dock: ShipDock = liner.dock
	assert_eq(main.ship_docks.start_player(dock, "bay"), "")
	assert_true(await _until(func() -> bool: return dock.docked_count() == 1, 300.0), "in its berth: %s" % [dock.describe_visits()])
	assert_true(await _until(func() -> bool: return not liner.bay_door_open("shuttle"), 5.0))
	await _until(func() -> bool: return false, 20.0)
	assert_true(liner.scuttle())
	await _until(func() -> bool: return false, 10.0)
	assert_eq(main.ship_docks.undock_player(), "")
	assert_true(await _until(_free, 60.0), "the controls come back: %s" % [dock.describe_visits()])
	await _until(func() -> bool: return false, 5.0)
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "without a scratch")
	assert_gt(main.ship.global_position.distance_to(liner.global_position), 200.0, "clear of the bay")
	assert_false(dock.is_busy())
