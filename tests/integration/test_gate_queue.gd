extends GateQueueCase
## One group at a time has the way into a gate, in the order they came into line: the player's Omega and White Star among
## freighters, a liner and an AI capital that ask before and after it. Whoever is cleared is never overtaken nor rammed, and
## everybody else waits clear of it.

const ROOM_M: float = 30.0


# A slow file: runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


# Until everybody but the player is through and its jump is over, or `limit_s`.
func _until_done(limit_s: float) -> void:
	await _fly(limit_s, func() -> bool: return bodies.size() == 1 and not main.gates.jump.is_active() or not lost.is_empty())
	gut.p("crossed %s, least room %.0f m (%s), lost %s, %d missed, jump: %s" % [crossed, least_m, least_who, lost, gate.missed,
			main.gates.jump.ended_why])
	assert_eq(lost.size(), 0, "nobody rammed: %s" % lost)
	assert_gt(least_m, ROOM_M, "room between any two hulls: %s" % least_who)
	assert_eq(broken.size(), 0, "one at a time: %s" % broken)
	assert_eq(main.gates.jump.completed, 1, main.gates.jump.ended_why)
	assert_eq(gate.missed, 0)


func test_an_omega_that_asks_first_goes_first() -> void:
	await _start(&"ea_omega", Vector3(500.0, 0.0, -1700.0))
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	assert_eq(main.interactions.prompt_line(), GatePlayerLine.CLEARED_TEXT)
	_freighter("first", Vector3(-900.0, 200.0, -3400.0))
	_freighter("second", Vector3(700.0, -300.0, -4200.0), 60.0, &"skylark_transport")
	_capital("nova", &"ea_nova", Vector3(-1800.0, 300.0, -4500.0), 20.0)
	await _until_done(450.0)
	assert_eq(crossed, PackedStringArray(["player", "first", "second", "nova"]))


func test_an_omega_that_asks_last_goes_last() -> void:
	await _start(&"ea_omega", Vector3(800.0, 0.0, -1700.0))
	_freighter("first", Vector3(-900.0, 200.0, -3400.0))
	_freighter("second", Vector3(700.0, -300.0, -4200.0), 60.0, &"skylark_transport")
	_capital("nova", &"ea_nova", Vector3(-1800.0, 300.0, -4500.0), 20.0)
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	assert_string_starts_with(main.interactions.prompt_line(), GatePlayerLine.AHEAD_TEXT % 3)
	assert_false(main.gates.skip_offered(), "no skip past the others")
	assert_true(main.gates.abort_offered())
	await _until_done(560.0)
	assert_eq(crossed, PackedStringArray(["first", "second", "nova", "player"]))
	assert_gt(told_closing, 0, "the player was told the jump point closes, in seconds that make sense")


func test_a_white_star_takes_its_turn_among_freighters_and_a_nova() -> void:
	await _start(&"isa_whitestar", Vector3(300.0, 0.0, -1800.0))
	_freighter("first", Vector3(-900.0, 200.0, -3400.0))
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	assert_string_starts_with(main.interactions.prompt_line(), GatePlayerLine.AHEAD_TEXT % 1)
	_capital("nova", &"ea_nova", Vector3(-1800.0, 300.0, -4500.0), 20.0)
	_freighter("second", Vector3(100.0, 0.0, -5200.0))
	await _until_done(560.0)
	assert_eq(crossed, PackedStringArray(["first", "player", "nova", "second"]))


func test_a_liner_on_its_way_out_waits_for_the_omega() -> void:
	await _start(&"ea_omega", Vector3(500.0, 0.0, -1700.0))
	assert_eq(main.traffic.liners.start(0.0, true), "")
	await _ticks(60)
	var liner: CapitalShip = main.traffic.liners.visits[0].ship
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)  # in line before the liner, which takes its number from far out
	liner.global_transform = Transform3D(main.ship.global_basis, gate.global_transform * Vector3(300.0, 0.0, -6500.0))
	_watch("liner", liner, liner.damageable)
	liner.tree_exiting.connect(func() -> void: bodies.erase("liner"))
	await _until_done(450.0)
	assert_eq(crossed, PackedStringArray(["player", "liner"]))


