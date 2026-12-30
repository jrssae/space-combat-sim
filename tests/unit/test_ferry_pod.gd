extends GutTest
## Cargo pods carrying a freighter's cargo (M7-T30, M7-T34): `CargoFerryJob`, `FerryPod` and `CargoPodMotion`'s carrying, stepped
## by hand. ("Pod" in the test names is the freighter's block, "bot" the cargo pod carrying it, as in T30.) A block only moves while
## its pods hold it, jaws shut and arms out, and they hold it at fixed places; the job is a convoy (M10-T101; its rules in
## `test_cargo_convoy`); loading is the trip
## reversed; fighting near makes the pods let go away from the bay and come back for the block after the quiet, and nearer the bay
## carry it on inside (or back inside when loading). The arms through a trip: reach and open on the way in, shut on the grip, held
## while carrying, opened standing still and folded on the way home.

const DT: float = 0.05
const BAY: Dictionary = {
	"cargo_bay_hold": Vector3(0.0, 339.0, -4700.0), "cargo_bay_entry": Vector3(0.0, 339.0, -3534.0),
	"cargo_bay_clear_min": Vector3(-32.1, 327.5, -3580.0), "cargo_bay_clear_max": Vector3(32.1, 354.2, -3512.0),
}
const LIMIT_S: float = 3600.0

var held_violations: int = 0
var offset_error: float = 0.0
var arm_violations: int = 0


func _job(hull: String, loading: bool) -> CargoFerryJob:
	var plan: CargoFerryPlan = CargoFerryPlan.for_freighter(BAY, FreighterCargo.chunk_boxes_of(hull),
			Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(hull).path_join("hardpoints.json")))
	assert_true(plan.valid, plan.error)
	return CargoFerryJob.create(plan, loading)


# Steps the crew `seconds` (or until `until` is true), checking each tick that every block moved only while held and that every pod
# holding one sits at its place.
func _run(job: CargoFerryJob, seconds: float, alarm: bool = false, until: Callable = Callable(), dt: float = DT) -> float:
	var t: float = 0.0
	while t < seconds:
		if until.is_valid() and until.call():
			break
		var before := PackedFloat64Array()
		# Who held each, and who had to, as the tick began: a pod taking hold where the block has just stopped did not carry it.
		var held_before: Array[PackedByteArray] = []
		var needed: Array[Array] = []
		for pod: FerryPod in job.pods:
			before.append(pod.s)
			held_before.append(pod.holding.duplicate())
			needed.append(range(pod.trip.bot_count()).map(func(k: int) -> bool: return pod.needs(k)))
		for m: CargoPodMotion in job.crew:
			m.step(dt, alarm)
		for i: int in job.pods.size():
			var pod: FerryPod = job.pods[i]
			for k: int in pod.trip.bot_count():
				var holder: CargoPodMotion = _holder(job, pod, k)
				if absf(pod.s - before[i]) > 1e-6:
					if bool(needed[i][k]) and pod.needs(k) and pod.holding[k] == 0:
						held_violations += 1
					if held_before[i][k] != 0 and pod.holding[k] != 0 and holder != null and (holder.jaw_open > 0.0 or holder.extend < 1.0):
						arm_violations += 1
				if pod.holding[k] != 0 and holder != null:
					offset_error = maxf(offset_error, holder.position.distance_to(pod.trip.bot_position(k, pod.s) + pod.sway()))
		job.update()
		t += dt
	return t


# The convoy's pod that is pod `k` of block `pod`'s crew.
static func _holder(job: CargoFerryJob, pod: FerryPod, k: int) -> CargoPodMotion:
	for m: CargoPodMotion in job.crew:
		if m.pod == pod and m.crew_index == k and not m.idle:
			return m
	return null


func before_each() -> void:
	held_violations = 0
	offset_error = 0.0
	arm_violations = 0


func after_each() -> void:
	assert_eq(arm_violations, 0, "a block moves only with its pods' jaws shut and arms out")


func test_a_saturn_3s_blocks_go_out_together_a_cargo_pod_each() -> void:
	# M10-T101, Q131: the convoy; a Saturn 3 block has one cargo pod.
	var job: CargoFerryJob = _job("saturn_3_freighter", false)
	assert_eq(job.pods.size(), 3)
	assert_eq(job.crew.size(), 3, "a cargo pod a block, all out together")
	var first: FerryPod = job.current()
	var t: float = _run(job, LIMIT_S, false, func() -> bool: return first.state == FerryPod.State.MOVING)
	assert_eq(first.holding[0], 1, "its pod holds it")
	assert_lt(t, 120.0, "the pod flew out and took it (%.0f s)" % t)
	var bot: CargoPodMotion = _holder(job, first, 0)
	assert_eq(bot.phase, CargoPodMotion.Phase.CARRY)
	t = _run(job, LIMIT_S, false, func() -> bool: return job.done())
	assert_true(job.done(), "all three in the bay (%.0f s)" % t)
	assert_eq(job.pods_done(), 3)
	for pod: FerryPod in job.pods:
		assert_true(pod.inside_wall(), "%s is inside the back wall" % pod.trip.pod_name)
	assert_true(job.crew_inside(), "the pods are inside too")
	assert_eq(held_violations, 0, "no block moved by itself")
	assert_lt(offset_error, 1e-3, "a held block and its pod move together")
	for m: CargoPodMotion in job.crew:
		assert_eq(m.trips, 1, "each pod one trip")


