extends GutTest
## A liner's shuttles: no trip starts once the liner's stay is over, even with the station free to take one; a shuttle home
## by then stays aboard and the liner may leave.


func _aboard(trip: int) -> Dictionary:
	return {"type": &"shuttle", "leg": LinerVisit.ABOARD, "trip": trip, "wait_s": 0.0}


func test_no_trip_starts_once_the_stay_is_over() -> void:
	var shuttles := LinerShuttles.new([] as Array[LinerVisit], Callable(), Callable(), Callable())
	var visit := LinerVisit.new()
	visit.stay_s = 60.0
	for held_s: float in [60.0, 61.0, 600.0]:
		visit.held_s = held_s
		for trip: int in [0, 1]:
			var s: Dictionary = _aboard(trip)
			# Services stay null: asking the bay for a launch here would fail the test.
			shuttles.step(visit, s, 0.5, null, false, func() -> bool: return true, func() -> bool: return false)
			assert_eq(s["leg"], LinerVisit.ABOARD, "held %.0f s of a 60 s stay, trip %d: it stays aboard" % [held_s, trip + 1])
			assert_eq(int(s["trip"]), trip, "and no trip is counted")
	assert_eq(shuttles.trips_flown, 0)
