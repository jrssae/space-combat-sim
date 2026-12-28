extends TestSteps
## The mouse wheel walks the camera's places on the real main scene: the cockpit, then the chase camera nearer, normal and
## farther, both ways, on a fighter and on a capital ship (which has no cockpit). The place is kept for the next flight. It picks
## no target, and does nothing in a menu or a filmed shot.

const OMEGA: StringName = &"ea_omega"
const KEPT: Array[StringName] = [&"camera_default", &"chase_distance"]
const COCKPIT: StringName = &"cockpit"

var main: Main = null
var source: FakeInputSource
var _backup: Dictionary = {}


func before_each() -> void:
	get_tree().paused = false
	for key: StringName in KEPT:
		_backup[key] = Settings.get_value(key)
	Settings.set_value(&"camera_default", &"chase")
	Settings.set_value(&"chase_distance", &"normal")


func after_each() -> void:
	get_tree().paused = false
	for key: StringName in KEPT:
		Settings.set_value(key, _backup[key])


func _main(ship: StringName = ShipCatalog.PLAYER_TYPE) -> void:
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)


# `notches` in one tick: + toward the player (out), - away (in).
func _roll(notches: int) -> void:
	source.push_wheel(notches)
	await _ticks(2)


# Where the camera is: the cockpit, or the chase camera's distance setting.
func _place() -> StringName:
	if main.camera_rig.mode == CameraRig.Mode.COCKPIT:
		return COCKPIT
	return StringName(str(Settings.get_value(&"chase_distance")))


# The chase camera stands `share` times `normal` out once its glide is over.
func _assert_stands(normal: Vector3, share: float, why: String) -> void:
	await _ticks(ceili(CameraPlaces.GLIDE_S * Engine.physics_ticks_per_second) + 6)
	assert_almost_eq(main.camera_rig.chase_config.offset_local, normal * share, Vector3.ONE * 0.001 * normal.length(), why)
	var at: Vector3 = main.ship.flown_body().get_global_transform_interpolated().affine_inverse() * main.camera_rig.chase_camera.global_position
	assert_almost_eq(at, normal * share, Vector3.ONE * 0.02 * normal.length(), why + ": the camera itself")


func test_the_wheel_walks_a_fighter_through_every_place_both_ways() -> void:
	await _main()
	var normal: Vector3 = main.camera_rig.chase_config.offset_local
	var walk: Array = [[1, &"farther"], [1, &"farther"], [-1, &"normal"], [-1, &"nearer"], [-1, COCKPIT], [-1, COCKPIT],
			[1, &"nearer"], [1, &"normal"], [1, &"farther"]]
	for i: int in walk.size():
		await _roll(walk[i][0])
		var want: StringName = walk[i][1]
		var why: String = "notch %d (%+d) to %s" % [i, walk[i][0], want]
		assert_eq(_place(), want, why)
		assert_eq(main.ship.is_cockpit_interior_visible(), want == COCKPIT, why + ": the interior")
		if want != COCKPIT:
			assert_true(main.camera_rig.chase_camera.current, why + ": seen from the chase camera")
			await _assert_stands(normal, CameraRig.CHASE_DISTANCES[want], why)
	assert_eq(main.ship.targeting.selected_name(), "", "the wheel picks no target")


func test_several_notches_in_one_tick_count_one_by_one_and_stop_at_the_ends() -> void:
	await _main()
	await _roll(-2)
	assert_eq(_place(), COCKPIT, "two in from normal")
	await _roll(3)
	assert_eq(_place(), &"farther", "three out of the cockpit")
	await _roll(-2)
	assert_eq(_place(), &"nearer", "two in")
	await _roll(9)
	assert_eq(_place(), &"farther", "past the farthest")
	await _roll(-9)
	assert_eq(_place(), COCKPIT, "past the cockpit")


func test_on_a_capital_the_wheel_stops_at_the_nearest_chase_camera() -> void:
	Settings.set_value(&"camera_default", &"cockpit")  # a fighter pilot's choice, which the capital must not forget
	await _main(OMEGA)
	assert_eq(_place(), &"normal", "third person only")
	var normal: Vector3 = main.camera_rig.chase_config.offset_local
	var walk: Array = [[-1, &"nearer"], [-1, &"nearer"], [1, &"normal"], [1, &"farther"], [1, &"farther"], [-1, &"normal"],
			[-5, &"nearer"], [9, &"farther"]]
	for i: int in walk.size():
		await _roll(walk[i][0])
		var want: StringName = walk[i][1]
		var why: String = "notch %d (%+d) to %s" % [i, walk[i][0], want]
		assert_eq(_place(), want, why)
		await _assert_stands(normal, CameraRig.CHASE_DISTANCES[want], why)
	assert_eq(Settings.get_value(&"camera_default"), &"cockpit", "the fighter's view is left as the player chose it")
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(2)
	assert_eq(_place(), COCKPIT, "and a fighter has it back")


func test_the_place_is_there_on_the_next_flight() -> void:
	await _main()
	await _roll(-2)
	assert_eq(_place(), COCKPIT)
	main.free()
	await _main()
	assert_eq(_place(), COCKPIT, "the cockpit again")
	await _roll(3)
	assert_eq(_place(), &"farther", "three out")
	await _ticks(ceili(CameraPlaces.GLIDE_S * Engine.physics_ticks_per_second) + 6)
	var farther: Vector3 = main.camera_rig.chase_config.offset_local
	main.free()
	await _main()
	assert_eq(_place(), &"farther", "the farthest chase camera again")
	assert_almost_eq(main.camera_rig.chase_config.offset_local, farther, Vector3.ONE * 0.001 * farther.length(), "as far out")


