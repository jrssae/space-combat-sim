extends GateQueueCase
## The line at a gate takes ships both ways by turns, loses its dead at once, and says why it holds: the player's White Star behind a ship
## that is destroyed, while ships keep asking to come out, and with a wreck beside the approach.

const SHIP: StringName = &"isa_whitestar"
const AT := Vector3(1300.0, 0.0, -1500.0)


# A slow file: runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_a_destroyed_capital_gives_its_place_up_at_once() -> void:
	await _start(SHIP, AT)
	var ahead: CapitalShip = _capital("ahead", &"ea_nova", Vector3(-2500.0, 300.0, -3600.0))
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	assert_string_starts_with(main.interactions.prompt_line(), GatePlayerLine.AHEAD_TEXT % 1)
	ahead.damageable.hull.destroyed = true  # its wreck stays where it is
	await _ticks(20)
	assert_true(is_instance_valid(ahead) and ahead.is_visible_in_tree(), "the wreck is still there")
	assert_true(gate.traffic.entry_of(ahead).is_empty(), "but out of the line")
	assert_eq(main.interactions.prompt_line(), GatePlayerLine.CLEARED_TEXT)


func test_the_player_goes_between_ships_that_keep_coming_out() -> void:
	await _start(SHIP, AT)
	var out: Array[int] = [0]
	var ask: Callable = func() -> void: gate.traffic.ask_arrival(func() -> void: out[0] += 1)
	ask.call()
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	assert_string_ends_with(main.interactions.prompt_line(), GatePlayerLine.COMING_OUT_TEXT)
	var next: Array[float] = [SimClock.now() + 6.0]
	var t0: float = SimClock.now()
	var cleared_s: Array[float] = [-1.0]
	await _fly(300.0, func() -> bool:
		if SimClock.now() >= next[0] and gate.pending_arrivals() == 0:
			next[0] = SimClock.now() + 6.0
			ask.call()  # there is always one more on its way out
		if cleared_s[0] < 0.0 and main.interactions.prompt_line() == GatePlayerLine.CLEARED_TEXT:
			cleared_s[0] = SimClock.now() - t0
		return main.gates.jump.completed > 0)
	gut.p("cleared after %.0f s, %d came out" % [cleared_s[0], out[0]])
	assert_gt(out[0], 0)
	assert_between(cleared_s[0], 0.0, 60.0, "the player's turn comes after one opening")
	assert_eq(main.gates.jump.completed, 1, main.gates.jump.ended_why)
	assert_eq(broken.size(), 0, str(broken))


func test_an_arrival_that_cannot_come_out_lets_the_line_go_on() -> void:
	await _start(SHIP, AT)
	var idle: Ship = _freighter("idle", Vector3(0.0, 0.0, -2300.0), 0.0)
	gate.traffic.cancel(idle)
	idle.freeze = true  # it lies in front of the gate: nobody comes out into it
	gate.traffic.ask_arrival(func() -> void: pass)
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	var t0: float = SimClock.now()
	await _fly(100.0, func() -> bool: return main.interactions.prompt_line() == GatePlayerLine.CLEARED_TEXT)
	assert_lt(SimClock.now() - t0, 60.0, "the player does not wait as long as the arrival may")


func test_a_ship_held_by_a_hull_in_its_way_is_told_and_takes_another_place() -> void:
	await _start(SHIP, AT)
	var wreck: CapitalShip = _capital("wreck", &"ea_nova", Vector3(900.0, 0.0, -1100.0))
	gate.traffic.cancel(wreck)
	wreck.damageable.hull.destroyed = true
	wreck.freeze = true
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(20)
	assert_string_ends_with(main.interactions.prompt_line(), GatePlayerLine.WRECK_TEXT)
	await _fly(200.0, func() -> bool: return main.gates.jump.completed > 0)
	assert_eq(main.gates.jump.completed, 1, main.gates.jump.ended_why)
	assert_eq(lost.size(), 0, str(lost))


