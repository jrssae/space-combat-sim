extends TestSteps
## The autopilot's notice in the real main scene: `AUTOPILOT ENGAGED` with the seconds left on every way out that holds the controls
## (a Cobra bay's rack, the docking bay, a squadron's launch ahead of the player, a ship's collar), and the count is true: at every
## moment it says when the controls really come back, to a second. Then `YOU HAVE CONTROL`, and nothing. All of it only while the
## player looks through the cockpit or the chase camera: a filmed shot shows none of it.

const SPEED_UP: float = 8.0
## A shot may start or end this many ticks before the notice follows (it draws itself out of a shot at once).
const LATE_TICKS: int = 2
## How far the count may be off, s.
const TRUE_WITHIN_S: float = 1.0
const SQUADRON: String = "res://tests/fixtures/flights/station_flight.json"
const LINER: String = "res://tests/fixtures/docking/liner_empty_bay.json"

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	(main.input_source as FakeInputSource).release_all()
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	ContactScan.invalidate()


func _start(scenario: String, ship: StringName = &"") -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = scenario
	main.waves_auto_start = false
	main.raider_pool_size = 0
	main.scenario_seed = 5
	if ship != &"":
		main.player_ship = ship
		main.start_by_hull = true
	add_child_autofree(main)
	await _ticks(2)


func _notice() -> AutopilotNotice:
	return main.services.autopilot_notice


func _until(done: Callable, limit_s: float) -> bool:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s and not bool(done.call()):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	return bool(done.call())


func _filmed() -> bool:
	return main.services.camera_rig.get_mode() == CameraRig.Mode.CINEMATIC


# A shot from beside the player's ship, `length_s` long.
func _play(length_s: float) -> void:
	var key: Dictionary = {"position": {"actor": "ship", "offset": [40.0, 10.0, 0.0]}, "look_at": {"actor": "ship"}}
	var made: Dictionary = CinematicShot.from_dict(&"notice_test", {"keys": [key.merged({"t": 0.0}), key.merged({"t": length_s})]})
	assert_true(made["ok"], str(made.get("error", "")))
	main.services.camera_rig.play_shot(made["shot"], func(_actor: String) -> Transform3D: return main.ship.global_transform,
			func(_offset: PackedFloat64Array) -> Vector3: return Vector3.ZERO)


# Follows the notice from now until the controls are back: the count was there within `known_s` and was true from then on, and the notice
# on screen exactly while no shot was.
func _check_the_way_out(what: String, known_s: float, limit_s: float) -> void:
	var notice: AutopilotNotice = _notice()
	var said: Array[Vector2] = []  # when, and the moment the controls were then said to come back
	var texts: Dictionary = {}
	var began: float = SimClock.now()
	var seen: Dictionary = {"filmed": 0, "in_shot": 0, "own_view": 0, "missing": 0, "same_for": 0, "was": _filmed()}
	assert_true(notice.flies(), "%s: the autopilot has the ship" % what)
	assert_true(await _until(func() -> bool:
		if notice.flies():
			var filmed: bool = _filmed()
			seen["same_for"] = seen["same_for"] + 1 if filmed == seen["was"] else 0
			seen["was"] = filmed
			seen["filmed" if filmed else "own_view"] += 1
			if seen["same_for"] > LATE_TICKS and filmed == not notice.text.is_empty():
				seen["in_shot" if filmed else "missing"] += 1
			if not notice.text.is_empty():
				texts[notice.text.get_slice(":", 0)] = true
			if is_finite(notice.left_s):
				said.append(Vector2(SimClock.now() - began, SimClock.now() - began + notice.left_s))
		return not notice.flies() and not main.controls_locked(), limit_s), "%s: the controls come back" % what)
	var ended: float = SimClock.now() - began
	gut.p("%s: %d ticks filmed, %d in the pilot's own view" % [what, seen["filmed"], seen["own_view"]])
	assert_eq([seen["in_shot"], seen["missing"]], [0, 0], "%s: never in a shot, always in the pilot's own view" % what)
	assert_eq(texts.keys(), [AutopilotNotice.ENGAGED] if seen["own_view"] > LATE_TICKS else [], "%s: what it said" % what)
	assert_false(said.is_empty(), "%s: it counts down" % what)
	if said.is_empty():
		return
	assert_lt(said[0].x, known_s, "%s: the count is there from the start" % what)
	var worst: float = 0.0
	for entry: Vector2 in said:
		worst = maxf(worst, absf(entry.y - ended))
	gut.p("%s: held %.1f s, counted from %.1f s, off by at most %.2f s" % [what, ended, said[0].x, worst])
	assert_lt(worst, TRUE_WITHIN_S, "%s: the count is true (said first %.1f s, was %.1f s)" % [what, said[0].y, ended])
	assert_true(await _until(func() -> bool: return not _filmed(), 10.0), "%s: the pilot's own view is back" % what)
	await _ticks(2)
	assert_eq(notice.text, AutopilotNotice.RELEASED, "%s: and says when it is over" % what)
	assert_true(await _until(func() -> bool: return notice.text.is_empty(), AutopilotNotice.RELEASED_S + 1.0), "%s: for a moment" % what)


func test_a_launch_from_a_cobra_bay_counts_down_to_the_controls() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"starfury_aurora")
	if main.launches.player_launch().is_empty():
		pending("the station's assets are not generated")
		return
	await _check_the_way_out("the Cobra bay", 0.5, 90.0)


