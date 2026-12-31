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


func test_the_fire_button_does_the_same() -> void:
	var button: String = main.services.control_name(InputAdapter.FIRE)
	cap.linear_velocity = main.world.rest_velocity()
	await _ticks(2)
	assert_eq(main._build_hud_input().prompt_line, "%s: OPEN THE HOLD" % button)
	await _press_fire()
	assert_true(cap.poses.is_ordered_open())
	assert_eq(main._build_hud_input().ack_line, "HOLD: OPENING")
	source.hold(InputAdapter.FIRE)
	await _ticks(30)
	assert_false(cap.poses.is_ordered_open(), "one press, one order, however long it is held")
	source.release(InputAdapter.FIRE)
	await _ticks(2)
	assert_eq(main._build_hud_input().ack_line, "HOLD: CLOSING")
	await _press_fire()
	assert_true(await _fly(90.0, func() -> bool: return cap.poses.is_settled() and not cap.poses.is_shut()), "open")
	assert_eq(main._build_hud_input().prompt_line, "%s: SHUT THE HOLD" % button)
	await _press_fire()
	assert_true(await _fly(90.0, func() -> bool: return not cap.stands_open()), "shut")


func test_a_mission_reads_the_hold() -> void:
	var stage := MissionStage.new()
	stage.setup(main.services, null)
	var api := MissionApi.new()
	api.stage = stage
	var ship_name: String = "player"
	var room: Dictionary = api.hold_of(ship_name)
	assert_eq([room["open"], room["ordered"], room["radius_m"]], [0.0, false, 90.0])
	var ahead: Vector3 = cap.global_transform.affine_inverse() * main.world.universe_to_local(room["at"])
	assert_almost_eq(ahead, Vector3(0.0, -2.24, -112.8), Vector3.ONE * 0.5)
	cap.linear_velocity = main.world.rest_velocity()
	await _ticks(2)
	await _press_fire()
	assert_true(await _fly(90.0, func() -> bool: return cap.poses.is_settled() and not cap.poses.is_shut()), "open")
	room = api.hold_of(ship_name)
	assert_eq([room["open"], room["ordered"]], [1.0, true])
	for hull: Damageable in [cap.damageable, cap.rotors[0].hull]:
		var middle: Vector3 = hull.body().global_transform.affine_inverse() * main.world.universe_to_local(room["at"])
		for shape: HitShape in hull.shapes:
			assert_gt(shape.nearest_point(middle).distance_to(middle), float(room["radius_m"]) - 1.0, shape.shape_name)
	assert_eq(api.hold_of("NOBODY"), {})
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await _ticks(3)
	assert_eq(api.hold_of(ship_name), {})
	stage.teardown()


func test_fire_is_the_guns_in_any_other_capital() -> void:
	assert_eq(main.ship_swap.swap_to(&"ea_omega"), "")
	await _ticks(3)
	await _press_fire()
	assert_false(main._build_hud_input().ack_line.contains("HOLD"))
	assert_eq(main.own_ship.hold_prompt(), "")


func _press_fire() -> void:
	source.hold(InputAdapter.FIRE)
	await _ticks(2)
	source.release(InputAdapter.FIRE)
	await _ticks(2)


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


# Where the drawn camera stands round the ship: 0 behind it, 90 at its side, degrees.
func _camera_bearing() -> float:
	var at: Vector3 = main.ship.flown_body().global_transform.affine_inverse() * main.camera_rig.chase_camera.global_position
	return rad_to_deg(atan2(at.x, at.z))


func test_the_camera_shows_the_hold_only_while_it_moves() -> void:
	assert_almost_eq(_camera_bearing(), 0.0, 1.0)
	await _press_fire()
	await _fly(6.0, func() -> bool: return false)
	assert_almost_eq(absf(_camera_bearing()), 90.0, 2.0, "at the ship's side")
	assert_true(await _fly(90.0, func() -> bool: return cap.poses.is_settled()))
	await _fly(5.0, func() -> bool: return false)
	assert_almost_eq(_camera_bearing(), 0.0, 1.0, "behind it again, the hold open")
	await _press_fire()
	await _fly(6.0, func() -> bool: return false)
	assert_almost_eq(absf(_camera_bearing()), 90.0, 2.0, "and so while it shuts")


func test_the_swing_has_no_jump() -> void:
	await _press_fire()
	var last: float = _camera_bearing()
	var widest: float = 0.0
	var began_s: float = SimClock.now()
	while SimClock.now() - began_s < CameraAside.OUT_S + 1.0:  # by the clock: how many frames that takes is the machine's
		await get_tree().process_frame
		widest = maxf(widest, absf(wrapf(_camera_bearing() - last, -180.0, 180.0)))
		last = _camera_bearing()
	assert_gt(absf(last), 80.0)
	assert_lt(widest, 8.0, "degrees between two frames")


func test_the_pilot_who_steers_or_looks_round_has_the_view_back() -> void:
	for take: StringName in [InputAdapter.YAW_RIGHT, InputAdapter.CAMERA_LOOK, InputAdapter.TOGGLE_CAMERA]:
		await _press_fire()
		await _fly(5.0, func() -> bool: return false)
		assert_almost_eq(absf(_camera_bearing()), 90.0, 2.0)
		source.hold(take)
		await _ticks(5)
		source.release(take)
		await _fly(2.5, func() -> bool: return false)
		assert_almost_eq(_camera_bearing(), 0.0, 3.0, "behind the ship at once: %s" % take)
		assert_false(cap.poses.is_settled(), "though the hold still moves")
		assert_true(await _fly(90.0, func() -> bool: return cap.poses.is_settled()))