func test_a_box_has_one_bot_and_a_tank_two_front_and_back() -> void:
	for hull: String in ["saturn_4_transport", "saturn_4_tanker", "saturn_8_transport", "saturn_8_tanker"]:
		var hands: int = 2 if hull.contains("tanker") else 1
		held_violations = 0
		offset_error = 0.0
		var job: CargoFerryJob = _job(hull, false)
		var pod: FerryPod = job.current()
		assert_eq(pod.trip.bot_count(), hands, hull)
		var both_held: Array[bool] = [false]
		var turned: Array[float] = [0.0]
		_run(job, LIMIT_S, false, func() -> bool:
			var p: FerryPod = job.current()
			if p != null and p.holding.count(1) == hands:
				both_held[0] = true
			if p != null:
				turned[0] = maxf(turned[0], p.trip.roll_angle(p.pose().origin.z))
			return job.done())
		assert_true(job.done(), "%s unloaded" % hull)
		assert_true(both_held[0], "%s: every bot it needs held a pod at once" % hull)
		assert_eq(held_violations, 0, "%s: no pod moved by itself" % hull)
		assert_lt(offset_error, 1e-3, "%s: the bots keep their places" % hull)
		if hull.contains("tanker"):
			assert_almost_eq(turned[0], PI * 0.5, 1e-3, "the tanks turn onto their side")


func test_loading_is_the_trip_reversed() -> void:
	var job: CargoFerryJob = _job("saturn_4_transport", true)
	var first: FerryPod = job.current()
	assert_eq(first.trip.pod_name, "pod_1r", "loading starts with the last pod unloaded")
	assert_true(first.inside_wall(), "the pod starts in the bay")
	_run(job, LIMIT_S, false, func() -> bool: return job.done())
	assert_true(job.done())
	for pod: FerryPod in job.pods:
		assert_almost_eq(pod.s, 0.0, 1e-6, "%s is on the hull" % pod.trip.pod_name)
		assert_almost_eq(pod.pose().origin, pod.trip.centre_at(0.0), Vector3.ONE * 1e-3)
	_run(job, LIMIT_S, false, func() -> bool: return job.crew_inside())
	assert_true(job.crew_inside(), "the bots flew home empty")
	assert_eq(held_violations, 0)


func test_fighting_away_from_the_bay_drops_the_pod_and_the_bots_come_back_for_it() -> void:
	var job: CargoFerryJob = _job("saturn_4_transport", false)
	var pod: FerryPod = job.current()
	_run(job, LIMIT_S, false, func() -> bool: return pod.state == FerryPod.State.MOVING and pod.s > pod.trip.unberth_s + 150.0)
	var dropped_at: float = pod.s
	_run(job, 1.0, true)
	assert_eq(pod.state, FerryPod.State.DROPPED, "let go")
	assert_almost_eq(pod.s, dropped_at, 30.0, "where it was")
	var lie: float = pod.s
	_run(job, 90.0, true)
	assert_almost_eq(pod.s, lie, 1e-6, "the pod waits where it was let go")
	assert_true(job.crew_inside(), "both bots went home")
	assert_eq(pod.holding.count(1), 0)
	var t: float = _run(job, 300.0, false, func() -> bool: return pod.state == FerryPod.State.MOVING)
	assert_eq(pod.state, FerryPod.State.MOVING, "after the quiet they came back and took it again (%.0f s)" % t)
	assert_almost_eq(pod.s, lie, 2.0, "from where it lay")
	_run(job, LIMIT_S, false, func() -> bool: return job.done())
	assert_true(job.done(), "and the job finished")
	assert_eq(pod.drops, 1)
	assert_eq(held_violations, 0)
	assert_lt(offset_error, 1e-3)


func test_fighting_with_the_pod_at_the_bays_mouth_carries_it_on_inside() -> void:
	var job: CargoFerryJob = _job("saturn_3_freighter", false)
	var pod: FerryPod = job.current()
	_run(job, LIMIT_S, false, func() -> bool: return pod.s > pod.trip.commit_s + 5.0)
	_run(job, 60.0, true, func() -> bool: return pod.done())
	assert_true(pod.done(), "carried on into the bay")
	assert_eq(pod.drops, 0)


