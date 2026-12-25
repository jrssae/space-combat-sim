extends GateQueueCase
## A battlecrab fires into a jumpgate's vortex as an enemy goes in (`JumpCollapser`): the vortex collapses, the gate itself stays and is out of
## action for 30 s, its traffic waits that long in line, the HUD says so, and then it works again.

var collapser: JumpCollapser
var crab: CapitalShip
var at_s: Dictionary = {}


func _with_crab(local: Vector3) -> void:
	at_s = {}
	collapser = JumpCollapser.attach(main.world)
	collapser.hit.connect(func(_v: JumpVortex) -> void: at_s["hit"] = SimClock.now())
	collapser.collapsed.connect(func(_v: JumpVortex, _k: int) -> void: at_s["collapsed"] = SimClock.now())
	crab = CapitalShip.create(&"shadow_battlecrab", &"shadows", "CRAB", main.world.rest_velocity())
	crab.tier_exempt = true
	main.world.spawn(crab, main.world.to_universe(gate.global_transform * local), Basis.IDENTITY)
	crab.set_course(Vector3.ZERO, main.world.rest_velocity())
	crab.damageable.invulnerable = true
	CapitalBeams.of(main.world).hold(crab, true)


func test_the_gate_is_out_of_action_for_thirty_seconds_and_then_works() -> void:
	await _start(&"starfury_aurora", Vector3(6000.0, 0.0, -9000.0))
	main.combatant.damageable.invulnerable = true
	_with_crab(Vector3(5000.0, 2500.0, -1500.0))
	_freighter("first", Vector3(0.0, 0.0, -2500.0))
	_freighter("second", Vector3(-1500.0, 0.0, -4500.0))
	var ruined: Array[bool] = [false]
	await _fly(240.0, func() -> bool:
		ruined[0] = ruined[0] or gate.vortex.ruin.blast != null
		return at_s.has("collapsed"))
	assert_true(at_s.has("collapsed"), "it fired into the gate's vortex")
	if not at_s.has("collapsed"):
		return
	assert_almost_eq(float(at_s["collapsed"]) - float(at_s["hit"]), 2.0, 0.2)
	assert_true(is_instance_valid(gate) and gate.is_inside_tree(), "the gate itself stays")
	assert_true(ruined[0], "its oval vortex tore")
	await _ticks(3)
	assert_not_null(gate.vortex.ruin.blast, "and bursts")
	assert_false(gate.vortex.flash_quad.visible, "in place of its closing flash")
	assert_true(gate.is_shut())
	assert_almost_eq(gate.out_left_s(), 30.0, 0.5)
	assert_false(gate.open_vortex(JumpVortex.Direction.DEPARTURE), "it opens for nobody")
	assert_false(gate.open_vortex(JumpVortex.Direction.ARRIVAL))
	assert_string_contains(main.interactions.prompt_line(), "OUT OF ACTION")
	var opened: Array[bool] = [false]
	await _fly(29.0, func() -> bool:
		opened[0] = opened[0] or gate.vortex.is_active() and gate.vortex.timing.collapsed == false
		return false)
	assert_false(opened[0], "shut all that time")
	assert_true(bodies.has("second"), "the second waits: %s" % [lost])
	collapser.process_mode = Node.PROCESS_MODE_DISABLED
	await _fly(2.0)
	assert_false(gate.is_shut())
	assert_does_not_have(crossed, "second")
	await _fly(240.0, func() -> bool: return not bodies.has("second"))
	var left: Dictionary = gate.traffic.entry_of(bodies["second"]) if bodies.has("second") else {}
	assert_false(bodies.has("second"), "it is through now: %s, %s, %s" % [left, gate.traffic.rules.describe(), lost])
	assert_eq(" ".join(lost).count("second"), 0)


func test_a_friend_in_the_same_line_keeps_the_gate_safe() -> void:
	await _start(&"starfury_aurora", Vector3(6000.0, 0.0, -9000.0))
	_with_crab(Vector3(5000.0, 2500.0, -1500.0))
	var ship: Ship = _freighter("friend", Vector3(0.0, 0.0, -2500.0))
	(Damageable.of(ship)).faction = &"shadows"
	Targetable.of(ship).faction = &"shadows"
	await _fly(100.0, func() -> bool: return not bodies.has("friend"))
	assert_false(bodies.has("friend"), "it is through")
	assert_eq(collapser.fired_count, 0)


func test_the_player_on_the_run_in_gets_the_controls_back_and_is_warned() -> void:
	await _start(&"starfury_aurora", Vector3(0.0, 0.0, -1900.0))
	assert_eq(main.gates.start_jump(), "")
	await _fly(60.0, func() -> bool: return main.gates.jump.state == GateJump.State.RUN_IN and gate.vortex.is_active())
	assert_eq(main.gates.jump.state, GateJump.State.RUN_IN)
	gate.vortex.timing.doom(gate.vortex.age_s, 2.0)
	assert_eq(VortexHazard.warning(main.ship.flown_body(), get_tree()), VortexHazard.COLLAPSING)
	await _ticks(3)
	assert_string_contains(main.gates.jump.ended_why, "collapsing")
	assert_false(main.gates.locks_controls())
	assert_true(gate.traffic.entry_of(main.ship.flown_body()).is_empty(), "out of the line")


func test_the_player_who_got_through_comes_back_out_of_a_gate_that_is_out_of_action() -> void:
	await _start(&"starfury_aurora", Vector3(0.0, 0.0, -1900.0))
	main.gates.start_jump()
	await _fly(60.0, func() -> bool: return gate.vortex.is_passable_for(JumpVortex.Direction.DEPARTURE) and gate.local_of(main.ship.global_position).z > -120.0)
	gate.vortex.timing.doom(gate.vortex.age_s, 9.0)
	await _fly(20.0, func() -> bool: return main.gates.jump.state >= GateJump.State.FLASH or not main.gates.jump.is_active())
	assert_eq(main.gates.jump.ended_why, "", "it is through: %s" % main.gates.jump.state_name())
	gate.out_until_s = SimClock.now() + 30.0
	await _fly(25.0, func() -> bool: return not main.gates.jump.is_active())
	assert_eq(main.gates.jump.ended_why, "", "and comes back out, the gate out of action or not")
	assert_eq(main.gates.jump.completed, 1)


func test_a_ship_freed_in_the_gates_line_is_no_reason_to_fire() -> void:
	await _start(&"starfury_aurora", Vector3(6000.0, 0.0, -9000.0))
	_with_crab(Vector3(5000.0, 2500.0, -1500.0))
	collapser.process_mode = Node.PROCESS_MODE_DISABLED
	var ship: CapitalShip = _capital("gone", &"ea_hyperion", Vector3(0.0, 0.0, -3000.0))
	var entry: Dictionary = gate.traffic.entry_of(ship)
	entry["instruction"] = TrafficControl.CLEARED
	assert_true(collapser._is_enemy_leaving(crab, gate.vortex))
	ship.free()
	assert_false(collapser._is_enemy_leaving(crab, gate.vortex), "nobody is left in it")
