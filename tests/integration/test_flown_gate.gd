extends TestSteps
## A capital the player flies through a jumpgate: lined up, flown in and brought out by the gate's autopilot as any ship is, the
## capital itself and not only the seat, its middle on the gate's axis, its damage and turrets kept; the abort and the skip; and a
## hull too large for the gate, which is told so and offered nothing.

const VORCHAN: StringName = &"centauri_vorchan"

var main: Main = null
var gate: Jumpgate = null


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func _start(ship: StringName, at: Vector3) -> CapitalShip:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 0
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(3)
	gate = main.gates.gate()
	main.world.return_home()
	await _ticks(2)
	main.ship.reset_to(Transform3D(Basis.looking_at(gate.global_basis * gate.departure_forward, gate.global_basis.y),
			gate.global_transform * at))
	await _ticks(2)
	assert_true(main.ship.targeting.select_id(gate.targetable.get_instance_id()))
	return (main.ship as FlownCapital).capital


func _middle(cap: CapitalShip) -> Vector3:
	return gate.local_of(cap.global_transform * main.gates.hull_fit().middle)


# Runs until the jump is in `state` or over, at most `limit_s`; whether it got there.
func _until(state: GateJump.State, limit_s: float) -> bool:
	for i: int in int(limit_s * 60.0):
		if main.gates.jump.state == state:
			return true
		if not main.gates.jump.is_active():
			return state == GateJump.State.IDLE
		await _ticks(1)
	return false


func test_a_capital_jumps_through_the_gate_and_out_again() -> void:
	var cap: CapitalShip = await _start(VORCHAN, Vector3(40.0, 0.0, -1500.0))
	var jump: GateJump = main.gates.jump
	cap.damageable.apply_hit(HitInfo.new(cap.get_instance_id(), 0, &"", 400.0, cap.global_position))
	var hull: float = cap.damageable.hull.hp
	assert_lt(hull, cap.damageable.hull.max_hp)
	assert_eq(main.gates.jump_refusal(), "")
	assert_string_contains(main.interactions.prompt_line(), "JUMP")
	assert_eq(main.interactions.run_offered(), "")
	assert_true(main.controls_locked(), "the autopilot has it")
	assert_true(await _until(GateJump.State.RUN_IN, 60.0), "settled: %s" % jump.ended_why)
	assert_lt(Vector2(_middle(cap).x, _middle(cap).y).length(), GateHullRun.SETTLED_M)
	var crossed := Vector3.INF
	var inside: int = 0
	while jump.state == GateJump.State.RUN_IN:
		await _ticks(1)
		if crossed == Vector3.INF and _middle(cap).z >= 0.0:
			crossed = _middle(cap)
		inside += int(_camera_in_hull(cap))
	assert_lt(Vector2(crossed.x, crossed.y).length(), GateFit.MARGIN_M, "its middle goes through on the axis")
	assert_eq(jump.state, GateJump.State.FLASH, jump.ended_why)
	await _ticks(2)
	assert_false(cap.visible, "out of sight while away, hull and all")
	assert_true(cap.is_tier_parked())
	assert_true(await _until(GateJump.State.CLEARING, 20.0))
	assert_true(cap.visible)
	while jump.is_active():
		await _ticks(1)
		inside += int(_camera_in_hull(cap))
	assert_eq(inside, 0, "no take from inside the hull")
	assert_eq(jump.completed, 1, jump.ended_why)
	assert_eq(gate.missed, 0)
	assert_false(cap.is_tier_parked())
	assert_almost_eq(main.ship.global_position, cap.global_position, Vector3.ONE * 5.0, "the seat still rides it")
	assert_lt(_middle(cap).z, -(cap.half_extents().z + 100.0), "its stern is clear of the ring and the arms")
	assert_almost_eq(cap.damageable.hull.hp, hull, 0.01, "its damage goes along")
	assert_false(main.controls_locked())
	assert_push_error_count(0)
	# Its turrets still pick and fire by themselves.
	var fired: Array[int] = [0]
	CapitalGuns.of(main.world).shot_fired.connect(func(_at: Vector3, _weapon: String, id: int) -> void:
		fired[0] += int(id == cap.get_instance_id()))
	assert_true(_exec("spawn raider ai 1200").ok)
	await _ticks(300)
	assert_gt(fired[0], 0)


