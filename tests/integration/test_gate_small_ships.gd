extends GateQueueCase
## Small ships at a gate keep off each other: one on its way in goes round a ship that strayed there, a convoy's freighters cross on
## the way to their waiting places without touching, and arrivals neither come out into each other nor into a ship in front of the gate.

const CONVOY: StringName = &"saturn_3_freighter"


# A slow file: runs with GUT_SLOW=1 (the full run and CI), skipped in focused runs.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


# The scene with the player well out of the way.
func _scene() -> void:
	await _start(&"starfury", Vector3(0.0, 9000.0, -4000.0))
	bodies.erase("player")


# A civilian that lies at `local` without having asked the gate.
func _stray(local: Vector3) -> Ship:
	var ship: Ship = _freighter("stray", local, 0.0, &"skylark_transport")
	gate.cancel_departure(ship)
	ship.freeze = true
	return ship


func test_a_ship_on_its_way_in_goes_round_one_that_strayed_there() -> void:
	await _scene()
	var first: Ship = _freighter("first", Vector3(0.0, 0.0, -3280.0), 110.0, &"skylark_transport")  # a heavy hull could not dodge in time
	await _fly(2.0)
	assert_eq((gate.traffic.rules as GateTraffic).line.turn.label, "first", "it has the way")
	var stray: Ship = _stray(gate.local_of(first.global_position) + Vector3(0.0, 0.0, 1500.0))
	await _fly(60.0, func() -> bool: return crossed.has("first") or not lost.is_empty())
	gut.p("least room %.0f m (%s)" % [least_m, least_who])
	assert_eq(lost.size(), 0, str(lost))
	assert_gt(least_m, 0.0, "they never touch: %s" % least_who)
	stray.freeze = false
	stray.reset_to(Transform3D(stray.global_basis, gate.global_transform * Vector3(4000.0, 0.0, -4000.0)))
	await _fly(120.0, func() -> bool: return crossed.has("first"))
	assert_true(crossed.has("first"), "and it still gets in")


func test_two_arrivals_come_out_one_after_the_other() -> void:
	await _scene()
	var out: Array[float] = []
	var openings: Array[int] = []
	for k: int in 2:
		gate.traffic.ask_arrival(func() -> void:
			out.append(SimClock.now())
			openings.append(gate.vortex.openings))
		await _fly(0.5)
	await _fly(60.0, func() -> bool: return out.size() == 2)
	assert_eq(out.size(), 2)
	assert_gte(out[1] - out[0], GateTraffic.ARRIVAL_GAP_S - 0.1, "the first has flown clear")
	assert_eq(openings[0], openings[1], "through the one opening")


func test_an_arrival_waits_for_a_ship_that_lies_in_front_of_the_gate() -> void:
	await _scene()
	var stray: Ship = _stray(Vector3(30.0, 0.0, -800.0))
	var out: Array[bool] = [false]
	gate.traffic.ask_arrival(func() -> void: out[0] = true)
	await _fly(30.0, func() -> bool: return out[0])
	assert_false(out[0], "not into it")
	stray.freeze = false
	stray.reset_to(Transform3D(stray.global_basis, gate.global_transform * Vector3(1500.0, 0.0, -800.0)))
	await _fly(30.0, func() -> bool: return out[0])
	assert_true(out[0], "once it is out of the way")


func test_a_ship_bound_for_the_station_never_comes_back_to_the_gate() -> void:
	await _scene()
	assert_eq(main.traffic.dock(&"skylark_transport"), "")
	await _fly(60.0, func() -> bool: return main.traffic.alive_count() > 0)
	assert_eq(main.traffic.alive_count(), 1)
	var ship: Ship = main.traffic.ships()[0].ship
	var nearest_mps: Array[float] = [INF]
	await _fly(100.0, func() -> bool:
		nearest_mps[0] = minf(nearest_mps[0], -(gate.global_basis.inverse() * (ship.linear_velocity - main.world.rest_velocity())).z)
		return false)
	assert_gt(nearest_mps[0], 60.0, "it flies on outward all the time, m/s")
	assert_gt(gate.local_of(ship.global_position).length(), TrafficPlaces.AXIS_RUN_M, "past the bend by now")