# The player jumps and comes back while a freighter waits to come out: `stays` stops its ship where it is set free, in front of the gate.
func _comes_back_before_another(stays: bool, limit_s: float) -> Ship:
	await _start(&"starfury_mk1", Vector3(0.0, 0.0, -900.0))
	_aside = true  # the rig would fly the player off as soon as it is back
	assert_eq(main.gates.start_jump(), "")
	await _fly(200.0, func() -> bool: return crossed.has("player"))
	var out: Array[Ship] = []
	main.services.ensure_free(FREIGHTER, 1)
	gate.traffic.ask_arrival(func() -> void:
		var at: Transform3D = gate.arrival_transform()
		var brain: AiPilot = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(FREIGHTER), main.world.to_universe(at.origin), 3)["brain"]
		var route := Route.new()
		route.add(main.world.to_universe(gate.global_transform * Vector3(0.0, 0.0, -30000.0)))
		BehaviourFollowPath.attach(brain, route)
		var c: Combatant = main.ships.acquire("late", main.world.to_universe(at.origin), at.basis, gate.arrival_velocity() + main.world.rest_velocity(), brain, FREIGHTER)
		c.ship.tier_exempt = true
		_watch("late", c.ship, c.damageable)
		gate.bring_through(c.ship)
		out.append(c.ship))
	await _fly(60.0, func() -> bool: return main.gates.jump.completed > 0)
	assert_eq(main.gates.jump.completed, 1, main.gates.jump.ended_why)
	assert_eq(out.size(), 0, "nobody comes out on the player's heels")
	assert_eq(main.ship.targeting.selected_id(), 0, "the gate is no longer its target")
	least_m = INF
	gut.p("back at %s" % gate.local_of(main.ship.global_position))
	if stays:
		main.ship.reset_to(main.ship.global_transform)
		main.ship.freeze = true
	await _fly(15.0)
	assert_eq(out.size(), 0, "nor while it is still in front of the gate")
	if not stays:
		main.ship.reset_to(Transform3D(main.ship.global_basis, gate.global_transform * Vector3(400.0, 300.0, -1500.0)))
	await _fly(limit_s, func() -> bool: return not out.is_empty())
	assert_eq(out.size(), 1)
	await _fly(60.0)
	gut.p("least room %.0f m (%s), the player at %s" % [least_m, least_who, gate.local_of(main.ship.global_position)])
	assert_gt(least_m, 20.0, least_who)
	assert_eq(lost.size(), 0, str(lost))
	return out[0]


func test_the_next_ship_out_waits_until_the_player_is_clear() -> void:
	await _comes_back_before_another(false, 60.0)


func test_the_next_ship_out_passes_a_player_who_stays_there() -> void:
	await _comes_back_before_another(true, GateLine.CLEAR_OUT_S + 60.0)


func test_a_starfury_settles_in_its_place_and_is_told_how_long() -> void:
	await _start(&"starfury_mk1", Vector3(200.0, 0.0, -1800.0))
	_freighter("first", Vector3(-300.0, 200.0, -5500.0), 20.0)
	await _ticks(5)
	assert_eq(main.gates.start_jump(), "")
	await _ticks(5)
	var t0: float = SimClock.now()
	var told: Array = []  # [when, the seconds told]
	var still: Array[float] = [0.0]
	var turned: Array[float] = [0.0]
	await _fly(200.0, func() -> bool:
		var line: String = main.interactions.prompt_line()
		if line == GatePlayerLine.CLEARED_TEXT:
			return true
		if line.contains("ABOUT") and (told.is_empty() or SimClock.now() - float(told[-1][0]) >= 5.0):
			told.append([snappedf(SimClock.now() - t0, 0.1), line.get_slice("ABOUT ", 1).to_int()])
		if SimClock.now() - t0 > 40.0:
			still[0] = maxf(still[0], main.ship.linear_velocity.distance_to(main.world.rest_velocity()))
			turned[0] = maxf(turned[0], main.ship.angular_velocity.length())
		return false)
	var took: float = SimClock.now() - t0
	gut.p("held %.0f s, told %s, moving %.2f m/s and turning %.3f rad/s at most after 40 s" % [took, told, still[0], turned[0]])
	assert_gt(took, 45.0, "long enough to see it settle")
	assert_lt(turned[0], 0.05, "it lies still")
	assert_lt(still[0], 1.5)
	assert_gt(told.size(), 2)
	for row: Array in told:
		assert_almost_eq(float(row[0]) + float(row[1]), took, 30.0, "told %d s after %.0f s" % [row[1], row[0]])
