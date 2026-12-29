extends PastHullCase
## Patrols that lead dead through the middle of a big hull, or a little beside it, go round it: no pilot stops in front of it, none touches
## it and all go on, in small ships and in a big one, past a hull that lies still and past one that flies and comes about.


func test_they_fly_round_ships_and_a_station() -> void:
	for type: StringName in [&"ea_nova", &"narn_jadul", &"centauri_station"]:
		await _start_world()
		var passers: Array[Dictionary] = _all_past(_hull(type))
		await _fly(passers)
		_went_round(passers, type)
		await _end_world()


func test_they_fly_round_a_ship_that_moves_and_comes_about() -> void:
	await _start_world()
	var cap: CapitalShip = _hull(&"ea_omega", Vector3(0.0, 0.0, -40.0))
	cap.set_course(Vector3(1.2, 0.0, -1.0).normalized(), Vector3(0.0, 0.0, -40.0))
	var passers: Array[Dictionary] = _all_past(cap)
	await _fly(passers)
	_went_round(passers, "a ship under way")
	await _end_world()
