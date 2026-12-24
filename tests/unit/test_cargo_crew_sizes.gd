extends GutTest
## The cargo work with fewer cargo pods than its blocks ask for (another freighter's crew or the cargo scene has the rest), at the
## reference station's cargo bay with its doors: every Saturn is loaded by any number of pods from the first, unloaded by few, and loaded
## by pods that join while the work goes on. The longest of these fits the time a freighter waits at its hold point.

const DT: float = 0.2
const HULLS: Array[String] = ["saturn_3_freighter", "saturn_4_transport", "saturn_4_tanker", "saturn_8_transport", "saturn_8_tanker"]

var bay: Dictionary = {}


func before_all() -> void:
	var hardpoints := StationHardpoints.from_manifest(MeshAssets.read_manifest(Station.ASSET_ID))
	bay = hardpoints.cargo_bay if hardpoints.valid else {}


func _plan(hull: String) -> CargoFerryPlan:
	return CargoFerryPlan.for_freighter(bay, FreighterCargo.chunk_boxes_of(hull),
			Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(hull).path_join("hardpoints.json")))


# Seconds until `crafts` pods have carried all of the plan's blocks, any more the job wants joining at `join_s` (none when below 0).
func _seconds(plan: CargoFerryPlan, loading: bool, crafts: int, join_s: float = -1.0) -> float:
	var job := CargoFerryJob.create(plan, loading, PackedStringArray(), crafts)
	job.gate = CargoDoorGate.for_bay(bay)
	job.steps_gate = true
	job.berth()
	var t: float = 0.0
	while t < DockingPlan.WAIT_S and not job.cargo_done():
		while join_s >= 0.0 and t >= join_s and job.crew.size() < job.crafts_wanted():
			job.add_craft()
		for m: CargoPodMotion in job.crew:
			m.step(DT, false)
		job.update(DT)
		t += DT
	assert_eq(job.pods_done(), plan.trips.size(), "every block carried")
	return t


# Every Saturn worked by each of `more` pods above the fewest its blocks need (as many as a convoy has at most).
func _check_crews(loading: bool, more: Array) -> void:
	for hull: String in HULLS:
		var plan: CargoFerryPlan = _plan(hull)
		assert_true(plan.valid, plan.error)
		var fewest: int = plan.trips[0].bot_count()
		for extra: int in more:
			var crafts: int = fewest + extra
			if crafts <= CargoFerryJob.CONVOY_MAX:
				assert_lt(_seconds(plan, loading, crafts), DockingPlan.WAIT_S, "%s with %d pods, within the freighter's wait" % [hull, crafts])


func test_any_number_of_pods_loads_every_saturn() -> void:
	_check_crews(true, range(CargoFerryJob.CONVOY_MAX))


func test_few_pods_unload_every_saturn() -> void:
	_check_crews(false, [0, 1, 4])


func test_pods_that_join_while_a_saturn_is_loaded_never_stop_the_work() -> void:
	# The crews and moments at which one pod flying home and a block waiting in the wall once waited for each other, and others.
	for crews: Array in [["saturn_8_tanker", [2, 6, 7]], ["saturn_8_transport", [1, 3]], ["saturn_4_transport", [1]],
			["saturn_4_tanker", [2]], ["saturn_3_freighter", [1]]]:
		var plan: CargoFerryPlan = _plan(crews[0])
		for crafts: int in crews[1]:
			for join_s: float in [40.0, 150.0, 270.0]:
				var t: float = _seconds(plan, true, crafts, join_s)
				assert_lt(t, DockingPlan.WAIT_S, "%s with %d pods, the rest from %.0f s" % [crews[0], crafts, join_s])
