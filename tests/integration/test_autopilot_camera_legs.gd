extends GutTest
## A free camera under every autopilot that flies the player (M10-T110, Q133), on the real main scene: the docking bay's approach
## and departure, the cargo visit, the jumpgate run and docking at a ship. On the pilot's own camera (no shot playing) the right
## stick looks with no button held and the default view rests on the leg's destination; L3 and R3 put it back there without
## braking or ending the leg; the hand-back returns the camera to normal flight. Q135: the docking bay's jog to its lane, its way
## out past the mouth and the gate's line-up are on that camera, the shots only on the lane and on the gate's final run. Q136: the
## first shot after that camera cuts to a new angle on it, and on a leg with no shot A skips the leg as it skips a shot (into the
## bay, out to the hand-over, through the gate, to the cargo bay's hold point), firing nothing, while Start still pauses.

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


# One press of `action` (pad, or its key with `keyboard`): two ticks down, two up.
func _press(action: StringName, keyboard: bool = false) -> void:
	source.hold(action, 1.0, keyboard)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


func test_the_docking_bay_approach_looks_at_the_mouth_and_resets_without_braking() -> void:
	await _start("res://data/scenarios/station_dock.json")
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_eq(main.docking.start_player(), "")
	assert_false(main.camera_rig.is_playing_shot(), "no shot on the way to the lane (Q135)")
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
		pending("the babylon5_station_ref asset is not generated")
		return
	_fast()
	# Q135: the departure's shots end once its stern is out of the mouth; the pilot's free look has the rest of the way out.
	var cleared: bool = await _until(func() -> bool: return main.docking.player_visit() != null \
			and main.docking.player_visit().state == DockVisit.State.UNDOCK and not main.camera_rig.is_playing_shot(),
			roundi(60.0 / DT * SPEED_UP))
	_normal()
	assert_true(cleared, "out of the mouth, its shots over")
	assert_false(main.docking.shots.sequence().is_empty(), "the shots filmed it out of the bay")
	await _settle()
	var out: Vector3 = ((main.autopilot_look_point() as Vector3) - main.ship.global_position).normalized()
	assert_gt(out.dot(-main.docking.lane_axis()), 0.95, "the destination is out along the lane")
	assert_lt(_off_aim_deg(), AIM_TOL_DEG)


func test_the_cargo_visit_looks_at_the_cargo_bay() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"saturn_3_freighter")
	if main.far_props.station == null or main.cargo_bay.station() == null:
		pending("the babylon5_station_ref asset is not generated")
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


# Q135: asked from beside the axis with the nose across it, the jump turns and lines up on the pilot's free look; its shots start
# only once the run-in has the ship on its straight final run.
func test_the_gate_shots_wait_for_the_final_run() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var gate: Jumpgate = main.gates.gate()
	if gate == null:
		pending("no jumpgate in free flight")
		return
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(3)
	var side: Vector3 = gate.global_basis.x
	main.ship.reset_to(Transform3D(Basis.looking_at(side, gate.global_basis.y), main.ship.global_position + side * 500.0))
	await _ticks(3)
	main.camera_rig.cuts.clear()
	assert_eq(main.gates.start_jump(gate), "")
	var forward: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var seen: Dictionary = {"line_up_shots": 0, "free_look": 0, "first": {}}
	_fast()
	var filmed: bool = await _until(func() -> bool:
		var filming: bool = main.camera_rig.is_playing_shot()
		if main.gates.jump.state == GateJump.State.LINE_UP:
			seen["line_up_shots"] = int(seen["line_up_shots"]) + int(filming)
		if not filming and main.adapter.autopilot_look:
			seen["free_look"] = int(seen["free_look"]) + 1
		if filming:
			var local: Vector3 = gate.local_of(main.ship.global_position)
			var rel: Vector3 = local - gate.departure_point
			seen["first"] = {"state": main.gates.jump.state_name(), "nose_deg": rad_to_deg((-main.ship.global_basis.z).angle_to(forward)),
					"off_axis_m": (rel - gate.departure_forward * rel.dot(gate.departure_forward)).length(),
					"turn_rad_s": main.ship.angular_velocity.length(), "eta_s": main.gates.shot_eta_s,
					"slot": String(main.gates.shots.played[0]["slot"])}
		return filming, roundi(60.0 / DT * SPEED_UP))
	_normal()
	assert_true(filmed, "the run-in's shots started (%s)" % main.gates.jump.state_name())
	var first: Dictionary = seen["first"]
	gut.p("first gate shot: %s" % first)
	assert_eq(int(seen["line_up_shots"]), 0, "no shot while it lines up")
	assert_gt(int(seen["free_look"]), 120, "the pilot's free look has the turn and the line-up")
	assert_eq(first.get("state"), "run_in", "the shots start on the run-in")
	assert_lt(float(first.get("nose_deg", 180.0)), GateAutopilot.FINAL_RUN_DEG + 1.0, "with the nose along the axis")
	assert_lt(float(first.get("turn_rad_s", INF)), GateAutopilot.FINAL_RUN_TURN_RAD_S + 0.02, "done turning")
	assert_lt(float(first.get("off_axis_m", INF)), GateAutopilot.LINED_UP_RADIUS_M, "on the axis")
	assert_gt(float(first.get("eta_s", -1.0)), 5.0, "early enough in the run-in for its approach takes")
	assert_eq(first.get("slot"), String(GateShotPool.APPROACH), "an approach take opens them")
	# Q136: the cut from the free look into it lands on a new angle.
	var into: Array = main.camera_rig.cuts.entries.filter(func(c: Dictionary) -> bool: return c["from"] == CutLog.PILOT)
	assert_false(into.is_empty(), "the cut from the pilot's camera is logged")
	if not into.is_empty():
		gut.p("into the gate's shots: %s" % into[0]["text"])
		assert_true(bool(into[0]["new"]), "on a new angle: %s" % into[0]["text"])


