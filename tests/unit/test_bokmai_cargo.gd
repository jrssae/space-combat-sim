extends GutTest
## The Bokmai's cargo pods as cargo blocks (M10-T97, Q131 item 5): the station's cargo pods carry them like a Saturn's blocks, each
## sliding off the spindle it rides before they take it, so the outermost comes off first and goes on last (first in, last out).
## Needs the generated brakiri_bokmai asset.

const DT: float = 0.1
const HULL: String = "brakiri_bokmai"
const BAY: Dictionary = {
	"cargo_bay_hold": Vector3(0.0, 339.0, -4700.0), "cargo_bay_entry": Vector3(0.0, 339.0, -3534.0),
	"cargo_bay_clear_min": Vector3(-32.1, 327.5, -3580.0), "cargo_bay_clear_max": Vector3(32.1, 354.2, -3512.0),
}
## Outermost (nearest the spindle's open aft end) first.
const UNLOAD_ORDER: Array[String] = ["pod_aft", "pod_mid", "pod_fwd"]


func _plan() -> CargoFerryPlan:
	return CargoFerryPlan.for_freighter(BAY, FreighterCargo.chunk_boxes_of(HULL),
			Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(HULL).path_join("hardpoints.json")))


func _ready_or_pending() -> bool:
	if FreighterCargo.chunk_boxes_of(HULL).is_empty():
		pending("the brakiri_bokmai asset is not generated")
		return false
	return true


# Runs `job` to its end, noting the order its blocks are done in and, each tick, `watch`.
func _run(job: CargoFerryJob, watch: Callable = Callable()) -> Array[String]:
	var order: Array[String] = []
	var t: float = 0.0
	while t < 1200.0 and not job.cargo_done():
		for m: CargoPodMotion in job.crew:
			m.step(DT, false)
		job.update()
		t += DT
		for p: FerryPod in job.pods:
			if p.done() and not order.has(p.trip.pod_name):
				order.append(p.trip.pod_name)
		if watch.is_valid():
			watch.call()
	return order


func test_the_pods_are_cargo_blocks_innermost_first() -> void:
	if not _ready_or_pending():
		return
	var pods: Array[String] = []
	for entry: Dictionary in FreighterCargo.chunk_boxes_of(HULL):
		if FreighterCargo.is_cargo(String(entry["name"])):
			pods.append(String(entry["name"]))
			assert_gt(float(entry["slide_m"]), 0.0, "%s rides a spindle" % entry["name"])
	assert_eq(pods, ["pod_fwd", "pod_mid", "pod_aft"])


func test_the_plan_takes_the_outermost_off_first_each_slid_off_its_spindle_and_taken_past_the_stern() -> void:
	if not _ready_or_pending():
		return
	var plan: CargoFerryPlan = _plan()
	assert_true(plan.valid, plan.error)
	var names: Array[String] = []
	for trip: CargoTrip in plan.trips:
		names.append(trip.pod_name)
		var start: Vector3 = trip.pose_at(0.0).origin
		var slid: Vector3 = trip.pose_at(trip.stops[0]).origin
		assert_almost_eq(slid.x, start.x, 0.01, "%s slides straight along its spindle" % trip.pod_name)
		assert_almost_eq(slid.y, start.y, 0.01, trip.pod_name)
		assert_gt(slid.z - trip.size.z * 0.5, plan.stern_z, "%s is clear of the stern before it is lifted" % trip.pod_name)
		assert_almost_eq(trip.grab_s[0], trip.stops[0], 0.01, "%s: its cargo pod takes it there, off the spindle" % trip.pod_name)
	assert_eq(names, UNLOAD_ORDER)


func test_each_later_pods_crew_waits_beside_the_way_while_the_one_before_is_carried_off() -> void:
	if not _ready_or_pending():
		return
	var plan: CargoFerryPlan = _plan()
	assert_true(plan.valid, plan.error)
	assert_eq(plan.trips[0].wait_s.size(), 0, "the first has no one to wait for")
	var spots: Array[Vector3] = []
	for b: int in range(1, plan.trips.size()):
		var trip: CargoTrip = plan.trips[b]
		assert_eq(trip.wait_s.size(), 1, trip.pod_name)
		var spot: Vector3 = trip.out_routes[0].point_at(trip.wait_s[0])
		var hold: Vector3 = trip.bot_position(0, trip.grab_s[0])
		var clear: float = trip.size.x * 0.5 + CargoFerryPlan.STAGE_CLEAR_M
		assert_gt(absf(spot.x - hold.x), clear, "%s waits beside its way in, clear of a block on it" % trip.pod_name)
		for other: Vector3 in spots:
			assert_gt(spot.distance_to(other), CargoFerryPlan.CRAFT_CLEAR_M, "%s waits at a spot of its own" % trip.pod_name)
		spots.append(spot)
		for a: int in b:
			assert_true(plan.conflicts(a, b), "all are taken at one spot")
			assert_true(plan.staged(a, b), "%s's crew has somewhere to wait while %s goes" % [trip.pod_name, plan.trips[a].pod_name])


