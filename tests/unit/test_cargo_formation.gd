extends "res://tests/unit/cargo_job_rig.gd"
## Blocks that hang together leave together (`CargoFormation`, `CargoFerryJob`), at the reference station's cargo bay with its doors:
## which blocks may, how a Saturn 8's eight boxes are taken hold of at the same time and carried as they hung through one opening of
## the doors, loading the same in reverse, with any number of cargo pods, and what an abort or a raid in the middle does. No block or
## pod comes too near another anywhere on the way.


func _job(hull: String, loading: bool) -> CargoFerryJob:
	_reset()
	var job := CargoFerryJob.create(_plan(hull), loading)
	job.gate = CargoDoorGate.for_bay(bay)
	job.steps_gate = true
	job.berth()
	return job


func test_blocks_whose_pods_can_all_take_hold_at_once_go_together() -> void:
	for hull: String in ["saturn_3_freighter", "saturn_4_transport", "saturn_4_tanker", "saturn_8_transport", "saturn_8_tanker"]:
		var plan: CargoFerryPlan = _plan(hull)
		assert_true(plan.valid, plan.error)
		for a: int in plan.trips.size():
			for b: int in a:
				var label: String = "%s %s and %s" % [hull, plan.trips[b].pod_name, plan.trips[a].pod_name]
				assert_true(plan.together(b, a) and plan.together(a, b), "%s leave together" % label)
				if plan.abreast(a, b):
					continue
				# In line: they hung far enough apart to fly so, pods and all.
				assert_gt(_hung_gap(plan, b, a), plan.file_gap(b, a), "%s hang apart enough" % label)
	var spindle: CargoFerryPlan = _plan("brakiri_bokmai")
	for a: int in spindle.trips.size():
		for b: int in a:
			assert_false(spindle.together(b, a), "off a spindle, one after the other")


static func _hung_gap(plan: CargoFerryPlan, ahead: int, behind: int) -> float:
	var a: CargoTrip = plan.trips[ahead]
	var b: CargoTrip = plan.trips[behind]
	return a.centre_at(0.0).z - a.size.z * 0.5 - b.centre_at(0.0).z - b.size.z * 0.5


func test_eight_boxes_share_the_four_lanes_as_they_hung() -> void:
	var plan: CargoFerryPlan = _plan("saturn_8_transport")
	var lanes: Dictionary = {}
	for trip: CargoTrip in plan.trips:
		(lanes.get_or_add(trip.slot, []) as Array).append(trip.pod_name)
	assert_eq(lanes.size(), CargoFerryPlan.SLOTS.size())
	var pairs: Array = lanes.values()
	for pair: Array in [["pod_4l", "pod_3l"], ["pod_4r", "pod_3r"], ["pod_2l", "pod_1l"], ["pod_2r", "pod_1r"]]:
		assert_has(pairs, pair, "neighbors in line on one lane")
	var gate: CargoDoorGate = CargoDoorGate.for_bay(bay)
	assert_lt(2.0 * plan.trips[0].size.z + plan.file_gap(0, 2), gate.lane_m() - 2.0 * CargoFerryPlan.CREW_REACH_M, "the lane holds two")


