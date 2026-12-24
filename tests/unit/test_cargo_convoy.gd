extends GutTest
## The cargo pods' convoy (M10-T101, Q131): up to 8 cargo pods out at once, a crew a block, each going home as soon as its block is
## done; blocks in the plan's order, a block in another's way first, the lane one way at a time. How a formation flies through the
## reference bay's doors is `test_cargo_formation`'s.
## One wave (Q134): every Saturn both ways sends a crew for every block at once and each pod makes one trip (a Saturn 8's 8 pods
## for its 8 boxes or its 4 tanks), keeps its blocks and pods apart and finishes well inside the old times. Partial jobs carry only the blocks
## named; an abort keeps the blocks carried and sends a block in a grip back where it came from.

const DT: float = 0.1
const BAY: Dictionary = {
	"cargo_bay_hold": Vector3(0.0, 339.0, -4700.0), "cargo_bay_entry": Vector3(0.0, 339.0, -3534.0),
	"cargo_bay_clear_min": Vector3(-32.1, 327.5, -3580.0), "cargo_bay_clear_max": Vector3(32.1, 354.2, -3512.0),
}
const HULLS: Array[String] = ["saturn_3_freighter", "saturn_4_transport", "saturn_4_tanker", "saturn_8_transport", "saturn_8_tanker"]
## The one-block-at-a-time crew's times before the convoy (unload, load), s.
const OLD_S: Dictionary = {"saturn_3_freighter": [440.0, 382.0], "saturn_4_transport": [306.0, 240.0],
		"saturn_4_tanker": [299.0, 235.0], "saturn_8_transport": [599.0, 553.0], "saturn_8_tanker": [592.0, 545.0]}
## Q131's convoy, a Saturn 8 in two waves (unload, load), s.
const TWO_WAVES_S: Dictionary = {"saturn_8_transport": [347.0, 278.0], "saturn_8_tanker": [341.0, 272.0]}
## Two pods' centres (a 6 m craft), and a pod from a block not its own, m.
const CRAFT_GAP_M: float = 6.0
const CRAFT_BLOCK_M: float = 2.0

var least_block: float = INF
var least_craft: float = INF
var least_craft_block: float = INF
var most_out: int = 0
## Each craft's blocks over the job (by instance id).
var served: Dictionary = {}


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
		if not m.idle and m.pod != null:
			var blocks: Array = served.get_or_add(m.get_instance_id(), [])
			if not blocks.has(m.pod):
				blocks.append(m.pod)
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
	served = {}


func test_every_saturn_both_ways_keeps_its_convoy_apart_and_is_much_quicker() -> void:
	for hull: String in HULLS:
		for loading: bool in [false, true]:
			before_each()
			var label: String = "%s %s" % [hull, "loading" if loading else "unloading"]
			var job := CargoFerryJob.create(_plan(hull), loading)
			job.berth()
			assert_lte(job.crew.size(), CargoFerryJob.CONVOY_MAX, label)
			var hands: int = 0
			for p: FerryPod in job.pods:
				hands += p.trip.bot_count()
			assert_eq(job.crew.size(), hands, "%s: a crew for every block at once" % label)
			var t: float = _run(job, 1200.0)
			assert_true(job.cargo_done(), "%s: done (%.0f s)" % [label, t])
			assert_eq(job.pods_done(), job.pods.size(), label)
			assert_gt(most_out, 2, "%s: several pods out at once (%d)" % [label, most_out])
			assert_eq(most_out, job.crew.size(), "%s: every pod out at once, one wave" % label)
			for blocks: Array in served.values():
				assert_eq(blocks.size(), 1, "%s: each pod one block, one trip" % label)
			assert_lt(t, float(OLD_S[hull][1 if loading else 0]) * 0.7, "%s: %.0f s, well inside the old time" % [label, t])
			if TWO_WAVES_S.has(hull):
				assert_lt(t, float(TWO_WAVES_S[hull][1 if loading else 0]) * 0.8, "%s: %.0f s, well inside two waves" % [label, t])
			assert_almost_eq(CargoLoadTime.job_seconds_at(BAY, StringName(hull), loading, DT), t, DT * 1.5,
					"%s: the work's one time source runs the same convoy" % label)
			assert_gt(least_block, 1.0, "%s: blocks never touch (%.1f m)" % [label, least_block])
			assert_gte(least_craft, CRAFT_GAP_M, "%s: pods keep apart (%.1f m)" % [label, least_craft])
			assert_gte(least_craft_block, CRAFT_BLOCK_M, "%s: a pod keeps off the others' blocks (%.1f m)" % [label, least_craft_block])


