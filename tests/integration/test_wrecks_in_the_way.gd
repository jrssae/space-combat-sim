extends GateQueueCase
## A wreck in the way of a big ship that flies by orders: it goes past one ahead, gets away from one it lies against, looks for its own
## run in where none lies, a fleet's own lost ship counts too, and the next event keeps off it.

const FAR := Vector3(0.0, 9000.0, -30000.0)


# A warship on orders at `local` (the gate's frame), its bow toward the gate, turned by `yaw_deg`.
func _hull(label: String, type: StringName, local: Vector3, yaw_deg: float = 0.0) -> CapitalShip:
	var ship: CapitalShip = _capital(label, type, local)
	gate.cancel_departure(ship)
	ship.global_basis = ship.global_basis.rotated(ship.global_basis.y.normalized(), deg_to_rad(yaw_deg))
	ship.set_course(-ship.global_basis.z, main.world.rest_velocity())
	return ship


func _wreck(label: String, local: Vector3, yaw_deg: float = 0.0) -> CapitalShip:
	var ship: CapitalShip = _hull(label, &"ea_hyperion", local, yaw_deg)
	ship.scuttle()
	assert_true(ship.is_hulk())
	return ship


# Flies `ship` by `room` toward `heading` at `mps`, for `seconds` or until `done`.
func _steam(ship: CapitalShip, room: HullRoom, heading: Vector3, mps: float, seconds: float, done: Callable = Callable()) -> void:
	await _fly(seconds, func() -> bool:
		var rest: Vector3 = main.world.rest_velocity()
		var safe: Array[Vector3] = room.course(heading, rest + heading * mps, rest)
		ship.set_course(safe[0], safe[1])
		return done.is_valid() and bool(done.call()))


func test_a_passing_warship_goes_past_a_wreck_ahead() -> void:
	await _start(&"starfury_ally", FAR + Vector3(0.0, 6000.0, 0.0))
	var ship: CapitalShip = _hull("nova", &"ea_nova", FAR)
	_wreck("wreck", FAR + Vector3(40.0, 10.0, 2600.0), 90.0)
	await _fly(1.0)
	await _steam(ship, HullRoom.new(ship), -ship.global_basis.z, 60.0, 260.0, func() -> bool: return gate.local_of(ship.global_position).z > FAR.z + 4200.0)
	assert_eq(lost, PackedStringArray())
	assert_gt(least_m, 50.0, least_who)
	assert_gt(gate.local_of(ship.global_position).z, FAR.z + 4200.0, "and it is past")


func test_a_ship_that_lies_against_a_wreck_gets_away_and_turns() -> void:
	await _start(&"starfury_ally", FAR + Vector3(0.0, 6000.0, 0.0))
	var ship: CapitalShip = _hull("nova", &"ea_nova", FAR)
	_wreck("wreck", FAR + Vector3(230.0, 0.0, 100.0))
	await _fly(1.0)
	var about: Vector3 = ship.global_basis.z.rotated(ship.global_basis.y.normalized(), 0.1)
	await _steam(ship, HullRoom.new(ship), about, 0.0, 400.0, func() -> bool: return (-ship.global_basis.z).dot(about) > 0.97)
	assert_eq(lost, PackedStringArray())
	assert_gt((-ship.global_basis.z).dot(about), 0.97, "it slid clear and turned")


func test_a_run_in_is_not_laid_through_a_wreck_even_of_the_own_fleet() -> void:
	await _start(&"starfury_ally", FAR + Vector3(0.0, 6000.0, 0.0))
	var ship: CapitalShip = _hull("nova", &"ea_nova", FAR)
	var room := HullRoom.new(ship)
	var bow: Vector3 = -ship.global_basis.z.normalized()
	assert_gt(room.clear_way(8000.0, 400.0).dot(bow), 0.999, "nobody ahead")
	var wreck: CapitalShip = _wreck("wreck", FAR + Vector3(0.0, 0.0, 3500.0))
	room.mates = [wreck]
	assert_lt(room.clear_way(8000.0, 400.0).dot(bow), 0.9, "the wreck lies on that way")
	wreck.stow()
	wreck.visible = false
	assert_gt(room.clear_way(8000.0, 400.0).dot(bow), 0.999, "one taken out of play bars nothing")


func test_the_next_events_place_keeps_off_a_wreck() -> void:
	await _start(&"starfury_ally", FAR)
	var wreck: CapitalShip = _wreck("wreck", FAR + Vector3(0.0, 0.0, 3500.0))
	var events := CapitalEncounters.new()
	autofree(events)
	events.services = main.services
	var kept: Array = events._keep_off([] as Array[Dictionary]).filter(func(each: Dictionary) -> bool:
		return (each["at"] as Vector3).distance_to(wreck.global_position) < 1.0)
	assert_eq(kept.size(), 1)