func test_fighting_while_loading_near_the_bay_takes_the_pod_back_inside() -> void:
	var job: CargoFerryJob = _job("saturn_3_freighter", true)
	var pod: FerryPod = job.current()
	_run(job, LIMIT_S, false, func() -> bool: return pod.state == FerryPod.State.MOVING and not pod.inside_wall())
	_run(job, 120.0, true)
	assert_eq(pod.retreats, 1, "it went back")
	assert_true(pod.inside_wall(), "inside the wall")
	assert_eq(pod.state, FerryPod.State.WAITING)
	_run(job, LIMIT_S, false, func() -> bool: return job.done())
	assert_true(job.done(), "and the loading finished after the quiet")


func test_fighting_while_a_loading_pod_is_lowered_onto_its_slot_puts_it_on() -> void:
	# M10-T101: a tank let go beside its open slot looked set on the wrong place for a minute and more.
	var job: CargoFerryJob = _job("saturn_4_tanker", true)
	var pod: FerryPod = job.current()
	_run(job, LIMIT_S, false, func() -> bool: return pod.s <= pod.trip.unberth_s + FerryPod.EPS_M)
	assert_true(pod.setting_on(), "on its last legs off the hull")
	_run(job, 30.0, true, func() -> bool: return pod.done())
	assert_true(pod.done(), "put on its slot in the fight")
	assert_eq([pod.drops, pod.retreats], [0, 0])
	assert_eq(held_violations, 0)


func test_a_fight_holds_the_work_up_until_the_pod_is_back_where_it_was() -> void:
	var job: CargoFerryJob = _job("saturn_3_freighter", true)
	var pod: FerryPod = job.current()
	_run(job, LIMIT_S, false, func() -> bool: return pod.state == FerryPod.State.MOVING and not pod.inside_wall())
	assert_false(job.held_up(), "undisturbed")
	var furthest: float = pod.s
	_run(job, 5.0, true)
	assert_true(job.held_up(), "fighting near")
	_run(job, 120.0, true)
	assert_true(pod.inside_wall(), "taken back inside")
	_run(job, LIMIT_S, false, func() -> bool: return pod.s < furthest - 1.0)
	assert_false(job.held_up(), "past where it was: the work runs on")
	_run(job, LIMIT_S, false, func() -> bool: return job.done())
	assert_true(job.done())


func test_the_cargo_is_done_as_the_last_block_goes_on_before_its_crew_is_home() -> void:
	var job: CargoFerryJob = _job("saturn_4_tanker", true)
	var t: float = _run(job, LIMIT_S, false, func() -> bool: return job.cargo_done())
	assert_true(job.cargo_done(), "every tank on the hull (%.0f s)" % t)
	assert_false(job.crew_inside(), "its crew still flying home")
	assert_almost_eq(CargoLoadTime.job_seconds_at(BAY, &"saturn_4_tanker", true, DT), t, 0.5,
			"the work's time ends there too, not with the crew home")


func test_bots_sent_early_wait_for_the_freighter_and_take_the_plan_from_where_it_stopped() -> void:
	var job: CargoFerryJob = _job("saturn_3_freighter", false)
	for pod: FerryPod in job.pods:
		pod.berthed = false
	var first: FerryPod = job.current()
	_run(job, 30.0)
	var bot: CargoPodMotion = job.crew[0]
	assert_eq(bot.phase, CargoPodMotion.Phase.OUT, "on its way before the freighter is there")
	var s_before: float = bot.s
	# The freighter stopped 3 m short of the hold point.
	var stopped: Vector3 = Vector3(BAY["cargo_bay_hold"]) + Vector3(0.0, 0.0, -3.0)
	var plan: CargoFerryPlan = CargoFerryPlan.for_freighter(BAY, FreighterCargo.chunk_boxes_of("saturn_3_freighter"),
			Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join("saturn_3_freighter").path_join("hardpoints.json")), stopped)
	assert_true(job.replan(plan), "planned again before any pod moved")
	assert_ne(job.current(), first)
	assert_almost_eq(bot.s, s_before, 1e-6, "the bot goes on from where it was")
	assert_almost_eq(job.current().trip.centre_at(0.0).z, first.trip.centre_at(0.0).z - 3.0, 1e-3, "the pod is where it sits now")
	_run(job, 120.0)
	assert_eq(job.current().state, FerryPod.State.WAITING, "held, but not moved before the freighter berths")
	assert_almost_eq(job.current().s, 0.0, 1e-6)
	job.berth()
	_run(job, 60.0)
	assert_gt(job.current().s, 0.0, "then it goes")
	assert_false(job.replan(plan), "too late to plan again once a pod moved")
	assert_eq(held_violations, 0)


