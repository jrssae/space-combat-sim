extends GateQueueCase
## Big ships and civilians in the real scene: one flown by orders slows down for a small ship ahead and has it stand aside, turns only once
## nothing is in the way of its bow and stern, comes out of the gate alone and only when its way is clear, comes in on its own lane and
## says that it leaves when it does.

const FAR := Vector3(0.0, 9000.0, -30000.0)


# A warship on orders at `local` (the gate's frame), its bow toward the gate, and nobody in line.
func _hull(label: String, type: StringName, local: Vector3) -> CapitalShip:
	var ship: CapitalShip = _capital(label, type, local)
	gate.cancel_departure(ship)
	ship.set_course(-ship.global_basis.z, main.world.rest_velocity())
	return ship


func gate_line() -> GateLine:
	return (gate.traffic.rules as GateTraffic).line


# A civilian at rest at `local`, which wants nothing.
func _drifter(label: String, local: Vector3) -> Ship:
	var ship: Ship = _freighter(label, local, 0.0)
	gate.cancel_departure(ship)
	WingBriefing.pilot_of(main.ships.combatant_of(ship)).context.route = null
	return ship


# Flies `ship` by `HullRoom` toward `heading` at `mps`, for `seconds`.
func _steam(ship: CapitalShip, heading: Vector3, mps: float, seconds: float) -> HullRoom:
	var room := HullRoom.new(ship)
	await _fly(seconds, func() -> bool:
		var rest: Vector3 = main.world.rest_velocity()
		var safe: Array[Vector3] = room.course(heading, rest + heading * mps, rest)
		ship.set_course(safe[0], safe[1])
		return false)
	return room


func test_a_passing_warship_never_touches_a_freighter_on_its_way() -> void:
	await _start(&"starfury_ally", FAR + Vector3(0.0, 6000.0, 0.0))
	var ship: CapitalShip = _hull("nova", &"ea_nova", FAR)
	var freighter: Ship = _drifter("drifter", FAR + Vector3(60.0, 20.0, 2600.0))
	await _fly(1.0)
	await _steam(ship, -ship.global_basis.z, 40.0, 100.0)
	assert_eq(lost, PackedStringArray())
	assert_gt(least_m, 100.0, least_who)
	assert_gt(gate.local_of(ship.global_position).z, FAR.z + 1500.0, "and it went on")
	assert_gt(Vector2(gate.local_of(freighter.global_position).x, gate.local_of(freighter.global_position).y - FAR.y).length(), 400.0, "the freighter made room")


func test_a_turn_waits_for_a_freighter_in_its_sweep() -> void:
	await _start(&"starfury_ally", FAR + Vector3(0.0, 6000.0, 0.0))
	var ship: CapitalShip = _hull("nova", &"ea_nova", FAR)
	_drifter("drifter", FAR + Vector3(650.0, 0.0, 200.0))
	await _fly(1.0)
	var room := HullRoom.new(ship)
	var rest: Vector3 = main.world.rest_velocity()
	var about: Vector3 = ship.global_basis.z.rotated(ship.global_basis.y, 0.1)
	assert_true(room.course(about, rest, rest)[0].is_equal_approx(-ship.global_basis.z.normalized()), "it holds its bow")
	assert_true(room.turn_waits)
	await _steam(ship, about, 0.0, 200.0)
	assert_eq(lost, PackedStringArray())
	assert_gt(least_m, 50.0, least_who)
	assert_gt((-ship.global_basis.z).dot(about), 0.95, "then it turned")


func test_a_big_ship_comes_out_alone_when_its_way_is_clear() -> void:
	await _start(&"starfury_ally", FAR)
	var drifter: Ship = _drifter("drifter", Vector3(0.0, 0.0, -2500.0))
	var out: Array[String] = []
	var openings: Array[int] = []
	gate.traffic.ask_big_arrival(func() -> void:
		out.append("big")
		openings.append(gate.vortex.openings), BigLane.first_leg(Vector3(0.0, 0.0, -7000.0)), 800.0, "big")
	gate.traffic.ask_arrival(func() -> void:
		out.append("small")
		openings.append(gate.vortex.openings), false, "small")
	var looks: int = gate_line().way_out_looks
	var t0: float = SimClock.now()
	await _fly(20.0)
	assert_eq(out, [] as Array[String], "somebody is in the way")
	assert_between(gate_line().way_out_looks - looks, 20, ceili((SimClock.now() - t0) / GateLine.LOOK_S) + 1, "looked at every LOOK_S, not every tick")
	main.ships.release(main.ships.combatant_of(drifter))
	bodies.erase("drifter")
	await _fly(120.0, func() -> bool: return out.size() == 2)
	assert_eq(out, ["big", "small"] as Array[String])
	assert_ne(openings[0], openings[-1], "each out of its own opening")


func test_a_way_out_seen_clear_is_looked_at_again_before_the_gate_opens() -> void:
	await _start(&"starfury_ally", FAR)
	var drifter: Ship = _drifter("drifter", FAR + Vector3(0.0, 5000.0, 0.0))
	var line: GateLine = gate_line()
	assert_false(line.way_out_taken(gate.traffic), "nobody before the gate")
	drifter.global_position = gate.global_transform * Vector3(0.0, 0.0, -1500.0)
	assert_true(line.way_out_taken(gate.traffic), "a ship that lies there a moment later is seen at once: the gate could open on the answer")
	var looks: int = line.way_out_looks
	assert_true(line.way_out_taken(gate.traffic))
	assert_eq(line.way_out_looks, looks, "one that lies there is looked for again after LOOK_S")


func test_a_warship_says_that_it_leaves_when_it_does() -> void:
	await _start(&"starfury_ally", FAR)
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	var ship: CapitalShip = _hull("nova", &"ea_nova", BigLane.way_out(BigLane.WARSHIP_M, 9000.0))
	var at: Dictionary[String, float] = {}
	brains.jump_called.connect(func(_s: CapitalShip, _via: StringName) -> void: at["wants"] = SimClock.now())
	brains.calls.jumping.connect(func(_s: CapitalShip, _via: StringName) -> void: at["goes"] = SimClock.now())
	brains.withdrew.connect(func(_s: CapitalShip, _via: StringName) -> void: at["gone"] = SimClock.now())
	await _fly(1.0)
	ship.release_helm()
	main.capital_orders.last_line = ""
	SimCore.for_tree(get_tree()).core.capital_set_orders(ship.get_instance_id(), 0, 0, false, true)
	await _fly(20.0)
	assert_true(at.has("wants") and not at.has("goes"), "on its way, and says nothing yet: %s" % at)
	assert_eq(main.capital_orders.last_line, "")
	await _fly(400.0, func() -> bool: return at.has("gone"))
	assert_true(at.has("gone"), "it is through")
	assert_string_contains(main.capital_orders.last_line, "entering the gate now")
	assert_between(float(at.get("gone", INF)) - float(at.get("goes", -INF)), 5.0, 35.0, "through within half a minute of the call")
	assert_eq(gate.missed, 0)
