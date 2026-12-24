extends TestSteps
## A capital with no drive that turns to the gate while drifting, or from a bad angle, leaves through it the first time it gets
## there: it burns the drift off on its mains, passes the mouth in line with it and clear of its rim, and touches nothing. Held to
## its side thrusters it missed the mouth, circled the gate and rammed its arms.

const SPEED_UP: float = 8.0
## Where the Nova starts and how it moves, in the gate's frame, m and m/s.
const STARTS: Array = [[Vector3(300.0, 200.0, -2800.0), Vector3(0.0, 15.0, 0.0)], [Vector3(-900.0, 100.0, -3300.0), Vector3(-20.0, 0.0, 0.0)],
		[Vector3(0.0, -1500.0, -2000.0), Vector3(5.0, -20.0, 5.0)], [Vector3(2600.0, 0.0, 1500.0), Vector3(20.0, 0.0, 20.0)],
		[Vector3(1177.0, -329.0, -2972.0), Vector3(15.0, 0.0, -20.0)], [Vector3(-83.0, 977.0, -2697.0), Vector3(9.0, 17.0, 26.0)]]

var main: Main


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)


func test_a_drifting_nova_passes_the_mouth_in_line_and_clear_of_its_rim(start: Array = use_parameters(STARTS)) -> void:
	var gate: Jumpgate = main.gates.gate()
	var rest: Vector3 = main.world.rest_velocity()
	var drift: Vector3 = gate.global_basis * (start[1] as Vector3)
	var nova: CapitalShip = CapitalShip.create(&"ea_nova", Factions.EARTH_ALLIANCE, "NOVA", rest)
	nova.tier_exempt = true
	main.world.spawn(nova, main.world.to_universe(gate.global_transform * (start[0] as Vector3)),
			Basis.looking_at(drift, gate.global_basis.x if absf((start[1] as Vector3).normalized().x) < 0.5 else gate.global_basis.y))
	nova.linear_velocity = rest + drift
	nova.set_course(Vector3.ZERO, rest + drift)
	await _ticks(3)
	var brains: CapitalBrains = CapitalBrains.attach(main.world)
	nova.release_helm()
	SimCore.for_tree(get_tree()).core.capital_set_orders(nova.get_instance_id(), 0, 0, false, true)
	var hull: float = nova.damageable.hull.fraction()
	var last := Vector3.ZERO  # where it was the last tick it was whole, in the gate's frame
	var off_deg: float = 0.0
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < 300.0 and not (last.z < 0.0 and gate.to_local(nova.global_position).z >= 0.0):
		last = gate.to_local(nova.global_position)
		off_deg = rad_to_deg(GateFacing.jump_axis(nova).angle_to(gate.global_basis * gate.departure_forward))
		hull = minf(hull, nova.damageable.hull.fraction())
		await get_tree().physics_frame
	var took_s: float = SimClock.now() - t0
	await _ticks(roundi(5.0 * 60.0 * SPEED_UP))
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	gut.p("crossed after %.0f s, %.0f, %.0f m off the axis, %.1f degrees" % [took_s, last.x, last.y, off_deg])
	assert_eq([gate.missed, brains.gone], [0, 1], "through the gate, the first time it crossed")
	assert_eq(hull, 1.0, "it touched nothing on the way")
	assert_lt(off_deg, GateFacing.JUMP_FACING_DEG)
	var half: Vector3 = nova.half_extents()
	assert_lt(Vector2(last.x, last.y).length() + Vector2(half.x, half.y).length(), gate.fit.mouth_radius_m - 50.0, "clear of the rim")