func test_a_pod_sliding_any_way_but_aft_is_not_planned() -> void:
	if not _ready_or_pending():
		return
	var chunks: Array[Dictionary] = FreighterCargo.chunk_boxes_of(HULL)
	for entry: Dictionary in chunks:
		if entry.has("slide"):
			assert_almost_eq((entry["slide"] as Vector3).dot(Vector3.BACK), 1.0, 1e-4, "%s slides aft" % entry["name"])
			entry["slide"] = Vector3.RIGHT
	var plan: CargoFerryPlan = CargoFerryPlan.for_freighter(BAY, chunks,
			Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(HULL).path_join("hardpoints.json")))
	assert_false(plan.valid)
	assert_string_contains(plan.error, "not aft")


func test_a_full_unload_then_load_goes_first_in_last_out() -> void:
	if not _ready_or_pending():
		return
	var plan: CargoFerryPlan = _plan()
	var unload := CargoFerryJob.create(plan, false)
	unload.berth()
	var by_name: Dictionary = {}
	for p: FerryPod in unload.pods:
		by_name[p.trip.pod_name] = p
	var seen: Dictionary = {"early": false}
	# Unloading, a pod leaves its slot only once the one aft of it is off the spindle.
	var order: Array[String] = _run(unload, func() -> void:
		for k: int in range(1, UNLOAD_ORDER.size()):
			var outer: FerryPod = by_name[UNLOAD_ORDER[k - 1]]
			if (by_name[UNLOAD_ORDER[k]] as FerryPod).moved() and outer.s < outer.trip.stops[0] - 0.01:
				seen["early"] = true)
	assert_true(unload.cargo_done(), "unloaded")
	assert_eq(order, UNLOAD_ORDER, "outermost first")
	assert_false(seen["early"], "no pod slides into the one still on the spindle aft of it")
	var load := CargoFerryJob.create(plan, true)
	load.berth()
	assert_eq(load.pods[0].trip.pod_name, "pod_fwd", "loading, the innermost first")
	by_name.clear()
	for p: FerryPod in load.pods:
		by_name[p.trip.pod_name] = p
	seen["early"] = false
	# Loading, a pod comes onto the spindle only once the one forward of it is on.
	order = _run(load, func() -> void:
		for k: int in range(UNLOAD_ORDER.size() - 1):
			var outer: FerryPod = by_name[UNLOAD_ORDER[k]]
			if outer.s < outer.trip.stops[0] - 0.01 and not (by_name[UNLOAD_ORDER[k + 1]] as FerryPod).done():
				seen["early"] = true)
	assert_true(load.cargo_done(), "loaded")
	assert_eq(order, ["pod_fwd", "pod_mid", "pod_aft"], "innermost first")
	assert_false(seen["early"], "no pod goes onto the spindle before the one inboard of it is on")


