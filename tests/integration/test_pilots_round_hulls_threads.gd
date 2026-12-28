extends PastHullCase
## Pilots that go round a big hull fly the same with one thread and six and threaded or delayed.


func test_they_fly_the_same_with_one_thread_and_six_and_threaded_or_delayed() -> void:
	var first: Array[int] = []
	for run: Array in [[1, &"threaded"], [6, &"threaded"], [6, &"delayed"]]:
		Settings.set_value(&"perf_threads", run[0])
		Settings.set_value(&"sim_step", run[1])
		await _start_world()
		var places: Array[int] = await _fly(_all_past(_hull(&"ea_omega")))
		await _end_world()
		if first.is_empty():
			first = places
		assert_gt(places.size(), 600)
		assert_eq(places.hash(), first.hash(), "%s: every ship's place alike each tick" % str(run))