func test_a_saturn_8s_boxes_are_taken_together_and_carried_as_they_hung_through_one_opening_of_the_doors() -> void:
	var job: CargoFerryJob = _job("saturn_8_transport", false)
	var hung := PackedFloat64Array()
	var gripped := PackedFloat64Array()
	for p: FerryPod in job.pods:
		hung.append(p.centre_z())
		gripped.append(-1.0)
	var t: Array[float] = [0.0]
	_run(job, LIMIT_S, func() -> bool:
		t[0] += DT
		for i: int in job.pods.size():
			if gripped[i] < 0.0 and job.pods[i].gripped():
				gripped[i] = t[0]
		return job.pods.any(func(p: FerryPod) -> bool: return p.moved()))
	var sorted: PackedFloat64Array = gripped.duplicate()
	sorted.sort()
	assert_gt(sorted[0], 0.0, "every box is held before any moves")
	assert_lt(sorted[7] - sorted[0], 10.0, "all taken within seconds of each other")
	var first_s: float = t[0]
	_run(job, LIMIT_S, func() -> bool:
		t[0] += DT
		return job.pods.all(func(p: FerryPod) -> bool: return p.moved()))
	assert_between(t[0] - first_s, 0.3, 2.5, "they come free one after another, close together")
	# To the lanes before the bay they keep the places they hung in, but for the last ones off, a few meters behind at first.
	var worst: Array[float] = [0.0]
	_run(job, LIMIT_S, func() -> bool:
		for i: int in job.pods.size():
			worst[0] = maxf(worst[0], absf((job.pods[i].centre_z() - job.pods[0].centre_z()) - (hung[i] - hung[0])))
		return job.pods[0].centre_z() > job.pods[0].trip.lane_from_z + 400.0)
	assert_lt(worst[0], 15.0, "one formation, as they hung (%.1f m off at most)" % worst[0])
	openings = 0
	_run(job, LIMIT_S)
	assert_true(job.cargo_done() and job.pods_done() == 8)
	assert_lte(openings, 1, "in through one opening of the doors")
	_assert_apart("unloading")


func test_loading_brings_the_whole_formation_out_together_the_fore_boxes_first() -> void:
	var job: CargoFerryJob = _job("saturn_8_transport", true)
	var on_s := PackedFloat64Array()
	on_s.resize(8)
	var t: Array[float] = [0.0]
	var out: Array[int] = [0]
	_run(job, LIMIT_S, func() -> bool:
		t[0] += DT
		var now: int = 0
		for i: int in 8:
			var p: FerryPod = job.pods[i]
			if not p.done():
				on_s[i] = t[0]
			now += 1 if not p.inside_wall() and not p.done() else 0
		out[0] = maxi(out[0], now)
		return job.cargo_done())
	assert_eq(job.pods_done(), 8)
	assert_eq(out[0], 8, "all eight out of the wall at once")
	assert_eq(openings, 1, "out through one opening of the doors")
	for i: int in 6:
		assert_lte(on_s[i], on_s[i + 2] + 1.0, "%s is on no later than the one aft of it" % job.pods[i].trip.pod_name)
	assert_lt(on_s[7] - on_s[0], 20.0, "all on within seconds of each other")
	_run(job, LIMIT_S, func() -> bool: return job.crew_inside())
	assert_true(job.crew_inside(), "and the pods fly home")
	_assert_apart("loading")


func test_a_part_of_the_load_flies_as_a_formation_too() -> void:
	var plan: CargoFerryPlan = _plan("saturn_8_transport")
	for loading: bool in [false, true]:
		_reset()
		var job := CargoFerryJob.create(plan, loading, PackedStringArray(["pod_4l", "pod_3l", "pod_4r"]))
		job.gate = CargoDoorGate.for_bay(bay)
		job.steps_gate = true
		job.berth()
		_run(job, LIMIT_S)
		assert_eq(job.pods_done(), 3)
		_assert_apart("three boxes")


func test_an_abort_in_the_middle_takes_every_box_back_in_order() -> void:
	for loading: bool in [false, true]:
		# On the way; and as the formation passes the doors, some behind them and some not.
		for part: float in [0.35, 0.9]:
			var job: CargoFerryJob = _job("saturn_8_transport", loading)
			var lead: FerryPod = job.pods[0]
			var at: float = lead.trip.carry.length_m * (1.0 - part if loading else part)
			var label: String = "%s aborted at %.0f m" % ["loading" if loading else "unloading", at]
			_run(job, LIMIT_S, func() -> bool: return lead.s <= at if loading else lead.s >= at)
			job.abort()
			_run(job, LIMIT_S, func() -> bool: return job.cargo_done() and job.crew_inside())
			assert_true(job.cargo_done() and job.crew_inside(), "%s: over, the pods home" % label)
			assert_eq(job.pods_done(), 0, "%s: none delivered" % label)
			for p: FerryPod in job.pods:
				assert_true(p.in_bay() if loading else p.aboard(), "%s: %s back where it came from" % [label, p.trip.pod_name])
			_assert_apart(label)