# Whether the take on screen is filmed from inside `cap`.
func _camera_in_hull(cap: CapitalShip) -> bool:
	if not main.camera_rig.is_playing_shot() or not cap.visible:
		return false
	var at: Vector3 = cap.global_transform.affine_inverse() * main.camera_rig.cinematic_camera.global_position
	var half: Vector3 = cap.half_extents()
	return absf(at.x) < half.x and absf(at.y) < half.y and absf(at.z) < half.z


func test_an_abort_gives_the_capital_back_where_it_is() -> void:
	var cap: CapitalShip = await _start(&"ea_omega", Vector3(500.0, 0.0, -1500.0))
	assert_eq(main.gates.start_jump(), "")
	await _ticks(120)
	assert_eq(main.gates.jump.state, GateJump.State.LINE_UP)
	assert_true(main.gates.abort_offered())
	var at: Vector3 = _middle(cap)
	assert_eq(main.gates.abort(), "")
	await _ticks(2)
	assert_false(main.gates.jump.is_active())
	assert_false(main.controls_locked())
	assert_almost_eq(_middle(cap), at, Vector3.ONE * 5.0)
	assert_true(cap.visible)
	assert_false(cap.get_collision_exceptions().has(gate.collision_body), "the arms are solid to it again")


func test_a_skip_takes_it_straight_through() -> void:
	var cap: CapitalShip = await _start(&"brakiri_avioki", Vector3(500.0, 0.0, -1500.0))
	assert_eq(main.gates.start_jump(), "")
	await _ticks(30)
	assert_true(main.gates.skip_offered())
	main.gates.skip()
	assert_true(await _until(GateJump.State.CLEARING, 20.0), main.gates.jump.ended_why)
	assert_almost_eq(_middle(cap).x, 0.0, 1.0, "out along the axis, its middle on it")
	assert_true(await _until(GateJump.State.IDLE, 30.0))
	assert_eq(main.gates.jump.completed, 1, main.gates.jump.ended_why)
	assert_lt(_middle(cap).z, -(cap.half_extents().z + 100.0))
	assert_almost_eq(Vector2(_middle(cap).x, _middle(cap).y).length(), 0.0, GateFit.MARGIN_M)


func test_a_hull_too_large_is_told_so_and_offered_nothing() -> void:
	await _start(VORCHAN, Vector3(0.0, 0.0, -1500.0))
	assert_true(main.gates.jump_offered())
	for case: Array in [[Vector2(1190.0, 300.0), true, GateFit.TOO_LARGE], [Vector2(100.0, 100.0), false, GateFit.NO_GATES]]:
		var half: Vector2 = case[0]
		main.gates.set_hull_fit(GateFit.of_points(PackedVector2Array([-half, half, Vector2(half.x, -half.y), Vector2(-half.x, half.y)]),
				case[1]))
		assert_eq(main.gates.jump_refusal(), case[2])
		assert_string_contains(main.interactions.prompt_line().to_lower(), case[2])
		assert_null(main.interactions.offer(), "nothing for X to do")
		assert_false(main.gates.jump_offered())
		assert_eq(main.gates.prompt_line(), "")
		assert_false(main.gates.can_request_jump())
		assert_ne(main.interactions.run_offered(), "")
		assert_eq(main.gates.start_jump(gate), case[2])
		assert_false(main.gates.jump.is_active())
	assert_string_contains(_exec("gate jump").error, GateFit.NO_GATES)
	main.ship.targeting.clear_selection()
	await _ticks(1)
	assert_eq(main.interactions.prompt_line(), "", "only with the gate targeted")
