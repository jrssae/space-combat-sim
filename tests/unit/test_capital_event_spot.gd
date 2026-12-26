extends GutTest
## Where a capital encounter takes place: near the player, clear of what it must keep off, two sides facing each other, and out of
## sight when a fleet is simply there.

const STATION := Vector3(0, 0, -6000)


func _side(does: StringName = &"fight", arrive: StringName = &"jump") -> Dictionary:
	return {"does": does, "arrive": arrive}


func _find(sides: Array[Dictionary], keep_off: Array[Dictionary], index: int) -> Array[Dictionary]:
	return CapitalEventSpot.find(sides, 8000.0, Vector3.ZERO, Vector3.FORWARD, func(salt: int) -> float:
		return CapitalEventData.unit(5, index, salt), keep_off)


func test_an_enemy_finds_a_place_far_from_the_station_beside_the_player() -> void:
	for index: int in 40:
		var places: Array[Dictionary] = _find([_side()], [{"at": STATION, "m": 20000.0, "side": 0}], index)
		assert_eq(places.size(), 1, "event %d finds one" % index)
		if places.is_empty():
			continue
		var at: Vector3 = places[0]["at"]
		assert_gt(at.distance_to(STATION), 20000.0)
		assert_between(at.length(), CapitalEventSpot.RANGE_M.x - 1.0, CapitalEventSpot.FAR_M + 1.0)
		assert_gt((places[0]["forward"] as Vector3).dot(-at.normalized()), 0.99, "it comes for the player")


func test_two_sides_face_each_other_and_only_the_enemy_keeps_far_off() -> void:
	for index: int in 40:
		var places: Array[Dictionary] = _find([_side(), _side()], [{"at": STATION, "m": 9000.0, "side": 0}, {"at": STATION, "m": 20000.0, "side": 1}],
				index)
		assert_eq(places.size(), 2, "event %d finds one" % index)
		if places.is_empty():
			continue
		var way: Vector3 = (places[1]["at"] as Vector3) - (places[0]["at"] as Vector3)
		assert_almost_eq(way.length(), 8000.0, 1.0)
		assert_gt(way.normalized().dot(places[0]["forward"]), 0.999)
		assert_gt((-way).normalized().dot(places[1]["forward"]), 0.999)
		assert_gt((places[1]["at"] as Vector3).distance_to(STATION), 20000.0)


func test_a_fleet_that_is_simply_there_is_out_of_the_players_sight() -> void:
	for index: int in 40:
		for place: Dictionary in _find([_side(&"stand", &"placed")], [], index):
			assert_lt((place["at"] as Vector3).normalized().dot(Vector3.FORWARD), CapitalEventSpot.UNSEEN_COS + 0.01)


func test_nowhere_clear_is_no_place() -> void:
	assert_eq(_find([_side()], [{"at": Vector3.ZERO, "m": 60000.0}], 3), [])


func test_the_whole_way_of_a_passing_fleet_is_clear_of_the_lanes() -> void:
	var from := Vector3(30000, 0, 0)
	var to := Vector3(-30000, 0, 0)
	var found: int = 0
	for index: int in 40:
		var side: Dictionary = _side(&"pass").merged({"way_m": 12000.0})
		for place: Dictionary in _find([side], [{"at": from, "to": to, "m": 3500.0}], index):
			found += 1
			for k: int in 5:
				var there: Vector3 = (place["at"] as Vector3) + (place["forward"] as Vector3) * 3000.0 * float(k)
				assert_gt(there.distance_to(Geometry3D.get_closest_point_to_segment(there, from, to)), 3000.0)
	assert_gt(found, 20)