func test_docking_at_a_ship_looks_at_its_collar() -> void:
	await _start("res://tests/fixtures/docking/liner_empty_bay.json")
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


# Q136: on the way to the lane (no shot) Start opens the pause menu and skips nothing; a fresh A skips the leg into the bay, as
# the shot skip does, and fires nothing while it is held.
func test_a_skips_the_way_to_the_lane_into_the_bay_and_start_still_pauses() -> void:
	await _start("res://data/scenarios/station_dock.json")
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	var fired: Array[int] = [0]
	main.cannon.shot_fired.connect(func(_muzzle: int, _at: Vector3) -> void: fired[0] += 1)
	assert_eq(main.docking.start_player(), "")
	await _settle()
	await _press(InputAdapter.PAUSE)
	assert_true(main.pause_menu.is_open(), "Start opens the pause menu on the leg")
	main.pause_menu.close()
	await _ticks(2)
	assert_eq(main.docking.player_visit().state, DockVisit.State.APPROACH, "and skips nothing")
	assert_false(main.docking.player_visit().skipped)
	source.hold(InputAdapter.FIRE)
	await _ticks(3)
	var visit: DockVisit = main.docking.player_visit()
	assert_true(visit != null and visit.skipped, "A skipped the leg")
	if visit != null:
		assert_eq(visit.state, DockVisit.State.LAUNCHING, "into the bay and onto a Cobra bay's rack, as the shot skip goes")
	await _ticks(30)
	source.release(InputAdapter.FIRE)
	await _ticks(2)
	assert_eq(fired[0], 0, "the A that skipped fired nothing")


# Q136: past the mouth on the way out (no shot), A jumps the ship to the hand-over 300 m out, as the shot skip does.
func test_a_skips_the_way_out_to_the_hand_over() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"ea_shuttle", true)
	if main.far_props.station == null or not DockingBayFit.bay().valid:
		pending("the babylon5_station_ref asset is not generated")
		return
	_fast()
	var cleared: bool = await _until(func() -> bool: return main.docking.player_visit() != null \
			and main.docking.player_visit().state == DockVisit.State.UNDOCK and not main.camera_rig.is_playing_shot(),
			roundi(60.0 / DT * SPEED_UP))
	_normal()
	assert_true(cleared, "out of the mouth, its shots over")
	await _ticks(3)
	assert_true(main.controls_locked(), "the autopilot still has it")
	await _press(InputAdapter.FIRE)
	assert_null(main.docking.player_visit(), "A ended the leg")
	assert_true(main.docking.last_visit != null and main.docking.last_visit.skipped, "by a skip")
	assert_false(main.controls_locked(), "the controls are the pilot's")
	var mouth: Vector3 = main.far_props.station.global_transform * main.docking.plan.mouth
	var out_m: float = (main.ship.global_position - mouth).dot(-main.docking.lane_axis())
	assert_almost_eq(out_m, DockingBayLaunch.RELEASE_OUT_M, 10.0, "at the hand-over point out along the lane")