func test_at_small_time_steps_a_pod_still_stops_for_its_second_bot() -> void:
	# The main scene's tests step at 1/480 s: a pod creeping into a stop must not slip past it.
	var job: CargoFerryJob = _job("saturn_8_tanker", false)
	var pod: FerryPod = job.current()
	assert_gt(pod.trip.grab_s[1], 0.0, "its far bot takes hold after the lift")
	_run(job, 400.0, false, func() -> bool: return pod.s > pod.trip.unberth_s + 50.0, 1.0 / 480.0)
	assert_eq(pod.holding[1], 1, "both bots hold it past the lift")
	assert_eq(held_violations, 0)


func test_the_arms_reach_and_open_on_the_way_in_shut_on_the_grip_and_open_then_fold_after_letting_go() -> void:
	var job: CargoFerryJob = _job("saturn_4_transport", false)
	var pod: FerryPod = job.current()
	var m: CargoPodMotion = null
	for c: CargoPodMotion in job.crew:
		if c.pod == pod and c.crew_index == 0:
			m = c  # the pod at the block's end toward the bay, which comes straight in
	_run(job, LIMIT_S, false, func() -> bool: return m.phase == CargoPodMotion.Phase.OUT)
	assert_eq(m.extend, 0.0, "stowed out of the bay")
	assert_eq(m.jaw_open, 1.0)
	var route: BotRoute = pod.trip.out_routes[m.crew_index]
	_run(job, LIMIT_S, false, func() -> bool: return m.phase == CargoPodMotion.Phase.OUT and route.length_m - m.s < CargoPodMotion.REACH_FROM_M * 0.5)
	assert_gt(m.extend, 0.0, "reaching over the last metres")
	assert_eq(m.jaw_open, 1.0, "jaws open as it comes in")
	assert_almost_eq(m.heading, pod.trip.bot_heading(m.crew_index), Vector3.ONE * 0.05, "coming straight in, nose to the block")
	_run(job, LIMIT_S, false, func() -> bool: return m.phase == CargoPodMotion.Phase.CARRY)
	assert_almost_eq(m.extend, 1.0, 1e-6, "arms out at the hold")
	var closing: float = m.jaw_open
	_run(job, 0.5)
	assert_lt(m.jaw_open, closing, "the jaws close on the grip")
	_run(job, LIMIT_S, false, func() -> bool: return pod.state == FerryPod.State.MOVING)
	assert_eq(m.jaw_open, 0.0, "shut before the block moves")
	_run(job, 30.0)
	assert_eq(m.jaw_open, 0.0, "held while carrying")
	assert_almost_eq(m.heading, pod.trip.bot_heading(m.crew_index), Vector3.ONE * 1e-6, "facing the block")
	# Unloading, both hold it into the wall; the first release is loading's, at the hull. (Lambdas capture by value: an array.)
	var found: Array[CargoPodMotion] = [null]
	job = _job("saturn_4_transport", true)
	_run(job, LIMIT_S, false, func() -> bool:
		for c: CargoPodMotion in job.crew:
			if c.phase == CargoPodMotion.Phase.BACK and c.pod != null:
				found[0] = c
				return true
		return false)
	var released: CargoPodMotion = found[0]
	assert_not_null(released, "a pod lets go")
	if released == null:
		return
	var at: Vector3 = released.position
	_run(job, CargoPodMotion.RELEASE_S * 0.5)
	assert_almost_eq(released.position, at, Vector3.ONE * 1e-6, "it stands still while its jaws open")
	assert_gt(released.jaw_open, 0.0, "opening")
	assert_eq(released.extend, 1.0, "arms still out")
	_run(job, CargoPodMotion.RELEASE_S + 0.1)
	assert_eq(released.jaw_open, 1.0, "open")
	_run(job, 3.0)
	assert_eq(released.extend, 0.0, "arms folded")
	# The convoy's pods set off home once no block is on its way out (M10-T101, Q131).
	_run(job, LIMIT_S, false, func() -> bool: return released.position.distance_to(at) > 1.0)
	assert_gt(released.position.distance_to(at), 1.0, "and away home")
	assert_lt(released.nose_speed_mps(), 0.0, "tail first, its nose still toward the block")


func test_a_pod_loading_takes_the_block_behind_the_wall_already_gripping() -> void:
	var job: CargoFerryJob = _job("saturn_3_freighter", true)
	var m: CargoPodMotion = job.crew[0]
	_run(job, LIMIT_S, false, func() -> bool: return m.phase == CargoPodMotion.Phase.CARRY)
	assert_eq(m.extend, 1.0)
	assert_eq(m.jaw_open, 0.0)
	assert_false(m.is_visible(), "behind the wall")
