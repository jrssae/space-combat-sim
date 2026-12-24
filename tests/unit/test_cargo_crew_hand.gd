extends "res://tests/unit/cargo_job_rig.gd"
## The small human differences of the cargo crews (`CargoCrewHand`): blocks come free one after another within a second or two, in
## another order each visit, a pod now and then takes hold at the second try, each block wanders a little about its place; all of it
## the same for the same seed. No seed makes a visit slower than one freighter's blocks took one by one, or brings two too near.

const HULLS: Array[String] = ["saturn_3_freighter", "saturn_4_transport", "saturn_4_tanker", "saturn_8_transport", "saturn_8_tanker"]
const SEEDS: int = 10
## Seconds a visit's work took before the blocks flew as one formation, unloading and loading.
const BEFORE_S: Dictionary = {"saturn_3_freighter": [304.0, 163.0], "saturn_4_transport": [311.0, 159.0],
	"saturn_4_tanker": [305.0, 155.0], "saturn_8_transport": [367.0, 210.0], "saturn_8_tanker": [358.0, 188.0]}

var plans: Dictionary = {}


func after_each() -> void:
	step_s = DT


func _seeded(hull: String, loading: bool, crew_seed: int, crafts: int = CargoFerryJob.CONVOY_MAX) -> CargoFerryJob:
	_reset()
	if not plans.has(hull):
		plans[hull] = _plan(hull)
	var job := CargoFerryJob.create(plans[hull], loading, PackedStringArray(), crafts, crew_seed)
	job.gate = CargoDoorGate.for_bay(bay)
	job.steps_gate = true
	job.berth()
	return job


# Runs `job` to its end; when each block came free (unloading) or was on the ship (loading), s.
func _moments(job: CargoFerryJob) -> Dictionary:
	var out: Dictionary = {}
	var t: Array[float] = [0.0]
	_run(job, LIMIT_S, func() -> bool:
		t[0] += step_s
		for p: FerryPod in job.pods:
			if not out.has(p.trip.pod_name) and (p.done() if job.loading else p.moved()):
				out[p.trip.pod_name] = t[0]
		return job.cargo_done())
	out["end"] = t[0]
	return out


# Every seed, both ways: the blocks' spread, the time, the distances.
func _check_seeds(hull: String) -> void:
	step_s = 0.2
	for loading: bool in [false, true]:
		var orders: Dictionary = {}
		var worst: float = 0.0
		for crew_seed: int in range(1, SEEDS + 1):
			var label: String = "%s %s, seed %d" % [hull, "loading" if loading else "unloading", crew_seed]
			var job: CargoFerryJob = _seeded(hull, loading, crew_seed)
			var at: Dictionary = _moments(job)
			assert_eq(job.pods_done(), job.pods.size(), "%s: every block carried" % label)
			worst = maxf(worst, at["end"])
			at.erase("end")
			var names: Array = at.keys()
			orders[" ".join(PackedStringArray(names))] = true
			if not loading:
				var spread: float = at.values().max() - at.values().min()
				assert_between(spread, 0.3, 2.5, "%s: the first to the last block free (%.1f s)" % [label, spread])
			_assert_apart(label)
		assert_gt(orders.size(), 1, "%s: not always the same order" % hull)
		assert_lte(worst, float(BEFORE_S[hull][int(loading)]), "%s: never slower than before (%.0f s at worst)" % [hull, worst])


func test_a_saturn_3_with_ten_crews() -> void:
	_check_seeds("saturn_3_freighter")


func test_a_saturn_4_transport_with_ten_crews() -> void:
	_check_seeds("saturn_4_transport")


func test_a_saturn_4_tanker_with_ten_crews() -> void:
	_check_seeds("saturn_4_tanker")


func test_a_saturn_8_transport_with_ten_crews() -> void:
	_check_seeds("saturn_8_transport")


func test_a_saturn_8_tanker_with_ten_crews() -> void:
	_check_seeds("saturn_8_tanker")


# Everything seen of a job, a line per second: each block's place and each pod's.
func _picture(job: CargoFerryJob, seconds: float) -> PackedVector3Array:
	var out := PackedVector3Array()
	var ticks: Array[int] = [0]
	_run(job, seconds, func() -> bool:
		ticks[0] += 1
		if ticks[0] % 10 == 0:
			for p: FerryPod in job.pods:
				out.append(p.pose().origin)
			for m: CargoPodMotion in job.crew:
				out.append(m.position)
		return false)
	return out


func test_a_seed_gives_the_same_picture_every_time_and_another_seed_another() -> void:
	var first: PackedVector3Array = _picture(_seeded("saturn_4_transport", false, 7), 200.0)
	# Another job runs in between: nothing is shared.
	_picture(_seeded("saturn_4_transport", true, 9), 20.0)
	assert_eq(_picture(_seeded("saturn_4_transport", false, 7), 200.0), first, "the same seed")
	assert_ne(_picture(_seeded("saturn_4_transport", false, 8), 200.0), first, "another seed")