func test_a_block_in_anothers_way_goes_after_it_nose_to_tail_and_loading_the_reverse() -> void:
	# A Saturn 8's tanks back out of the junction away from each other, so at this bay none is in another's way.
	var tanks: CargoFerryPlan = _plan("saturn_8_tanker")
	assert_false(tanks.conflicts(0, 2) or tanks.conflicts(1, 3), "the tanks go together")
	var plan: CargoFerryPlan = _plan("saturn_8_transport")
	assert_true(plan.conflicts(0, 2), "the aft boxes come off before the fore ones on their side")
	assert_false(plan.conflicts(0, 1), "port and starboard go together")
	assert_true(plan.together(0, 2) and plan.together(1, 3), "their pods can all take hold at once, so they leave as one")
	var gap: float = plan.file_gap(0, 2)
	var job := CargoFerryJob.create(plan, false)
	job.berth()
	var fore: FerryPod = job.pods[2]
	var aft: FerryPod = job.pods[0]
	var seen: Dictionary = {"near": INF, "out_together": false, "held_together": false}
	_run(job, 1200.0, func() -> bool:
		if fore.moved() and not aft.done() and not aft.inside_wall():
			seen["near"] = minf(seen["near"], aft.rear_z() - fore.front_z())
		seen["held_together"] = seen["held_together"] or (fore.holding.has(1) and aft.holding.has(1) and aft.aboard())
		for m: CargoPodMotion in job.crew:
			seen["out_together"] = seen["out_together"] or (m.pod == fore and m.is_visible() and aft.aboard())
		return false)
	assert_between(float(seen["near"]), gap - 1.0, gap + 5.0, "unloading, the fore box follows close behind the aft one, never into it")
	assert_true(seen["out_together"], "the fore box's pod is out while the aft one is still on")
	assert_true(seen["held_together"], "and both are taken hold of before either leaves")
	var load := CargoFerryJob.create(plan, true)
	load.berth()
	assert_eq(load.pods[0].trip.pod_name, "pod_1r", "loading, the fore boxes first")
	var first_fore: FerryPod = load.pods[0]
	var later_aft: FerryPod = load.pods[2]
	var load_seen: Dictionary = {"near": INF, "out_together": false}
	_run(load, 1200.0, func() -> bool:
		if not later_aft.inside_wall():
			load_seen["near"] = minf(load_seen["near"], later_aft.rear_z() - first_fore.front_z())
		load_seen["out_together"] = load_seen["out_together"] or (later_aft.moved() and not first_fore.done())
		return false)
	assert_gt(float(load_seen["near"]), gap - 1.0, "the aft box stays behind the fore one all the way")
	assert_true(load_seen["out_together"], "and is out of the bay before that one is on")


func test_a_block_backs_out_of_a_socket_and_eases_off_its_mounts_before_it_is_lifted() -> void:
	# A Saturn 8 tanker's junction reaches over the ends of its four tanks: the fore ones back out forward, the aft ones aft. A Saturn
	# 3's boxes slide aft off their blocks. Both ease outboard on the way; a box or tank on arms alone is only lifted.
	for hull: String in HULLS:
		var plan: CargoFerryPlan = _plan(hull)
		for trip: CargoTrip in plan.trips:
			var first: Vector3 = trip.carry.point_at(trip.stops[0]) - trip.carry.point_at(0.0)
			var lifted: Vector3 = trip.carry.point_at(trip.unberth_s) - trip.carry.point_at(0.0)
			var label: String = "%s %s" % [hull, trip.pod_name]
			assert_almost_eq(first.z, lifted.z, 0.01, "%s: lifted straight outboard" % label)
			if hull == "saturn_3_freighter":
				assert_gt(first.z, 1.0, "%s: aft off its block" % label)
			elif hull == "saturn_8_tanker":
				assert_almost_eq(first.z, 2.25 if trip.pod_name.begins_with("tanks_2") else -2.25, 0.1, "%s: out of the junction" % label)
			else:
				assert_almost_eq(first.z, 0.0, 0.01, "%s: straight off its arm" % label)
				continue
			assert_almost_eq(Vector2(first.x, first.y).length(), CargoFerryPlan.SLIDE_EASE_M, 0.01, "%s: easing outboard" % label)


func test_a_partly_done_job_carries_only_the_blocks_named() -> void:
	var plan: CargoFerryPlan = _plan("saturn_4_transport")
	var job := CargoFerryJob.create(plan, false, PackedStringArray(["pod_2r"]))
	assert_eq(job.pods.size(), 1)
	assert_eq(job.crew.size(), 1, "one cargo pod for one box")
	job.berth()
	var t: float = _run(job, 600.0)
	assert_eq(job.delivered_names(), PackedStringArray(["pod_2r"]))
	assert_almost_eq(CargoLoadTime.job_seconds_at(BAY, &"saturn_4_transport", false, DT, PackedStringArray(["pod_2r"])), t, DT * 1.5,
			"its time counts only that block")
	assert_lt(t, CargoLoadTime.job_seconds_at(BAY, &"saturn_4_transport", false, DT), "less than the whole set")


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
	var job := CargoFerryJob.create(_plan("saturn_8_tanker"), false, PackedStringArray(), 3)
	assert_eq(job.crew.size(), 3)
	assert_eq(job.crafts_wanted(), 8)
	job.berth()
	_run(job, 60.0)
	assert_true(job.pods[0].started() or job.crew[0].phase != CargoPodMotion.Phase.HIDDEN, "one tank can start with three")
	assert_false(job.pods[1].started(), "the next waits for pods")
	job.add_craft()
	_run(job, 1200.0)
	assert_true(job.cargo_done(), "and all are carried")
