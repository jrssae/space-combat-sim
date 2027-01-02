extends GutTest
## The player's gate jump with its wing as one group at the gate's traffic control, on the real main scene. The
## play-test that found it: free flight, raiders coming through the gate, the wing scattered fighting them, the player
## asks for the jump. Wingmen too far to wait for were let go without breaking off, so they flew formation on the hidden
## player parked behind the gate, round or through the arms, and came back into view on the wrong side. Now the wingmen whose
## run to the mouth ends within the group's window go through with the player and come out beside it; the rest stay, the wing
## broken off while the player is away (`Wing.leader_away`), and nobody crosses the gate's plane but through the player's
## held opening, within 5 degrees.

const STARFURY_SPEC: String = "res://assets/ships/starfury_aurora.tres"
## The player waits this far in front of the gate (inside the 2 km request reach at rest).
const APPROACH_KM: String = "1.9"
## The raiders' arrivals asked through the gate just before the jump.
const RAIDERS: int = 3

var main: Main
var gate: Jumpgate
var wing: Wing


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func _start() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(3)
	gate = main.gates.gate()
	wing = main.wings.player_wing()


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _until(done: Callable, limit: int) -> bool:
	for i: int in limit:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _wingman(slot: int, at: Vector3, forward: Vector3) -> Combatant:
	var name: String = wing.callsign(slot)
	var ally: Combatant = ShipAssembly.build(load(STARFURY_SPEC) as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: name,
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	main.world.spawn(ally.ship, main.world.to_universe(at), Basis.looking_at(forward, Vector3.UP))
	ally.ship.linear_velocity = main.world.rest_velocity()
	ally.driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury"}, UniversePos.new(),
			hash(name))["brain"] as AiPilot
	ally.ship.tier_exempt = true
	ally.damageable.invulnerable = true
	assert_eq(main.wings.add_member(wing, ally), slot)
	return ally


func test_the_play_test_the_wing_jumps_as_one_group_and_the_rest_stay_clear() -> void:
	await _start()
	assert_true(DebugConsole.registry.execute("gate approach %s" % APPROACH_KM)[0].ok)
	await _ticks(2)
	var frame: Transform3D = gate.vortex.true_frame()
	var forward: Vector3 = frame.basis.z.normalized()
	# The wing scattered: one beside the player, one 3 km off to the side (its run still ends inside the window), one 25 km out.
	var near: Combatant = _wingman(1, main.ship.global_position + frame.basis.x.normalized() * 300.0, forward)
	var side: Combatant = _wingman(2, frame * Vector3(-2000.0, 400.0, -2400.0), forward)
	var far: Combatant = _wingman(3, frame * Vector3(15000.0, -2000.0, -20000.0), forward)
	var wingmen: Array[Combatant] = [near, side, far]
	assert_true(DebugConsole.registry.execute("wing order form")[0].ok)
	await _ticks(10)
	# Raiders come through the gate (their arrival has it), and the player asks for the jump.
	for i: int in RAIDERS:
		gate.traffic.ask_arrival(func() -> void: pass)
	assert_eq(main.gates.start_jump(gate), "")
	var missed_before: int = gate.missed
	var stray: PackedStringArray = []
	var away_unbroken: PackedStringArray = []
	var crossing_deg: Array[float] = []
	var was_z: Dictionary = {}
	for c: Combatant in wingmen:
		was_z[c] = gate.local_of(c.ship.global_position).z
	var player_was_z: float = gate.local_of(main.ship.global_position).z
	var ticks: int = 0
	while main.gates.jump.is_active() and ticks < 60 * 240:
		await get_tree().physics_frame
		ticks += 1
		var player_hidden: bool = not main.ship.visible
		var p_local: Vector3 = gate.local_of(main.ship.global_position)
		if player_was_z < 0.0 and p_local.z >= 0.0 and main.ship.visible:
			crossing_deg.append(rad_to_deg(GateFacing.jump_axis(main.ship).angle_to(forward)))
		player_was_z = p_local.z
		for c: Combatant in wingmen:
			if not c.ship.visible:
				was_z[c] = 1.0
				continue
			var local: Vector3 = gate.local_of(c.ship.global_position)
			var sent: bool = main.gates.wing_jump.sent.has(c)
			if float(was_z[c]) < 0.0 and local.z >= 0.0 and local.length() <= Jumpgate.LINE_UP_ZONE_M:
				if sent:
					crossing_deg.append(rad_to_deg(GateFacing.jump_axis(c.ship).angle_to(forward)))
				else:
					stray.append("%s crossed the plane %.0f m from the mouth" % [c.display_name, local.length()])
			was_z[c] = local.z
			if player_hidden and not sent and not wing.is_away(c) and not wing.leader_away and away_unbroken.is_empty():
				away_unbroken.append("%s flew formation on the hidden player" % c.display_name)
	assert_false(main.gates.jump.is_active(), "the jump finished (%d ticks)" % ticks)
	assert_eq(main.gates.wing_jump.carried, 2, "the two inside the window went through and came out with the player")
	assert_eq(away_unbroken, PackedStringArray(), "the one that stayed broke off while the player was away")
	assert_eq(stray, PackedStringArray(), "nobody crossed the gate's plane but through the player's opening")
	assert_eq(gate.missed, missed_before, "no miss")
	assert_gte(crossing_deg.size(), 3, "the player and both followers crossed into the mouth: %s" % [crossing_deg])
	for deg: float in crossing_deg:
		assert_lt(deg, GateFacing.JUMP_FACING_DEG, "every crossing within 5 degrees (Q14): %s" % [crossing_deg])
	assert_false(wing.leader_away, "the player is back: the wing rejoins")
	for c: Combatant in wingmen:
		assert_true(c.ship.visible and not wing.is_away(c) and not c.driver.in_passage, "%s flies again" % c.display_name)


