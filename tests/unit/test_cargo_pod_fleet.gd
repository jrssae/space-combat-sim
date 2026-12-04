extends GutTest
## The cargo pods in a `CargoPodFleet` (M7-T34; T30's ferry bots in a `BotFleet` before): they hang from the frame, hide in the
## bay's wall while raiders hold them up and come back `CargoRaidWatch.RESUME_S` after (M10-T101, Q134). A bare fleet on plain
## nodes. The Saturn and the raiders themselves are in the integration test.

const DT: float = 1.0 / 60.0
const BAY: Dictionary = {
	"cargo_bay_hold": Vector3(0.0, 339.0, -4700.0), "cargo_bay_entry": Vector3(0.0, 339.0, -3534.0),
	"cargo_bay_clear_min": Vector3(-32.1, 327.5, -3580.0), "cargo_bay_clear_max": Vector3(32.1, 354.2, -3512.0),
}

var origin: Node3D
var frame_parent: Node3D
var fleet: CargoPodFleet
var plan: CargoFerryPlan


func before_each() -> void:
	origin = Node3D.new()
	frame_parent = Node3D.new()
	origin.add_child(frame_parent)
	add_child_autofree(origin)
	fleet = CargoPodFleet.new()
	fleet.build_on(origin, frame_parent)
	fleet.set_physics_process(false)
	origin.add_child(fleet)
	plan = CargoFerryPlan.build(BAY, Hardpoints.load_collision_only(CargoPodScene.HARDPOINTS))
	var cycle_s: float = CargoPodScene.trip_seconds(plan)
	for lane: int in 5:
		var routes: Array[BotRoute] = plan.routes_for(lane)
		var m := CargoPodMotion.new()
		m.setup(routes[0], routes[1], Vector3.UP, 3.0 * float(lane))
		CargoPodScene.warm(m, cycle_s * float(lane) / 5.0)
		fleet.add_pod(m)


func _step(seconds: float) -> void:
	for i: int in int(seconds / DT):
		fleet._physics_process(DT)


func test_the_pods_hang_from_the_frame_and_are_ambient() -> void:
	assert_eq(fleet.pods.size(), 5)
	for craft: CargoPodCraft in fleet.pods:
		assert_eq(craft.get_parent(), frame_parent, "on the frame: they never turn with the drum")
		assert_not_null(craft.rig, "the cargo pod's model and arms")
		assert_eq(craft.find_children("*", "Targetable", true, false).size(), 0)
		assert_eq(craft.find_children("*", "CollisionObject3D", true, false).size(), 0)


func test_they_fly_the_route_in_the_stations_frame() -> void:
	_step(10.0)
	for craft: CargoPodCraft in fleet.pods:
		assert_almost_eq(craft.position, craft.motion.position, Vector3.ONE * 1e-5)
	origin.global_position += Vector3(5000.0, -300.0, 12000.0)
	for craft: CargoPodCraft in fleet.pods:
		assert_almost_eq(origin.to_local(craft.global_position), craft.motion.position, Vector3.ONE * 1e-3, "a rebase changes nothing on the station")


func test_raiders_send_every_pod_inside_and_10_s_after_the_last_they_go_again() -> void:
	_step(5.0)
	for i: int in 24:
		fleet.note_raider()
		_step(5.0)
	assert_true(fleet.raided())
	assert_eq(fleet.hidden_count(), 5, "all inside the bay's wall (none visible)")
	for craft: CargoPodCraft in fleet.pods:
		assert_false(craft.visible)
	_step(CargoRaidWatch.RESUME_S - 5.0 - 0.5)
	assert_true(fleet.raided(), "still held just short of the wait")
	_step(1.0)
	assert_false(fleet.raided(), "resumed %.0f s after the last raider" % CargoRaidWatch.RESUME_S)
	_step(CargoPodMotion.HIDDEN_S + 3.0 * 5.0 + 20.0)
	assert_lt(fleet.hidden_count(), 5, "out again after the quiet")
	var trips: int = 0
	_step(400.0)
	for craft: CargoPodCraft in fleet.pods:
		trips += craft.motion.trips
	assert_gt(trips, 3, "and shuttling")


func test_pods_hide_holds_them_in_and_clear_removes_them() -> void:
	DebugConsole.registry.execute("pods hide")
	_step(150.0)
	assert_eq(fleet.hidden_count(), 5)
	DebugConsole.registry.execute("pods show")
	assert_false(fleet.held_in)
	fleet.clear()
	assert_eq(fleet.pods.size(), 0)
	assert_eq(frame_parent.get_child_count(), 0, "the pods are gone from the frame")


func test_with_a_crew_the_station_crews_alarms_hold_nothing() -> void:
	# M10-T101, Q131 and Q134: the crew's log places every grid shot at its gun, and the heavy cannons beside the bay reach 6 km, so
	# the pods heard a fight anywhere off the bow. Only raiders with the pods' work in reach hold them now.
	var crew := BotFleet.new()
	assert_true(crew.build_on(origin, origin, BotData.load_file(), BoxMesh.new()))
	crew.set_physics_process(false)
	origin.add_child(crew)
	var pods := CargoPodFleet.new()
	pods.build_on(origin, frame_parent, crew)
	crew.note_combat_at(origin.to_global(plan.entry))
	crew.note_combat_everywhere()
	pods._refresh_alarms()
	assert_false(pods.raided(), "the station's guns firing beside the bay hold nothing")
	pods.note_raider()
	assert_true(pods.raided(), "a raider in reach does")
	pods.free()


func test_the_bay_has_eight_cargo_pods_and_counts_every_one_out_or_in() -> void:
	assert_eq(CargoPodFleet.CAPACITY, 8)
	assert_eq(fleet.free_capacity(), 3, "five shuttling: three left for a freighter")
	for i: int in 4:
		var m := CargoPodMotion.new()
		m.setup(plan.routes_for(0)[0], plan.routes_for(0)[1], Vector3.UP, 0.0)
		fleet.add_pod(m)
	assert_eq(fleet.free_capacity(), 0, "never below none")


func test_a_finished_jobs_crew_flies_home_and_is_taken_off_inside() -> void:
	# M10-T101: the freighter is done as its last block goes on; its crew still out flies home on its own.
	var out: CargoPodCraft = fleet.pods[0]
	var home: CargoPodCraft = fleet.pods[1]
	_step(1.0)
	while out.motion.phase == CargoPodMotion.Phase.HIDDEN:
		_step(1.0)
	out.motion.retire = true
	home.motion._enter_hidden()
	home.motion.retire = true
	_step(DT * 2.0)
	assert_false(is_instance_valid(home), "one already inside goes at once")
	assert_true(is_instance_valid(out), "one still out keeps flying")
	assert_eq(fleet.pods.size(), 4)
	for i: int in 400:
		if not is_instance_valid(out):
			break
		_step(1.0)
	assert_false(is_instance_valid(out), "and goes once it is home")
	assert_eq(fleet.pods.size(), 3)
