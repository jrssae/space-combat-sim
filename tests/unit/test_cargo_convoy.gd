extends GutTest
## The cargo pods' convoy (M10-T101, Q131): up to 8 cargo pods out at once, a crew a block, each going home as soon as its block is
## done; blocks in the plan's order, a block in another's way first, single file along the bay's line, the lane one way at a time.
## Every Saturn both ways keeps its blocks and pods apart and finishes well inside the old one-block-at-a-time times. Partial
## jobs carry only the blocks named; an abort keeps the blocks carried and sends a block in a grip back where it came from.

const DT: float = 0.1
const BAY: Dictionary = {
	"cargo_bay_hold": Vector3(0.0, 339.0, -4700.0), "cargo_bay_entry": Vector3(0.0, 339.0, -3534.0),
	"cargo_bay_clear_min": Vector3(-32.1, 327.5, -3580.0), "cargo_bay_clear_max": Vector3(32.1, 354.2, -3512.0),
}
const HULLS: Array[String] = ["saturn_3_freighter", "saturn_4_transport", "saturn_4_tanker", "saturn_8_transport", "saturn_8_tanker"]
## The one-block-at-a-time crew's times before the convoy (unload, load), s.
const OLD_S: Dictionary = {"saturn_3_freighter": [440.0, 382.0], "saturn_4_transport": [306.0, 240.0],
		"saturn_4_tanker": [299.0, 235.0], "saturn_8_transport": [599.0, 553.0], "saturn_8_tanker": [592.0, 545.0]}
## Two pods' centres (a 6 m craft), and a pod from a block not its own, m.
const CRAFT_GAP_M: float = 6.0
const CRAFT_BLOCK_M: float = 2.0

var least_block: float = INF
var least_craft: float = INF
var least_craft_block: float = INF
var most_out: int = 0


static func _plan(hull: String) -> CargoFerryPlan:
	return CargoFerryPlan.for_freighter(BAY, FreighterCargo.chunk_boxes_of(hull),
			Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(hull).path_join("hardpoints.json")))


static func _box(p: FerryPod) -> AABB:
	return p.trip.pose_at(p.s) * AABB(-p.trip.size * 0.5, p.trip.size)


# Whether block `p` is somewhere a pod or another block could meet it (not inside the wall, not delivered into the bay).
static func _present(p: FerryPod) -> bool:
	return not p.inside_wall() and (not p.done() or p.aboard())


# Steps the convoy until `until` (else until the job is done), measuring how near its blocks and pods come to each other.
func _run(job: CargoFerryJob, limit_s: float, until: Callable = Callable()) -> float:
	var t: float = 0.0
	while t < limit_s:
		if (until.call() if until.is_valid() else job.cargo_done()):
			break
		for m: CargoPodMotion in job.crew:
			m.step(DT, false)
		job.update()
		t += DT
		_measure(job)
	return t


func _measure(job: CargoFerryJob) -> void:
	var out: int = 0
	for m: CargoPodMotion in job.crew:
		out += 1 if m.is_visible() else 0
	most_out = maxi(most_out, out)
	for i: int in job.pods.size():
		var p: FerryPod = job.pods[i]
		# A block still on its slot, untouched, is the Saturn's; the plan keeps the moving ones clear of it.
		if not _present(p) or (p.aboard() and not p.moved()):
			continue
		for j: int in job.pods.size():
			if j != i and _present(job.pods[j]):
				least_block = minf(least_block, CargoFerryPlan._gap(_box(p), _box(job.pods[j])))
	for a: int in job.crew.size():
		var ma: CargoPodMotion = job.crew[a]
		if not ma.is_visible():
			continue
		for b: int in range(a + 1, job.crew.size()):
			if job.crew[b].is_visible():
				least_craft = minf(least_craft, ma.position.distance_to(job.crew[b].position))
		for q: FerryPod in job.pods:
			if q != ma.pod and _present(q):
				least_craft_block = minf(least_craft_block, CargoFerryPlan._clearance(ma.position, [_box(q)] as Array[AABB]))


func before_each() -> void:
	least_block = INF
	least_craft = INF
	least_craft_block = INF
	most_out = 0


func test_every_saturn_both_ways_keeps_its_convoy_apart_and_is_much_quicker() -> void:
	for hull: String in HULLS:
		for loading: bool in [false, true]:
			before_each()
			var label: String = "%s %s" % [hull, "loading" if loading else "unloading"]
			var job := CargoFerryJob.create(_plan(hull), loading)
			job.berth()
			assert_lte(job.crew.size(), CargoFerryJob.CONVOY_MAX, label)
			var t: float = _run(job, 1200.0)
			assert_true(job.cargo_done(), "%s: done (%.0f s)" % [label, t])
			assert_eq(job.pods_done(), job.pods.size(), label)
			assert_gt(most_out, 2, "%s: several pods out at once (%d)" % [label, most_out])
			assert_lt(t, float(OLD_S[hull][1 if loading else 0]) * 0.7, "%s: %.0f s, well inside the old time" % [label, t])
			assert_almost_eq(CargoLoadTime.job_seconds(StringName(hull), loading, DT), t, DT * 1.5,
					"%s: the work's one time source runs the same convoy" % label)
			assert_gt(least_block, 1.0, "%s: blocks never touch (%.1f m)" % [label, least_block])
			assert_gte(least_craft, CRAFT_GAP_M, "%s: pods keep apart (%.1f m)" % [label, least_craft])
			assert_gte(least_craft_block, CRAFT_BLOCK_M, "%s: a pod keeps off the others' blocks (%.1f m)" % [label, least_craft_block])


