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