func test_a_block_in_anothers_way_waits_for_it_and_its_pod_waits_on_its_way_and_loading_the_reverse() -> void:
	if not _ready_or_pending():
		return
	var plan: CargoFerryPlan = _plan()
	var unload := CargoFerryJob.create(plan, false)
	unload.berth()
	var outer: FerryPod = unload.pods[0]
	var inner: FerryPod = unload.pods[1]
	var clear: float = plan.clear_z(0, 1) + CargoFerryPlan.CREW_REACH_M
	var spot: Vector3 = inner.trip.out_routes[0].point_at(plan.stage_s(0, 1, 0))
	var seen: Dictionary = {"early": false, "out_together": false, "waited_s": 0.0, "off_m": 0.0}
	_run(unload, func() -> void:
		if inner.moved() and not outer.done() and outer.rear_z() <= clear:
			seen["early"] = true
		for m: CargoPodMotion in unload.crew:
			if m.pod != inner:
				continue
			seen["out_together"] = seen["out_together"] or (m.is_visible() and outer.aboard())
			if m.at_stage():
				seen["waited_s"] += DT
				seen["off_m"] = maxf(seen["off_m"], m.position.distance_to(spot)))
	assert_true(unload.cargo_done())
	assert_true(seen["out_together"], "unloading, the inner block's pod is out while the outer one is still on")
	assert_gt(seen["waited_s"], 1.0, "it waits on its way")
	assert_lt(seen["off_m"], 0.1, "at its own spot")
	assert_false(seen["early"], "and the inner block stays until the outer one is past `clear_z`")
	# Loading, the inner block goes on first and its pod backs off; the outer one comes no nearer until it has.
	var load := CargoFerryJob.create(plan, true)
	load.berth()
	var first: FerryPod = load.pods[0]
	var later: FerryPod = load.pods[1]
	var near: float = plan.clear_z(1, 2) + CargoFerryPlan.CREW_REACH_M
	var load_seen: Dictionary = {"early": false, "out_together": false, "backed_off": false}
	_run(load, func() -> void:
		if later.rear_z() < near - 0.5 and not first.done():
			load_seen["early"] = true
		load_seen["out_together"] = load_seen["out_together"] or (later.moved() and not first.done())
		for m: CargoPodMotion in load.crew:
			load_seen["backed_off"] = load_seen["backed_off"] or (m.pod == first and m.phase == CargoPodMotion.Phase.BACK and m.at_stage()))
	assert_true(load.cargo_done())
	assert_false(load_seen["early"], "loading, the outer block comes near only once the inner one is on")
	assert_true(load_seen["out_together"], "but it is out of the bay before then")
	assert_true(load_seen["backed_off"], "and the inner one's pod backed off to its spot")


func test_one_or_two_pods_load_and_unload_it_too() -> void:
	if not _ready_or_pending():
		return
	for loading: bool in [false, true]:
		for crafts: int in [1, 2]:
			var job := CargoFerryJob.create(_plan(), loading, PackedStringArray(), crafts)
			job.berth()
			var order: Array[String] = _run(job)
			assert_true(job.cargo_done(), "%s with %d" % ["loading" if loading else "unloading", crafts])
			assert_eq(order.size(), UNLOAD_ORDER.size())


func test_the_bokmai_has_its_own_time_both_ways() -> void:
	if not _ready_or_pending():
		return
	CargoLoadTime.reset()
	for loading: bool in [false, true]:
		var seconds: float = CargoLoadTime.job_seconds_at(BAY, &"brakiri_bokmai", loading, DT)
		assert_gt(seconds, 0.0, "the cargo pods' job runs (%s)" % ("loading" if loading else "unloading"))
		assert_lt(seconds, CargoLoadTime.LIMIT_S, "and ends")
	var part: float = CargoLoadTime.job_seconds_at(BAY, &"brakiri_bokmai", false, DT, PackedStringArray(["pod_aft"]))
	assert_lt(part, CargoLoadTime.job_seconds_at(BAY, &"brakiri_bokmai", false, DT), "one pod off takes less than all three")


# The albedo map a mesh's first surface draws with ("" when it has none).
func _albedo_path(mesh: Mesh) -> String:
	var material := mesh.surface_get_material(0) as BaseMaterial3D if mesh != null and mesh.get_surface_count() > 0 else null
	return material.albedo_texture.resource_path if material != null and material.albedo_texture != null else ""


func test_the_pods_draw_with_their_own_maps_not_the_hulls() -> void:
	if not _ready_or_pending():
		return
	# M10-T97: drawn with the hull's materials, the pod's faces read the hull's atlas and looked camouflaged.
	var dir: String = ShipSpec.ASSET_ROOT.path_join(HULL)
	var file: String = String((MeshAssets.read_manifest(HULL).get("pod", {}).get("mesh", {}) as Dictionary).get("file", ""))
	var pod: Mesh = MeshAssets.chunk_mesh(dir, file)
	assert_string_ends_with(_albedo_path(pod), "brakiri_bokmai_pod_albedo.png", "the mounted, carried and shed pods' paint")
	assert_string_ends_with(_albedo_path(MeshAssets.for_asset(HULL)), "brakiri_bokmai_albedo.png", "the hull keeps its own")