func test_a_block_in_anothers_way_goes_first_and_loading_the_reverse() -> void:
	var plan: CargoFerryPlan = _plan("saturn_8_transport")
	assert_true(plan.conflicts(0, 2), "the aft pods come off before the fore pods on their side")
	assert_false(plan.conflicts(0, 1), "port and starboard go together")
	var job := CargoFerryJob.create(plan, false)
	job.berth()
	var fore: FerryPod = job.pods[2]
	var aft: FerryPod = job.pods[0]
	var started_early: Array[bool] = [false]
	_run(job, 1200.0, func() -> bool:
		if fore.started() and not aft.done():
			started_early[0] = true
		return false)
	assert_false(started_early[0], "unloading, the fore block waits for the aft one")
	var load := CargoFerryJob.create(plan, true)
	load.berth()
	assert_eq(load.pods[0].trip.pod_name, "pods_1r", "loading, the fore pods first")
	var aft_early: Array[bool] = [false]
	var first_fore: FerryPod = load.pods[0]
	var later_aft: FerryPod = load.pods[2]
	_run(load, 1200.0, func() -> bool:
		if later_aft.moved() and not first_fore.done():
			aft_early[0] = true
		return false)
	assert_false(aft_early[0], "the aft block goes on only once the fore one is")


func test_a_partly_done_job_carries_only_the_blocks_named() -> void:
	var plan: CargoFerryPlan = _plan("saturn_4_transport")
	var job := CargoFerryJob.create(plan, false, PackedStringArray(["pods_r"]))
	assert_eq(job.pods.size(), 1)
	assert_eq(job.crew.size(), 2, "the pods for one long block")
	job.berth()
	var t: float = _run(job, 600.0)
	assert_eq(job.delivered_names(), PackedStringArray(["pods_r"]))
	assert_almost_eq(CargoLoadTime.job_seconds(&"saturn_4_transport", false, DT, PackedStringArray(["pods_r"])), t, DT * 1.5,
			"its time counts only that block")
	assert_lt(t, CargoLoadTime.job_seconds(&"saturn_4_transport", false, DT), "less than the whole set")


func test_an_unloading_abort_keeps_the_block_carried_and_sets_the_one_in_a_grip_back_on() -> void:
	var job := CargoFerryJob.create(_plan("saturn_4_transport"), false)
	job.berth()
	var first: FerryPod = job.pods[0]
	var second: FerryPod = job.pods[1]
	_run(job, 600.0, func() -> bool: return first.done() and second.state == FerryPod.State.MOVING and second.s > 200.0)
	assert_true(first.delivered(), "the first block is in")
	assert_true(second.holding.has(1), "the second is in its pods' grip")
	job.abort()
	assert_eq(job.crafts_wanted(), 0, "nothing more is sent")
	_run(job, 600.0)
	assert_true(job.cargo_done())
	assert_true(second.returning and second.aboard(), "back on its slot")
	assert_almost_eq(second.s, 0.0, 1e-6)
	assert_eq(job.delivered_names(), PackedStringArray([first.trip.pod_name]), "the block carried stays carried")


func test_a_loading_abort_takes_the_block_in_a_grip_back_into_the_bay_and_leaves_the_rest() -> void:
	var job := CargoFerryJob.create(_plan("saturn_3_freighter"), true)
	job.berth()
	var first: FerryPod = job.pods[0]
	_run(job, 600.0, func() -> bool: return first.state == FerryPod.State.MOVING and first.s < first.trip.carry.length_m - 300.0)
	job.abort()
	_run(job, 600.0)
	assert_true(job.cargo_done())
	for pod: FerryPod in job.pods:
		assert_false(pod.delivered(), "%s not on the hull" % pod.trip.pod_name)
		assert_almost_eq(pod.s, pod.trip.carry.length_m, 1e-6, "%s back in the bay" % pod.trip.pod_name)
	_run(job, 300.0, func() -> bool: return job.crew_inside())
	assert_true(job.crew_inside(), "every pod home")


func test_a_ship_leaving_after_an_abort_has_its_block_put_on_at_once() -> void:
	var job := CargoFerryJob.create(_plan("saturn_4_tanker"), false)
	job.berth()
	var first: FerryPod = job.pods[0]
	_run(job, 600.0, func() -> bool: return first.state == FerryPod.State.MOVING and first.s > 100.0)
	job.abort()
	_run(job, 1.0)
	assert_true(first.returning and not first.done(), "on its way back")
	job.ship_left()
	assert_true(first.done() and first.aboard(), "put on at once")
	_run(job, 300.0, func() -> bool: return job.crew_inside())
	assert_true(job.crew_inside(), "and its pods go home")


func test_the_convoy_takes_only_the_pods_the_bay_has_free_and_grows_as_they_come_free() -> void:
	var job := CargoFerryJob.create(_plan("saturn_8_transport"), false, PackedStringArray(), 3)
	assert_eq(job.crew.size(), 3)
	assert_eq(job.crafts_wanted(), 8)
	job.berth()
	_run(job, 60.0)
	assert_true(job.pods[0].started() or job.crew[0].phase != CargoPodMotion.Phase.HIDDEN, "one long block can start with three")
	assert_false(job.pods[1].started(), "the next waits for pods")
	job.add_craft()
	_run(job, 1200.0)
	assert_true(job.cargo_done(), "and all are carried")
