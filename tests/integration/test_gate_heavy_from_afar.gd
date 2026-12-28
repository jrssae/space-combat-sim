extends TierHandoverCase
## A heavy freighter that comes to a gate across its axis at the traffic's cruise (an encounter's ship leaving, at a gate with no station)
## is taken over by the gate's line-up as far out as it needs to stop, and goes through instead of crossing the plane beside the mouth.
## A slow file.

const HULLS: Array[StringName] = [&"saturn_3_freighter", &"saturn_4_tanker"]
const CRUISE_MPS: float = 120.0
const OFF_AXIS_DEG: float = 30.0
const FROM_M: float = 12000.0
const GATES_APART_M: float = 40000.0
const GUARD_S: float = 300.0


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_heavy_freighters_crossing_the_axis_line_up_in_time() -> void:
	tier.set_physics_process(false)
	NativeBrains.host(get_tree())
	var gates: Array[Jumpgate] = []
	for i: int in HULLS.size():
		if not Hardpoints.load_file(ShipCatalog.spec_for(HULLS[i]).hardpoints_path()).valid:
			pending("the %s asset is not generated (scripts/gen_assets.sh)" % HULLS[i])
			return
		var gate: Jumpgate = Jumpgate.create("GATE %d" % i)
		world.spawn(gate, world.to_universe(Vector3(GATES_APART_M * i, 20000.0, 0.0)), Basis.IDENTITY)
		await _ticks(1)
		gates.append(gate)
		var from: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(OFF_AXIS_DEG))
		var at: Vector3 = gate.to_global(gate.departure_point + from * FROM_M)
		pool.prepare(HULLS[i], 1)
		var c: Combatant = pool.acquire("LEAVES %d" % i, world.to_universe(at), Basis.looking_at(-from, Vector3.UP), -from * CRUISE_MPS,
				_ai_brain(at, 7 + i), HULLS[i])
		c.ship.tier_exempt = true
		var pilot: AiPilot = Jumpgate.pilot_of(c.ship).brain as AiPilot
		pilot.context.guard_post = null
		BehaviourFollowPath.attach(pilot, gate.departure_route(world, CRUISE_MPS))
		gate.traffic.ask_departure([c.ship] as Array[Node3D], func(_body: Node3D) -> void: pass)
	var ticks: int = 0
	while ticks < GUARD_S * 60.0 and gates.any(func(g: Jumpgate) -> bool: return g.departed + g.missed == 0):
		await _ticks(10)
		ticks += 10
	for i: int in HULLS.size():
		assert_eq(gates[i].missed, 0, "%s never crossed the plane beside the mouth" % HULLS[i])
		assert_eq(gates[i].departed, 1, "%s went through within %.0f s" % [HULLS[i], GUARD_S])
	gut.p("both done after %.0f s" % (ticks / 60.0))