func test_a_ship_that_misses_goes_to_the_back_of_the_line_and_round_the_outside() -> void:
	await _start(&"isa_whitestar", Vector3(1300.0, 0.0, -1500.0))
	var first: Ship = _freighter("first", Vector3(0.0, 0.0, -2000.0), 0.0, &"skylark_transport")
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	first.reset_to(Transform3D(first.global_basis, gate.global_transform * Vector3(900.0, 500.0, -20.0)))
	first.linear_velocity = main.world.rest_velocity() + gate.global_basis.z * 60.0  # past the plane, beside the mouth
	await _fly(5.0)
	assert_eq(gate.missed, 1)
	assert_eq(gate.traffic.instruction_of(first), TrafficControl.HOLD)
	assert_eq(main.interactions.prompt_line(), GatePlayerLine.CLEARED_TEXT, "the player's turn")
	var inside: Array[bool] = [false]
	await _fly(400.0, func() -> bool:
		var at: Vector3 = gate.local_of(first.global_position) if is_instance_valid(first) else Vector3.INF
		inside[0] = inside[0] or bodies.has("first") and at.z > 50.0 and at.z < Jumpgate.DEFAULT_BACK_Z_M \
				and not VortexTransits.of(main.world).is_passing(first) and Vector2(at.x, at.y).length() < GateAutopilot.INSIDE_ARMS_M
		return bodies.size() == 1 and not main.gates.jump.is_active() or not lost.is_empty())
	assert_false(inside[0], "never back between the arms")
	assert_eq(lost.size(), 0, str(lost))
	assert_eq(crossed, PackedStringArray(["first", "player", "first"]), "past the plane, then again when its turn comes")
	assert_eq(gate.missed, 1, "through at the second try: the vortex stays open for a ship that starts from rest")
	assert_eq(broken.size(), 0, str(broken))


func test_a_ship_that_cannot_move_gives_its_turn_up() -> void:
	await _start(&"isa_whitestar", Vector3(1300.0, 0.0, -1500.0))
	var stuck: CapitalShip = _capital("stuck", &"ea_nova", Vector3(-2500.0, 0.0, -2600.0))
	stuck.freeze = true
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	assert_string_starts_with(main.interactions.prompt_line(), GatePlayerLine.AHEAD_TEXT % 1)
	var line: GateLine = (gate.traffic.rules as GateTraffic).line
	await _fly(GateLine.TURN_S + 200.0, func() -> bool: return line.ran_out > 0)
	assert_eq(line.ran_out, 1)
	await _fly(120.0, func() -> bool: return main.gates.jump.completed > 0)
	assert_eq(main.gates.jump.completed, 1, "it went in its stead")
	assert_eq(broken.size(), 0, str(broken))


func test_an_arrival_waits_for_a_cleared_capital_and_comes_out_after_it() -> void:
	await _start(&"ea_omega", Vector3(100.0, 0.0, -1700.0))
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	var out: Array[float] = [-1.0]
	gate.traffic.ask_arrival(func() -> void: out[0] = SimClock.now())
	await _fly(200.0, func() -> bool: return crossed.has("player") or out[0] >= 0.0)
	assert_eq(out[0], -1.0, "nobody comes out onto the run-in")
	await _fly(60.0, func() -> bool: return main.gates.jump.completed > 0)
	assert_eq(out[0], -1.0, "nor onto the player, who has only just come out of the same opening")
	await _fly(120.0, func() -> bool: return out[0] >= 0.0)
	assert_gt(out[0], 0.0, "it comes out once the way is clear")
	assert_eq(broken.size(), 0, str(broken))
	assert_eq(lost.size(), 0, str(lost))


func test_the_places_leave_every_hull_its_way_in() -> void:
	await _start(&"ea_omega", Vector3(0.0, 0.0, -9000.0))
	var line: GateLine = (gate.traffic.rules as GateTraffic).line
	var ships: Array[Node3D] = [_capital("omega", &"ea_omega", Vector3(400.0, 0.0, -2500.0))]
	ships.append(_capital("nova", &"ea_nova", Vector3(600.0, 0.0, -4600.0)))
	ships.append(_freighter("a", Vector3(300.0, 0.0, -6000.0)))
	ships.append(_freighter("b", Vector3(350.0, 200.0, -6300.0)))
	await _fly(1.0)
	var at: Array[Vector3] = []
	for ship: Node3D in ships.slice(1):
		at.append(line.place_of(gate.traffic, gate.traffic.entry_of(ship)))
	for i: int in at.size():
		assert_gte(Vector2(at[i].x, at[i].y).length(), GateTraffic.HOLD_SIDE_M - 1.0, "beside the approach: %s" % at[i])
		for k: int in i:
			assert_gt(at[i].distance_to(at[k]), GateLine.reach_m(ships[i + 1]) + GateLine.reach_m(ships[k + 1]) + GateLine.ROOM_M)
