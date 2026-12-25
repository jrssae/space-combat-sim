extends StrikeCarrierCase
## A raiders' strike carrier calls its six fighters back to its pads all at once and launches them again, three times over: at
## rest, under way, and turning hard as they come in.


func test_all_six_come_back_and_go_out_again_three_times_over() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var dock: CarrierDock = cap.pads
	run.options["recall_left"] = 0  # only the test calls its fighters home
	for k: int in 3:
		if k > 0:
			var way: Vector3 = -cap.global_basis.z if k == 1 else cap.global_basis.x
			cap.set_course(way, cap.linear_velocity + way * 60.0)
		var called: int = 0
		for body: Node3D in run.fighters:
			called += 1 if dock.recall(body as Ship) else 0
		assert_eq(called, 6, "round %d: each has a pad to come to" % k)
		await _fly(240.0, func() -> bool: return dock.docked_count() == 6)
		assert_eq([dock.docked_count(), dock.returning_count()], [6, 0], "round %d: all six on their pads" % k)
		assert_eq(dock.launch_all(), 6)
		await _fly(60.0, func() -> bool: return dock.docked_count() == 0 and dock.busy_count() == 0)
		assert_eq(dock.docked_count(), 0, "round %d: all out again" % k)
