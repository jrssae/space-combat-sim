extends TestSteps
## AC10: the real main scene runs headless, spawns the scenario, and reacts to pilot input end to end.

var main: Main
var source: FakeInputSource


func before_each() -> void:
	get_tree().paused = false
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH  # the M1 assertions are about free flight
	add_child_autofree(main)
	await _ticks(2)


func after_each() -> void:
	get_tree().paused = false


func test_runs_180_physics_frames_and_spawns_the_scenario() -> void:
	await _ticks(180)
	assert_not_null(main.ship)
	assert_true(main.ship.is_inside_tree())
	assert_eq(main.buoys.size(), 5, "five nav buoys from free_flight.json")
	for buoy: NavBuoy in main.buoys:
		assert_eq(buoy.get_parent(), main.targets)
		assert_true(buoy.is_in_group(WorldFrame.SHIFTABLE_GROUP))
	assert_almost_eq(main.ship.linear_velocity.length(), 0.0, 1e-4, "no input, no motion")
	assert_eq(main.thrusters.glow_count(), main.ship.get_layout().nozzle_count() + main.ship.get_layout().rcs_nozzles.size())


func test_a_main_scene_starts_its_battle_at_sim_time_zero() -> void:
	# M4-T37: a scene loaded again in the same process (the `scenario` command) must not start at a later sim time, or its
	# gates and expiries round differently and the battle moves.
	main.free()
	SimClock.reset(500.0)
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	add_child_autofree(main)
	assert_lt(SimClock.now(), 0.001, "the scene reset the clock as it entered the tree")
	await _ticks(2)
	assert_lt(SimClock.now(), 0.1, "and the battle runs from zero")


func test_camera_toggle_flips_current_and_cockpit_interior() -> void:
	assert_eq(main.camera_rig.mode, CameraRig.Mode.CHASE, "Settings.camera_default is chase")
	assert_false(main.ship.is_cockpit_interior_visible())
	await _tap(InputAdapter.TOGGLE_CAMERA)
	assert_eq(main.camera_rig.mode, CameraRig.Mode.COCKPIT)
	assert_true(main.camera_rig.cockpit_camera.current)
	assert_true(main.ship.is_cockpit_interior_visible())
	await _tap(InputAdapter.TOGGLE_CAMERA)
	assert_eq(main.camera_rig.mode, CameraRig.Mode.CHASE)
	assert_true(main.camera_rig.chase_camera.current)
	assert_false(main.ship.is_cockpit_interior_visible())


func test_a_selected_buoy_is_on_the_snapshot() -> void:
	assert_true(main.ship.targeting.select_by_name("NAV ALPHA"))
	await _ticks(2)
	var snap: Dictionary = main.snapshot()
	assert_eq(snap["target_name"], "NAV ALPHA")
	assert_almost_eq(float(snap["target_range_m"]), 500.0, 5.0)


func test_a_tap_of_the_target_button_never_takes_a_buoy_and_a_hold_opens_the_target_menu() -> void:
	await _tap(InputAdapter.TARGET_NEXT)
	assert_eq(main.ship.targeting.selected_name(), "", "a tap picks enemies only (M5-T25): a buoy is not one")
	source.hold(InputAdapter.TARGET_NEXT)
	await _ticks(ceili(main.adapter.target_hold_s * Engine.physics_ticks_per_second) + 5)
	assert_true(main.target_menu.is_open(), "the hold opens the target menu")
	assert_true(get_tree().paused, "and pauses the game")
	source.release(InputAdapter.TARGET_NEXT)
	await _ticks(3)
	assert_true(main.target_menu.is_open(), "it stays open after the button is released")
	main.target_menu.close()
	assert_false(get_tree().paused)
	assert_eq(main.ship.targeting.selected_name(), "", "nothing was targeted on the way")


func test_the_mouse_and_inversion_settings_reach_the_adapter_at_once() -> void:
	Settings.set_value(&"mouse_sensitivity", 2.0)
	Settings.set_value(&"invert_look_y", true)
	assert_almost_eq(main.adapter.mouse_full_rate_px_s, InputAdapter.MOUSE_FULL_RATE_PX_S / 2.0, 1e-6, "twice as sensitive")
	assert_true(main.adapter.invert_look_y)
	assert_false(main.adapter.invert_y, "the ship's own switch is another setting")
	Settings.reset(&"mouse_sensitivity")
	Settings.reset(&"invert_look_y")
	assert_almost_eq(main.adapter.mouse_full_rate_px_s, InputAdapter.MOUSE_FULL_RATE_PX_S, 1e-6)


