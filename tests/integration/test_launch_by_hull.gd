extends TestSteps
## Free flight's start and docking by hull on the real main scene (M10-T100, Q122): a Starfury starts on a Cobra bay's rack; the EA
## crew shuttle starts in the docking bay's void and flies out of the mouth with the controls back; a Saturn 8 starts off the
## docking sphere at rest, nose on the bay, and is refused when it asks to dock; the shuttle that docks leaves by the docking bay, not
## a Cobra bay; a respawn starts it the same way again. Flown with the physics rate and the time scale raised together.

const SPEED_UP: float = 8.0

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
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	ContactScan.invalidate()


func _start(ship: StringName) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 0
	main.player_ship = ship
	main.start_by_hull = true
	add_child_autofree(main)
	await _ticks(2)
	if main.far_props.station == null or not DockingBayFit.bay().valid:
		pending("the babylon5_station asset is not generated")
		return false
	return true


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _state() -> String:
	return String(DebugConsole.registry.read("dock.player")["value"])


# Depth of the player's ship into the bay from its mouth, metres (negative: out in front of it).
func _along() -> float:
	var s: Station = main.far_props.station
	var axis: Vector3 = main.docking.lane_axis()
	return (main.ship.global_position - s.global_transform * main.docking.plan.mouth).dot(axis)


func test_a_starfury_starts_on_a_cobra_bay() -> void:
	if not await _start(&"starfury_aurora"):
		return
	assert_false(main.launches.player_launch().is_empty(), "on a Cobra bay's rack")
	assert_eq(_state(), "none", "not in the docking bay")
	assert_true(main.controls_locked(), "the launch has the controls")


func test_the_shuttle_starts_in_the_docking_bay_and_flies_out_with_the_controls_back() -> void:
	if not await _start(&"ea_shuttle"):
		return
	assert_true(main.launches.player_launch().is_empty(), "no Cobra bay")
	assert_true(_state() == "relaunch" or _state() == "undock", "inside the docking bay (%s)" % _state())
	assert_true(main.controls_locked(), "the autopilot has the controls")
	_fast()
	assert_true(await _until(func() -> bool: return _state() == "undock", 30.0), "it comes into play in the void")
	assert_gt(_along(), 0.0, "inside the bay")
	assert_true(main.ship.visible, "seen")
	assert_true(await _until(func() -> bool: return _state() == "none", 120.0), "out and handed over (%s)" % _state())
	assert_lte(_along(), -DockingBayLaunch.RELEASE_OUT_M + 5.0, "out of the mouth at the hand-over")
	assert_false(main.controls_locked(), "the pilot has the controls")
	assert_true(main.player_alive, "unharmed")
	assert_almost_eq(main.combatant.damageable.hull.fraction(), 1.0, 1e-3, "nothing hit on the way out")
	assert_gt((main.ship.linear_velocity - main.world.anchored_velocity()).length(), 5.0, "flying out")
	assert_lt(-main.ship.global_basis.z.dot(main.docking.lane_axis()), -0.95, "nose out along the lane")
	assert_eq(main.docking.last_visit.why, DockVisit.WHY_START)
	assert_eq(main.docking.relaunched_count, 1)


func test_the_saturn_8_starts_off_the_sphere_and_may_not_dock() -> void:
	if not await _start(&"saturn_8_transport"):
		return
	assert_false(main.controls_locked(), "flying at once")
	var s: Station = main.far_props.station
	var expected: Transform3D = s.global_transform * main.docking.outside_pose()
	assert_lt(main.ship.global_position.distance_to(expected.origin), 1.0, "at the oversize start")
	var to_mouth: Vector3 = (s.global_transform * main.docking.plan.mouth - main.ship.global_position).normalized()
	assert_gt(-main.ship.global_basis.z.dot(to_mouth), 0.999, "nose on the docking bay")
	assert_lt((main.ship.linear_velocity - main.world.anchored_velocity()).length(), 0.5, "at rest")
	var dock: TargetInteraction = s.docking_bay.targetable.interaction
	assert_eq(main.docking.dock_refusal(main.combatant), "", "its home dock is the bay")
	assert_false(dock.is_offered(), "no dock offered to an oversize hull, so the HUD shows no refusal (Q124)")
	main.docking.offer_hull_below = 1.1
	await _ticks(2)
	assert_eq(main.docking.notice_text(), "", "nor the repair offer's line")
	var refused: String = main.docking.start_player(DockVisit.WHY_HOLD)
	assert_eq(refused, "the Saturn 8 transport is too big for the docking bay", "the console still says why")
	assert_eq(_state(), "none", "no docking started")
	assert_false(main.controls_locked())
	var console: ConsoleResult = _exec("dock fit")
	assert_string_contains(console.text(), "too big for the docking bay")


func test_a_shuttle_that_docks_leaves_by_the_docking_bay_and_respawns_there() -> void:
	if not await _start(&"ea_shuttle"):
		return
	_fast()
	assert_true(await _until(func() -> bool: return _state() == "none", 150.0), "the start's launch is done")
	assert_eq(main.docking.start_player(DockVisit.WHY_CONSOLE), "", "it may dock")
	main.docking.skip()  # straight through the doors
	await _ticks(2)
	assert_eq(_state(), "undock", "out by the docking bay, not a Cobra bay")
	assert_true(main.launches.player_launch().is_empty(), "no Cobra bay launch")
	assert_true(await _until(func() -> bool: return _state() == "none", 120.0), "out and handed over")
	assert_false(main.controls_locked())
	assert_eq(main.docking.relaunched_count, 2)
	main.respawn()
	await _ticks(1)
	assert_true(_state() == "relaunch" or _state() == "undock", "the respawn starts in the docking bay again (%s)" % _state())