# Q136: A while the jump lines up (no shot) takes the ship through the gate at once: the black, then the arrival, and the jump
# ends as one flown through.
func test_a_skips_the_gate_line_up_through_the_gate() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var gate: Jumpgate = main.gates.gate()
	if gate == null:
		pending("no jumpgate in free flight")
		return
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(3)
	assert_eq(main.gates.start_jump(gate), "")
	await _settle()
	assert_eq(main.gates.jump.state, GateJump.State.LINE_UP, "lining up on the free look")
	var done: int = main.gates.jump.completed
	var arrived: int = gate.arrived
	await _press(InputAdapter.FIRE)
	assert_true(main.gates.jump.ship_hidden(), "through at once (%s)" % main.gates.jump.state_name())
	_fast()
	var out: bool = await _until(func() -> bool: return not main.gates.jump.is_active(), roundi(30.0 / DT * SPEED_UP))
	_normal()
	assert_true(out, "the arrival brought it out and handed it back")
	assert_eq(main.gates.jump.completed, done + 1, "a jump completed, not aborted (%s)" % main.gates.jump.ended_why)
	assert_eq(gate.arrived, arrived + 1, "out of the same gate (Q137: hyperspace left out until it exists)")
	assert_true(main.ship.visible)
	assert_false(main.controls_locked())


# Q137: A over a run-in shot lands as A on the line-up does: through the gate at once, the black, and out of the same gate with
# the controls back (hyperspace left out until it exists).
func test_a_over_a_gate_shot_goes_through_the_gate_as_the_line_up_skip_does() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH)
	var gate: Jumpgate = main.gates.gate()
	if gate == null:
		pending("no jumpgate in free flight")
		return
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "1.9"}).ok)
	await _ticks(3)
	assert_eq(main.gates.start_jump(gate), "")
	_fast()
	var filmed: bool = await _until(func() -> bool: return main.camera_rig.is_playing_shot(), roundi(60.0 / DT * SPEED_UP))
	_normal()
	assert_true(filmed, "the run-in's shots started")
	assert_eq(main.gates.jump.state, GateJump.State.RUN_IN, "a run-in shot on screen")
	var done: int = main.gates.jump.completed
	var arrived: int = gate.arrived
	await _press(InputAdapter.FIRE)
	assert_true(main.gates.jump.ship_hidden(), "through at once (%s)" % main.gates.jump.state_name())
	_fast()
	var out: bool = await _until(func() -> bool: return not main.gates.jump.is_active(), roundi(30.0 / DT * SPEED_UP))
	_normal()
	assert_true(out, "the arrival brought it out and handed it back")
	assert_eq(main.gates.jump.completed, done + 1, "a jump completed, not aborted (%s)" % main.gates.jump.ended_why)
	assert_eq(gate.arrived, arrived + 1, "out of the same gate")
	assert_true(main.ship.visible)
	assert_false(main.controls_locked())


# Q136: on the cargo visit's way to the hold point A puts the ship there at once and the pods start; their work is not skipped.
func test_a_skips_the_cargo_visit_to_the_hold_point() -> void:
	await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"saturn_3_freighter")
	if main.far_props.station == null or main.cargo_bay.station() == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	if main.traffic != null:
		main.traffic.auto = false
	assert_true(DebugConsole.registry.execute("cargo park 400")[0].ok)
	await _until(func() -> bool: return main.cargo_bay.offered(), 60)
	assert_eq(main.cargo_bay.start_player(), "")
	await _settle()
	assert_eq(main.cargo_bay.visit.state, CargoVisit.State.APPROACH)
	await _press(InputAdapter.FIRE, true)
	assert_eq(main.cargo_bay.visit.state, CargoVisit.State.WORK, "at the hold point, the pods at work")
	var s: Station = main.far_props.station
	var hold: Vector3 = s.global_transform * (s.hardpoints.cargo_bay["cargo_bay_hold"] as Vector3)
	assert_lt(main.ship.global_position.distance_to(hold), CargoVisit.HOLD_AT_M, "put at the hold point")
	assert_false(main.cargo_bay.skip_offered(), "the pods' work is not skipped")
	assert_eq(main.cargo_bay.abort(), "")