func test_the_key_still_switches_and_the_wheel_goes_on_from_there() -> void:
	await _main()
	await _roll(1)
	source.hold(InputAdapter.TOGGLE_CAMERA)
	await _ticks(1)
	source.release(InputAdapter.TOGGLE_CAMERA)
	await _ticks(1)
	assert_eq(_place(), COCKPIT, "G or Y from the chase camera")
	await _roll(1)
	assert_eq(_place(), &"nearer", "one out of the cockpit")


# How far the chase camera is from the ship, m.
func _range() -> float:
	return (main.camera_rig.chase_camera.global_position - main.ship.get_global_transform_interpolated().origin).length()


# The glide is stepped by hand, with no frame in between, so every step is the test's own.
func test_the_wheel_glides_the_chase_camera_to_its_next_place_with_no_cut() -> void:
	await _main()
	var rig: CameraRig = main.camera_rig
	rig.update_chase(1.0 / 60.0)
	var normal: float = _range()
	var farther: float = normal * CameraRig.CHASE_DISTANCES[&"farther"]
	watch_signals(rig)
	CameraPlaces.step(rig, 1)
	assert_eq(Settings.get_value(&"chase_distance"), &"farther", "the setting of the place")
	var last: float = _range()
	assert_almost_eq(last, normal, 0.01, "it has not jumped")
	for i: int in ceili(CameraPlaces.GLIDE_S * 60.0):
		rig.update_chase(1.0 / 60.0)
		var now: float = _range()
		assert_gt(now, last, "frame %d: on its way out" % i)
		assert_lt(now - last, (farther - normal) * 0.15, "frame %d: by a small step" % i)
		last = now
	assert_almost_eq(last, farther, 0.01, "there after %.1f s" % CameraPlaces.GLIDE_S)
	# A second notch on the way takes over from where the camera is.
	CameraPlaces.step(rig, -1)
	rig.update_chase(0.1)
	var midway: float = _range()
	CameraPlaces.step(rig, -1)
	rig.update_chase(0.0)
	assert_almost_eq(_range(), midway, 0.01, "no jump back")
	rig.update_chase(1.0)
	assert_almost_eq(_range(), normal * CameraRig.CHASE_DISTANCES[&"nearer"], 0.01, "at the nearest")
	assert_signal_not_emitted(rig, "view_cut")


func test_out_of_the_cockpit_the_chase_camera_is_already_at_its_place() -> void:
	Settings.set_value(&"camera_default", &"cockpit")
	Settings.set_value(&"chase_distance", &"farther")
	await _main()
	var rig: CameraRig = main.camera_rig
	var nearer: float = rig.chase_config.offset_local.length() * CameraRig.CHASE_DISTANCES[&"nearer"] \
			/ CameraRig.CHASE_DISTANCES[&"farther"]
	CameraPlaces.step(rig, 1)
	assert_eq(_place(), &"nearer", "one notch out of the cockpit is the nearest")
	assert_almost_eq(_range(), nearer, 0.01, "with no glide from where it was")


func test_the_wheel_leaves_the_camera_alone_behind_a_menu() -> void:
	await _main()
	assert_eq(main.target_menu.open(), "", "the target menu opens")
	await _ticks(2)
	await _roll(-2)
	assert_eq(_place(), &"normal", "the target menu's wheel steps its list")
	main.target_menu.close()
	await _ticks(2)
	main.pause_menu.on_pause_action()
	await _ticks(2)
	assert_true(main.pause_menu.is_open())
	await _roll(-2)
	assert_eq(_place(), &"normal", "nor behind the pause menu")


func test_the_wheel_does_nothing_in_a_filmed_shot() -> void:
	await _main()
	var key := func(t: float) -> Dictionary:
		return {"t": t, "position": {"origin": [0.0, 50.0, 0.0]}, "look_at": {"origin": [500.0, -40.0, 200.0]}}
	var made: Dictionary = CinematicShot.from_dict(&"wheel_test", {"keys": [key.call(0.0), key.call(30.0)]})
	assert_true(bool(made["ok"]), "the shot parses: %s" % made.get("error", ""))
	main.camera_rig.play_shot(made["shot"] as CinematicShot, func(_actor: String) -> Variant: return null,
			func(offset: PackedFloat64Array) -> Vector3: return Vector3(offset[0], offset[1], offset[2]))
	await _roll(-2)
	await _roll(3)
	assert_true(main.camera_rig.is_playing_shot(), "the wheel skips nothing")
	assert_eq(Settings.get_value(&"chase_distance"), &"normal")
	assert_eq(Settings.get_value(&"camera_default"), &"chase")
	main.camera_rig.stop_shot()
	await _ticks(2)
	assert_eq(_place(), &"normal", "the view it left")


func test_a_notch_takes_the_view_back_from_a_moving_hold() -> void:
	var pc := PilotCommand.new()
	assert_false(HoldView._wants_view(pc), "nothing touched")
	pc.ui.camera_steps = -1
	assert_true(HoldView._wants_view(pc))