func test_a_skipped_launch_gives_the_controls_at_once() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"starfury_aurora")
	if main.launches.player_launch().is_empty():
		pending("the station's assets are not generated")
		return
	await _ticks(30)
	assert_true(_filmed() and _notice().flies(), "the launch is filmed")
	assert_eq(_notice().text, "", "and says nothing meanwhile")
	assert_true(is_finite(_notice().left_s), "but knows the time")
	main.launches.skip()
	await _until(func() -> bool: return not main.controls_locked(), 5.0)
	var t0: float = SimClock.now()
	assert_true(await _until(func() -> bool: return not _filmed(), 5.0), "the pilot's own view is back")
	gut.p("the shot ends %.2f s after the controls are back" % (SimClock.now() - t0))
	await _ticks(3)
	assert_eq(_notice().text, AutopilotNotice.RELEASED)


func test_the_way_out_of_the_docking_bay_counts_down_to_the_controls() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"ea_shuttle")
	if main.far_props.station == null or not DockingBayFit.bay().valid:
		pending("the station's assets are not generated")
		return
	await _check_the_way_out("the docking bay", 1.0, 120.0)


func test_a_squadron_launching_ahead_is_in_the_players_count() -> void:
	await _start(SQUADRON)
	if main.far_props.station == null:
		pending("the station's assets are not generated")
		return
	assert_eq(main.launches.launch_squadron("alpha"), "")
	await _ticks(20)
	await _check_the_way_out("the squadron", 2.0, 120.0)


func test_leaving_a_ships_collar_counts_down_and_docking_there_names_no_time() -> void:
	await _start(LINER)
	var liner: CapitalShip = main.scenario_capitals[0] as CapitalShip if not main.scenario_capitals.is_empty() else null
	if liner == null:
		pending("the liner is not generated")
		return
	assert_true(main.ship.targeting.select_id(liner.dock.nav.targetable.get_instance_id()))
	await _ticks(2)
	assert_eq(main.interactions.run_offered(), "")
	await _ticks(2)
	assert_eq(_notice().text, AutopilotNotice.ENGAGED, "on the way in nobody knows how long")
	assert_true(await _until(func() -> bool: return main.ship_docks.undock_offered(), 240.0), "mated")
	await _ticks(2)
	assert_eq(_notice().text, "", "mated, the pilot may leave: no autopilot flies, and the controls are not back")
	assert_eq(main.ship_docks.undock_player(), "")
	await _until(func() -> bool: return _notice().flies(), 20.0)
	await _check_the_way_out("the collar", 1.0, 60.0)


func test_a_mission_that_holds_the_controls_is_no_autopilot() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	await _until(func() -> bool: return not _notice().flies() and _notice().text.is_empty(), 90.0)
	assert_false(_notice().flies())
	assert_eq(_notice().text, "")
	assert_true(DebugConsole.registry.read("autopilot_notice.text")["ok"], "the console shows it")


func test_a_shot_hides_it_and_the_pilots_view_has_it_back_with_the_time_left() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"starfury_aurora")
	if main.launches.player_launch().is_empty():
		pending("the station's assets are not generated")
		return
	await _ticks(60)
	main.launches.camera.cut_shots()  # the launch goes on, the pilot's own view is back
	await _ticks(3)
	assert_true(_notice().flies() and not _filmed())
	for mode: CameraRig.Mode in [CameraRig.Mode.CHASE, CameraRig.Mode.COCKPIT] as Array[CameraRig.Mode]:
		main.services.camera_rig.set_mode(mode)
		await _ticks(2)
		assert_eq(_notice().text, AutopilotNotice.engaged_text(_notice().left_s), "in either view")
	var left: float = _notice().left_s
	var t0: float = SimClock.now()
	_play(1.0)
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(_notice().visible, "a shot takes it off at once")
	await _ticks(20)
	assert_eq([_filmed(), _notice().text], [true, ""])
	await _until(func() -> bool: return not _filmed(), 3.0)
	await _ticks(2)
	assert_true(_notice().flies(), "still the autopilot's")
	assert_eq(_notice().text, AutopilotNotice.engaged_text(_notice().left_s), "back with the pilot's view")
	assert_almost_eq(_notice().left_s, left - (SimClock.now() - t0), 0.1, "and it counted on meanwhile")


func test_control_that_comes_back_in_a_shot_is_told_after_it() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"starfury_aurora")
	if main.launches.player_launch().is_empty():
		pending("the station's assets are not generated")
		return
	await _ticks(10)
	main.launches.skip()
	_play(12.0)
	assert_true(await _until(func() -> bool: return not _notice().flies() and not main.controls_locked(), 10.0), "the pilot has the ship")
	await _ticks(3)
	assert_eq([_filmed(), _notice().text], [true, ""], "a shot is on screen")
	assert_true(await _until(func() -> bool: return not _filmed(), 15.0))
	await _ticks(2)
	assert_eq(_notice().text, AutopilotNotice.RELEASED)
	_play(5.0)
	await _ticks(3)
	assert_eq(_notice().text, "", "the next shot takes it off")
	await _until(func() -> bool: return not _filmed(), 8.0)
	await _ticks(3)
	assert_eq(_notice().text, "", "for good: it is no news any more")


func test_the_pause_menus_moving_camera_hides_it() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"starfury_aurora")
	if main.launches.player_launch().is_empty():
		pending("the station's assets are not generated")
		return
	await _ticks(60)
	main.launches.camera.cut_shots()
	await _ticks(3)
	await get_tree().process_frame
	assert_true(_notice().visible)
	var left: float = _notice().left_s
	get_tree().paused = true
	assert_true(main.services.camera_rig.start_backdrop(30.0, main.ship.bounding_radius()))
	await get_tree().process_frame
	await get_tree().process_frame
	assert_false(_notice().visible)
	main.services.camera_rig.stop_backdrop()
	await get_tree().process_frame
	await get_tree().process_frame
	assert_true(_notice().visible)
	assert_eq(_notice().left_s, left, "paused, it does not count")
	get_tree().paused = false
