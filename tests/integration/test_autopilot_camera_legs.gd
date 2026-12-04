extends GutTest
## A free camera under every autopilot that flies the player (M10-T110, Q133), on the real main scene: the docking bay's approach
## and departure, the cargo visit, the jumpgate run and docking at a ship. On the pilot's own camera (no shot playing) the right
## stick looks with no button held and the default view rests on the leg's destination; L3 and R3 put it back there without
## braking or ending the leg; the hand-back returns the camera to normal flight.

const DT: float = 1.0 / 60.0
const SPEED_UP: float = 8.0
## The chase camera looks a few degrees below its orbit's line, and the default view trails a ship the autopilot is turning.
const AIM_TOL_DEG: float = 12.0

var main: Main
var source: FakeInputSource
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _camera_backup: Variant
## Skips the leg's shots each tick when set (shots skipped: the whole stretch is on the pilot's camera).
var _skip_shots: Callable = Callable()


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_camera_backup = Settings.get_value(&"camera_default")
	Settings.set_value(&"camera_default", &"chase")
	_skip_shots = Callable()


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	Settings.set_value(&"camera_default", _camera_backup)
	get_tree().paused = false
	ContactScan.invalidate()


func _start(scenario: String, ship: StringName = &"", by_hull: bool = false) -> void:
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = scenario
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.waves_auto_start = false
	if not ship.is_empty():
		main.player_ship = ship
	main.start_by_hull = by_hull
	add_child_autofree(main)
	await _ticks(3)


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


# `n` ticks with the leg's shots skipped as they start.
func _wait(n: int) -> void:
	for i: int in n:
		if _skip_shots.is_valid():
			_skip_shots.call()
		await get_tree().physics_frame


func _until(done: Callable, limit_ticks: int) -> bool:
	for i: int in limit_ticks:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _normal() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup


func _look_state() -> String:
	return String(DebugConsole.registry.read("camera.autopilot_look")["value"])


# How far the pilot's camera looks off the autopilot's destination, degrees.
func _off_aim_deg() -> float:
	var point: Variant = main.autopilot_look_point()
	if point == null:
		return 180.0
	var camera: Camera3D = main.camera_rig.active_camera()
	return rad_to_deg((-camera.global_basis.z).angle_to(((point as Vector3) - camera.global_position).normalized()))


# Lets the default view settle on the destination for a second and a half, on the pilot's camera.
func _settle() -> void:
	await _wait(90)
	assert_false(main.camera_rig.is_playing_shot(), "on the pilot's camera")
	assert_true(main.adapter.autopilot_look, "the stick looks with no button held")
	assert_eq(_look_state(), "default")


# L3, the stick, then R3 (pad, or the middle mouse and X on the keyboard side): `ongoing` must hold throughout.
func _press_reset_and_look(ongoing: Callable, keyboard: bool = false) -> void:
	source.hold(InputAdapter.YAW_RIGHT)
	await _wait(15)
	source.release(InputAdapter.YAW_RIGHT)
	assert_eq(_look_state(), "free", "the stick takes the view")
	var put: Vector2 = main.camera_rig.look_goal()
	await _wait(30)
	assert_eq(_look_state(), "free")
	assert_eq(main.camera_rig.look_goal(), put, "and it stays where the pilot put it")
	for action: StringName in [InputAdapter.CAMERA_LOOK, InputAdapter.BRAKE]:
		source.hold(action, 1.0, keyboard)
		await _wait(20)
		assert_false(main.adapter.last.flight.brake, "%s does not brake" % action)
		source.release(action)
		await _wait(2)
		assert_eq(_look_state(), "default", "%s puts the view back on the destination" % action)
		assert_true(ongoing.call(), "%s neither brakes nor ends the autopilot" % action)
		source.hold(InputAdapter.YAW_LEFT)
		await _wait(10)
		source.release(InputAdapter.YAW_LEFT)
	assert_eq(main.autopilot_abort.aborts, 0)


