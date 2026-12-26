extends TestSteps
## The mining transport's pilot opens and shuts its hold from the comms menu, by the pad's button and by the number key alike: it opens
## once the ship lies still, the HUD says what it waits for and that the ship cannot fly, and it shuts by the same press.

const SPEED_UP: float = 8.0

var main: Main = null
var source: FakeInputSource = null
var cap: CapitalShip = null


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = &"ea_mining_transport"
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true
	cap = (main.ship as FlownCapital).capital


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false
	Factions.reset()


func _fly(seconds: float, done: Callable) -> bool:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not bool(done.call()):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	return bool(done.call())


# Opens the menu and picks its one entry with `pick`; returns what the HUD answers.
func _press_hold(pick: StringName) -> String:
	for action: StringName in [InputAdapter.COMMS_MENU, pick]:
		source.hold(action)
		await _ticks(2)
		source.release(action)
		await _ticks(2)
	return main._build_hud_input().ack_line


func _row() -> String:
	await _ticks(20)  # the rows are read again five times a second
	for row: Dictionary in main.own_ship.hud_rows():
		if row["label"] == "HOLD":
			return row["state"]
	return ""


func test_the_pad_and_the_keys_open_and_shut_it() -> void:
	assert_eq(await _row(), "", "shut, it needs no row")
	for pick: StringName in [InputAdapter.RADIAL_SELECT, InputAdapter.RADIAL_ENTRIES[0]]:
		assert_eq(await _press_hold(pick), "HOLD: OPENING", str(pick))
		assert_true(await _fly(90.0, func() -> bool: return cap.poses.is_settled() and not cap.poses.is_shut()), "open")
		assert_eq(await _row(), "OPEN   CANNOT FLY")
		assert_eq(await _press_hold(pick), "HOLD: CLOSING")
		assert_string_starts_with(await _row(), "CLOSING")
		assert_true(await _fly(90.0, func() -> bool: return not cap.stands_open()), "shut")
		assert_eq(await _row(), "")


func test_under_way_it_waits_until_the_ship_lies_still() -> void:
	cap.linear_velocity = main.world.rest_velocity() - cap.global_basis.z * 50.0
	main.ship.assist_on = false
	await _ticks(2)
	assert_eq(await _press_hold(InputAdapter.RADIAL_SELECT), "HOLD: OPENS WHEN IT CAN, STOP THE SHIP")
	assert_eq(await _row(), "WAITS   STOP THE SHIP")
	assert_true(cap.poses.is_shut())
	cap.linear_velocity = main.world.rest_velocity()
	assert_true(await _fly(5.0, func() -> bool: return not cap.poses.is_shut()), "it opens by itself then")
	assert_string_starts_with(await _row(), "OPENING")


func test_the_console_does_the_same_and_only_for_a_hull_with_a_hold() -> void:
	assert_true(_exec("shipcmd hold open").ok)
	assert_true(cap.poses.is_ordered_open())
	assert_string_contains(str(DebugConsole.registry.read("own_ship.hold")["value"]), "ordered open")
	assert_true(_exec("shipcmd hold close").ok)
	assert_false(cap.poses.is_ordered_open())
	assert_false(_exec("shipcmd hold ajar").ok)
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await _ticks(3)
	assert_false(_exec("shipcmd hold open").ok)
	assert_eq(main._build_hud_input().ack_line, "HOLD: THIS SHIP HAS NONE TO OPEN")
	assert_eq(str(DebugConsole.registry.read("own_ship.hold")["value"]), "none")