func test_a_raid_in_the_middle_sends_the_pods_home_and_the_formation_carries_on_after_it() -> void:
	for hull: String in ["saturn_8_transport", "saturn_8_tanker"]:
		for loading: bool in [false, true]:
			# On the way, and with the first ones past where a pod may still let go.
			for part: float in [0.3, 0.8]:
				var job: CargoFerryJob = _job(hull, loading)
				var lead: FerryPod = job.pods[0]
				var at: float = lead.trip.carry.length_m * (1.0 - part if loading else part)
				var label: String = "%s %s raided at %.0f m" % [hull, "loading" if loading else "unloading", at]
				_run(job, LIMIT_S, func() -> bool: return lead.s <= at if loading else lead.s >= at)
				var hidden: Callable = func() -> bool: return not job.crew.any(func(m: CargoPodMotion) -> bool: return m.is_visible())
				_run(job, 200.0, hidden, true)
				assert_true(hidden.call(), "%s: every pod inside" % label)
				_run(job, LIMIT_S, func() -> bool: return job.cargo_done() and job.crew_inside())
				assert_eq(job.pods_done(), job.pods.size(), "%s: every block carried in the end" % label)
				_assert_apart(label)


# A raid of `raid_s` from `at_s` into the job, then an abort if `then_abort`; everything stays apart and ends in order.
func _raided(hull: String, loading: bool, at_s: float, raid_s: float, then_abort: bool = false) -> CargoFerryJob:
	var job: CargoFerryJob = _job(hull, loading)
	var never: Callable = func() -> bool: return false
	_run(job, at_s, never)
	assert_false(job.cargo_done(), "%s: raided at work" % hull)
	_run(job, raid_s, never, true)
	if then_abort:
		job.abort()
	return job


func test_a_pod_hurrying_home_in_a_short_raid_stays_behind_the_box_carried_in_ahead_of_it() -> void:
	# The boxes past the point where a pod may let go are carried on in; the pods of those behind them come home on the same lanes.
	for at_s: float in [221.0, 233.0, 239.0, 247.0]:
		var job: CargoFerryJob = _raided("saturn_8_transport", false, at_s, 12.0)
		_run(job, LIMIT_S)
		assert_eq(job.pods_done(), 8, "raided at %.0f s: every box in after it" % at_s)
		_assert_apart("unloading, raided at %.0f s" % at_s)
	var load: CargoFerryJob = _raided("saturn_8_transport", true, 65.0, 15.0, true)
	_run(load, LIMIT_S, func() -> bool: return load.cargo_done() and load.crew_inside())
	assert_true(load.cargo_done() and load.crew_inside(), "loading, aborted after a raid: the pods home")
	_assert_apart("loading, raided and aborted")


func test_two_pods_ready_at_once_on_one_lane_leave_the_wall_one_behind_the_other() -> void:
	# After a raid the pods of blocks in line are ready together, back to where each let its block go.
	for raid: Array in [["saturn_8_tanker", 150.0], ["saturn_8_tanker", 154.0], ["saturn_8_transport", 136.0]]:
		var job: CargoFerryJob = _raided(raid[0], false, raid[1], 12.0)
		var least: Array[float] = [INF]
		_run(job, 400.0, func() -> bool:
			for a: CargoPodMotion in job.crew:
				for b: CargoPodMotion in job.crew:
					if a != b and a.phase == CargoPodMotion.Phase.OUT and b.phase == CargoPodMotion.Phase.OUT and a.position.z > job.gate.plane_z:
						least[0] = minf(least[0], a.position.distance_to(b.position))
			return job.cargo_done())
		assert_gte(least[0], CRAFT_GAP_M, "%s raided at %.0f s: %.1f m apart behind the doors" % [raid[0], raid[1], least[0]])