func test_a_pod_that_misses_its_grip_backs_off_and_takes_hold_at_the_second_try() -> void:
	var misses: int = 0
	var pods: int = 0
	var first: Array = []
	var names := PackedStringArray(["pod_1l", "pod_1r", "pod_2l", "pod_2r"])
	for crew_seed: int in range(1, 201):
		for hand: CargoCrewHand in CargoCrewHand.for_job(crew_seed, names):
			pods += 1
			if hand.tries_again(0, 0):
				misses += 1
				if first.is_empty():
					first = [crew_seed, hand.block]
	assert_between(float(pods) / float(misses), 0.6 * CargoCrewHand.RETRY_ONE_IN, 1.6 * CargoCrewHand.RETRY_ONE_IN, "now and then")
	var job: CargoFerryJob = _seeded("saturn_4_transport", false, first[0])
	var block: FerryPod = job.pods[job.pods.find_custom(func(p: FerryPod) -> bool: return p.trip.pod_name == first[1])]
	var waited: Array[float] = [0.0, 0.0]
	_run(job, LIMIT_S, func() -> bool:
		for m: CargoPodMotion in job.crew:
			if m.pod == block and m.crew_index == 0 and m.phase == CargoPodMotion.Phase.WAIT:
				waited[0] += DT
				waited[1] = maxf(waited[1], m.position.distance_to(block.trip.bot_position(m.crew_index, block.s)))
		return block.held_fast())
	assert_gt(waited[0], CargoCrewHand.RETRY_S, "it comes again")
	assert_almost_eq(waited[1], CargoCrewHand.RETRY_BACK_M, 0.1, "from a little way back")
	_run(job, LIMIT_S)
	assert_true(job.cargo_done(), "and the block goes on its way")


func test_the_way_wanders_by_a_little_and_never_near_the_ship_or_the_bay() -> void:
	var trip: CargoTrip = _plan("saturn_8_transport").trips[0]
	for hand: CargoCrewHand in CargoCrewHand.for_job(3, PackedStringArray(["pod_1l", "pod_1r", "pod_2l", "pod_2r"])):
		var most: float = 0.0
		var s: float = 0.0
		while s <= trip.carry.length_m:
			var off: Vector3 = hand.sway(trip, s)
			most = maxf(most, off.length())
			if s <= trip.unberth_s or trip.centre_at(s).z + 0.5 * trip.size.z >= trip.mouth_z:
				assert_eq(off, Vector3.ZERO, "none at %.0f m" % s)
			s += 5.0
		assert_between(most, 0.3, CargoCrewHand.HEIGHT_M + CargoCrewHand.SIDE_M, "seen on the way")


func test_a_raid_and_a_late_pod_with_other_crews() -> void:
	step_s = 0.2
	for crew_seed: int in [21, 22, 23]:
		for loading: bool in [false, true]:
			var label: String = "%s, seed %d" % ["loading" if loading else "unloading", crew_seed]
			var never: Callable = func() -> bool: return false
			var raided: CargoFerryJob = _seeded("saturn_8_transport", loading, crew_seed)
			_run(raided, 110.0 if loading else 180.0, never)
			_run(raided, 15.0, never, true)
			_run(raided, LIMIT_S)
			assert_eq(raided.pods_done(), 8, "%s: every box carried after a raid" % label)
			_assert_apart("raided, " + label)
			var late: CargoFerryJob = _seeded("saturn_4_transport", loading, crew_seed, 3)
			_run(late, 60.0, never)
			while late.crew.size() < late.crafts_wanted():
				late.add_craft()
			_run(late, LIMIT_S)
			assert_eq(late.pods_done(), 4, "%s: every box carried with pods that came late" % label)
			_assert_apart("late pods, " + label)


func test_an_abort_while_some_pods_hold_on_and_others_not_yet_sends_them_home_in_one_file() -> void:
	# Two pods between blocks in line face each other a few meters apart: neither may cut across the other.
	var job: CargoFerryJob = _seeded("saturn_8_tanker", false, 105)
	_run(job, 162.0, func() -> bool: return false)
	var at_hold: Array[CargoPodMotion] = job.crew.filter(func(m: CargoPodMotion) -> bool: return m.phase == CargoPodMotion.Phase.WAIT)
	assert_between(at_hold.size(), 1, 7, "some still steady themselves")
	job.abort()
	_run(job, LIMIT_S, func() -> bool: return job.crew_inside())
	assert_true(job.crew_inside(), "all home")
	assert_gt(least_craft, 5.0, "past each other (%.1f m, %s)" % [least_craft, nearest_craft])


func test_blocks_off_a_spindle_keep_their_timing() -> void:
	var job: CargoFerryJob = _seeded("brakiri_bokmai", false, 5)
	for p: FerryPod in job.pods:
		assert_true(p.hand.plain)
		assert_eq(p.hand.start_s(0, true) + p.hand.steady_s(0, 0) + p.hand.linger_s(0), 0.0)