func test_the_docking_bay_approach_looks_at_the_mouth_and_resets_without_braking() -> void:
	await _start("res://data/scenarios/station_dock.json")
	if main.far_props.station == null:
		pending("the babylon5_station asset is not generated")
		return
	assert_eq(main.docking.start_player(), "")
	main.docking.stop_shots()  # shots skipped: the stretch is on the pilot's camera
	await _settle()
	var mouth: Vector3 = main.far_props.station.global_transform * main.docking.plan.mouth
	assert_lt((main.autopilot_look_point() as Vector3).distance_to(mouth), 1.0, "the destination is the bay's mouth")
	assert_lt(_off_aim_deg(), AIM_TOL_DEG, "the camera looks past the ship at the mouth")
	await _press_reset_and_look(func() -> bool: return main.docking.player_visit() != null)
	assert_eq(main.autopilot_abort.abort(), "")
	await _ticks(2)
	assert_eq(_look_state(), "off", "handed back")
	assert_false(main.adapter.autopilot_look)
	await _ticks(60)
	assert_eq(main.camera_rig.look_goal(), Vector2.ZERO, "normal flight: the view back on the nose")


func test_the_docking_bay_departure_looks_out_along_the_lane() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"ea_shuttle", true)
	if main.far_props.station == null or not DockingBayFit.bay().valid:
		pending("the babylon5_station asset is not generated")
		return
	_fast()
	var undocking: bool = await _until(func() -> bool: return main.docking.player_visit() != null \
			and main.docking.player_visit().state == DockVisit.State.UNDOCK, roundi(30.0 / DT * SPEED_UP))
	_normal()
	assert_true(undocking, "flying out of the bay")
	_skip_shots = main.docking.stop_shots
	await _settle()
	var out: Vector3 = ((main.autopilot_look_point() as Vector3) - main.ship.global_position).normalized()
	assert_gt(out.dot(-main.docking.lane_axis()), 0.95, "the destination is out along the lane")
	assert_lt(_off_aim_deg(), AIM_TOL_DEG)


func test_the_cargo_visit_looks_at_the_cargo_bay() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"saturn_3_freighter")
	if main.far_props.station == null or main.cargo_bay.station() == null:
		pending("the babylon5_station asset is not generated")
		return
	if main.traffic != null:
		main.traffic.auto = false
	assert_true(DebugConsole.registry.execute("cargo park 400")[0].ok)
	await _until(func() -> bool: return main.cargo_bay.offered(), 60)
	assert_eq(main.cargo_bay.start_player(), "")
	await _settle()
	var s: Station = main.far_props.station
	var bay: Vector3 = s.global_transform * (s.hardpoints.cargo_bay["cargo_bay_entry"] as Vector3)
	assert_lt((main.autopilot_look_point() as Vector3).distance_to(bay), 1.0, "the destination is the cargo bay")
	assert_lt(_off_aim_deg(), AIM_TOL_DEG, "the camera looks past the ship at the bay")
	await _press_reset_and_look(func() -> bool: return main.cargo_bay.visit != null, true)
	assert_eq(main.cargo_bay.abort(), "")
	await _ticks(2)
	assert_eq(_look_state(), "off", "handed back")


func test_the_jumpgate_run_looks_at_the_gate() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var gate: Jumpgate = main.gates.gate()
	if gate == null:
		pending("no jumpgate in free flight")
		return
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(3)
	assert_eq(main.gates.start_jump(gate), "")
	_skip_shots = main.gates.stop_shots
	await _settle()
	assert_lt((main.autopilot_look_point() as Vector3).distance_to(gate.global_position), 1.0, "the destination is the gate")
	assert_lt(_off_aim_deg(), AIM_TOL_DEG, "the camera looks past the ship at the gate")
	await _press_reset_and_look(func() -> bool: return main.gates.jump.is_active())
	gut.p("gate run: %s, %.1f s to the mouth predicted" % [main.gates.jump.state_name(), main.gates.run_in_eta_s])


func test_docking_at_a_ship_looks_at_its_collar() -> void:
	await _start("res://data/scenarios/liner_dock.json")
	var liner: CapitalShip = main.scenario_capitals[0] as CapitalShip if not main.scenario_capitals.is_empty() else null
	if liner == null:
		pending("the liner is not generated")
		return
	var dock: ShipDock = liner.dock
	assert_eq(main.ship_docks.start_player(dock, dock.ports.index_of("collar_lower_r")), "")
	await _settle()
	assert_eq(main.autopilot_look_point(), dock.look_point_for(main.ship), "the destination is the collar")
	assert_lt(_off_aim_deg(), AIM_TOL_DEG, "the camera looks past the ship at the collar")
	await _press_reset_and_look(func() -> bool: return main.ship_docks.player_visit() != null)