func test_gate_approach_brings_the_wing_along() -> void:
	await _start()
	var basis: Basis = main.ship.global_basis
	var mate: Combatant = _wingman(1, main.ship.global_position + basis.x * 30000.0, -basis.z)
	assert_true(DebugConsole.registry.execute("gate approach 2")[0].ok)
	await _ticks(2)
	assert_lt(mate.ship.global_position.distance_to(main.ship.global_position), 500.0, "the wingman came along in formation")


# Two that raced past the gate to catch up with the player: the one just behind it comes round and goes through, the one still flying off
# could not make it, so the vortex is not held open for it.
func test_one_behind_the_gate_comes_round_and_one_racing_away_is_not_waited_for() -> void:
	await _start()
	assert_true(DebugConsole.registry.execute("gate approach %s" % APPROACH_KM)[0].ok)
	await _ticks(5)
	var into: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var near: Combatant = _wingman(1, gate.to_global(Vector3(300.0, 0.0, 250.0)), -into)
	var far: Combatant = _wingman(2, gate.to_global(Vector3(-500.0, 0.0, 2700.0)), into)
	assert_true(DebugConsole.registry.execute("wing order form")[0].ok)
	far.ship.linear_velocity = main.world.rest_velocity() + into * 260.0
	var rest: Vector3 = main.world.rest_velocity()
	assert_lt(GateWingJump.way_in_s(near.ship, gate, rest), GateJump.FOLLOW_WINDOW_S)
	assert_gt(GateWingJump.way_in_s(far.ship, gate, rest), 1.3 * GateJump.FOLLOW_WINDOW_S)
	assert_eq(main.gates.start_jump(gate), "")
	assert_true(await _until(func() -> bool: return not main.gates.jump.is_active(), 60 * 150), "out and back")
	assert_eq(main.gates.jump.completed, 1)
	assert_eq(main.gates.wing_jump.carried, 1, "the near one went through and came out")


# The hold runs out with two still outside: the one lining up beside the axis comes along under the black, the one far out stays.
func test_one_still_lining_up_as_the_hold_runs_out_comes_along_and_one_far_out_stays() -> void:
	await _start()
	assert_true(DebugConsole.registry.execute("gate approach %s" % APPROACH_KM)[0].ok)
	await _ticks(5)
	var into: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	var near: Combatant = _wingman(1, gate.to_global(Vector3(-500.0, 400.0, -1500.0)), into)
	var far: Combatant = _wingman(2, gate.to_global(Vector3(500.0, 400.0, -1500.0)), into)
	assert_true(DebugConsole.registry.execute("wing order form")[0].ok)
	assert_eq(main.gates.start_jump(gate), "")
	var kept_at: Dictionary[Combatant, Vector3] = {near: Vector3(-500.0, 400.0, -280.0), far: Vector3(500.0, 400.0, -7000.0)}
	var held: Callable = func() -> bool:
		if not main.gates.wing_jump._sent_all:
			return false
		for c: Combatant in kept_at:
			c.ship.reset_to(Transform3D(c.ship.global_basis, gate.to_global(kept_at[c])))
			c.ship.linear_velocity = main.world.rest_velocity()
		return main.gates.jump.state == GateJump.State.ARRIVING
	assert_true(await _until(held, 60 * 90), "the hold ran out, and the black after it")
	assert_eq(main.gates.wing_jump.away, [near] as Array[Combatant], "the near one is taken along")
	assert_eq(main.gates.wing_jump.stayed, [far] as Array[Combatant], "the far one stays")
	assert_true(await _until(func() -> bool: return not main.gates.jump.is_active(), 60 * 60), "out and back")
	assert_eq(main.gates.wing_jump.carried, 1)
	assert_true(near.ship.visible and far.ship.visible and not near.driver.in_passage and not far.driver.in_passage, "both fly on")