func test_triggers_fly_the_ship() -> void:
	source.hold(InputAdapter.MAIN_LEFT, 1.0)
	source.hold(InputAdapter.MAIN_RIGHT, 1.0)
	await _ticks(30)
	source.release_all()
	await _ticks(2)
	assert_lt(main.ship.body_velocity().z, -1.0, "both mains push the ship forward (-Z)")


func test_fire_spawns_projectiles() -> void:
	source.hold(InputAdapter.FIRE)
	await _ticks(20)
	source.release_all()
	assert_gt(main.projectiles.get_child_count(), 0)


func test_pause_toggles_and_freezes_the_world() -> void:
	await _tap(InputAdapter.PAUSE)
	assert_true(get_tree().paused)
	var t: float = SimClock.now()
	await _ticks(10)
	assert_eq(SimClock.now(), t, "sim time stops while paused")
	await _tap(InputAdapter.PAUSE)
	assert_false(get_tree().paused, "Main still reads input while paused, so Start unpauses")


func test_respawn_returns_to_start_at_rest() -> void:
	main.ship.linear_velocity = Vector3(0.0, 0.0, -50.0)
	await _ticks(30)
	await _tap(InputAdapter.RESET_SHIP)
	await _ticks(2)
	assert_almost_eq(main.ship.linear_velocity.length(), 0.0, 1e-3)
	assert_almost_eq(main.ship.position.length(), 0.0, 0.5)


func test_overlay_toggle_and_snapshot() -> void:
	assert_false(main.overlay.visible, "off at start")
	await _tap(InputAdapter.TOGGLE_OVERLAY)
	assert_true(bool(Settings.get_value(&"show_overlay")))
	assert_true(main.overlay.visible, "F3 shows it")
	await _tap(InputAdapter.TOGGLE_OVERLAY)
	assert_false(main.overlay.visible)
	var snap: Dictionary = main.snapshot()
	for key: String in ["speed_mps", "assist_on", "camera_mode", "weapon_mode", "renderer", "universe_position"]:
		assert_true(snap.has(key), key)
	assert_eq(snap["renderer"], "headless")


func test_the_overlay_text_refreshes_ten_times_a_second() -> void:
	Settings.set_value(&"show_overlay", true)
	main.update_overlay(1.0)  # due at once
	var before: int = main.overlay_refreshes
	for i: int in 10:
		main.update_overlay(0.03)
	assert_between(main.overlay_refreshes - before, 2, 3, "0.3 s of frames: every 0.1 s, not every frame (M4-T36)")
	main.ship.linear_velocity = Vector3(0.0, 0.0, -77.0)
	main.update_overlay(Main.OVERLAY_INTERVAL_S)
	assert_string_contains(main.overlay.get_text(), "77", "a tenth of a second later it shows the new speed")
	Settings.set_value(&"show_overlay", false)


func test_a_very_large_window_renders_its_3d_at_full_resolution() -> void:
	var root: Window = get_tree().root
	var size_backup: Vector2i = root.size
	var scale_backup: float = root.scaling_3d_scale
	root.scaling_3d_scale = 1.0
	root.size = Vector2i(6144, 3456)
	await get_tree().process_frame
	assert_eq(root.scaling_3d_scale, 1.0, "no splat-era tile cap on the 3D (M4-T36)")
	root.size = size_backup
	root.scaling_3d_scale = scale_backup


func test_console_commands() -> void:
	DebugConsole.registry.execute("pause on")
	assert_true(get_tree().paused)
	DebugConsole.registry.execute("pause off")
	assert_false(get_tree().paused)
	main.ship.linear_velocity = Vector3(5.0, 0.0, 0.0)
	DebugConsole.registry.execute("respawn")
	await _ticks(2)
	assert_almost_eq(main.ship.linear_velocity.length(), 0.0, 1e-3)


# Physics ticks that keep counting while the tree is paused.
func _tap(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


func test_rebase_keeps_flying() -> void:
	main.ship.linear_velocity = Vector3(0.0, 0.0, -30.0)
	await _ticks(10)
	var before: UniversePos = main.world.to_universe(main.ship.position)
	DebugConsole.registry.execute("rebase 5000 0 0")
	await _ticks(1)
	var after: UniversePos = main.world.to_universe(main.ship.position)
	assert_almost_eq(after.distance_to(before), 30.0 / 60.0, 0.05, "one tick of motion, no jump in universe space")
	assert_almost_eq(main.ship.linear_velocity.z, -30.0, 1e-3)
