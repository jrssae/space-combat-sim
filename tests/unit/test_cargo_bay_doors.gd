extends GutTest
## The reference station's cargo bay doors as the cargo pods' traffic sees them (`CargoDoorGate`): they open for a mover waiting to
## cross and shut for one waiting at the back wall, stay open while anything is in the doorway, and every Saturn's and the
## Bokmai's unload and load runs through them: blocks and pods cross the doors' plane only while they stand open, go into the back
## wall or come out of it only while they are shut, blocks lie behind them on up to four lanes side by side, two on one lane only
## when they fly as one formation, with room between them, and the job still finishes.

const DT: float = 0.1
const LIMIT_S: float = 1800.0
const HULLS: Array[String] = ["saturn_3_freighter", "saturn_4_transport", "saturn_8_transport", "saturn_8_tanker",
		"brakiri_bokmai"]

var bay: Dictionary = {}
## Over a run: ticks something lay across the doors' plane, and those where the doors were not open then; what came out of or went
## into the wall, and while the doors were not shut; the most lanes with blocks and the most blocks behind them at once, and two
## strangers on one lane, or two blocks touching.
var crossing_ticks: int = 0
var crossing_unopen: Array[String] = []
var wall_changes: int = 0
var wall_unshut: Array[String] = []
var most_behind: int = 0
var most_blocks: int = 0
var crowded: Array[String] = []
var _seen: Dictionary = {}


func before_all() -> void:
	var hardpoints := StationHardpoints.from_manifest(MeshAssets.read_manifest(Station.ASSET_ID))
	bay = hardpoints.cargo_bay if hardpoints.valid else {}


func before_each() -> void:
	crossing_ticks = 0
	crossing_unopen.clear()
	wall_changes = 0
	wall_unshut.clear()
	most_behind = 0
	most_blocks = 0
	crowded.clear()
	_seen = {}


static func _gate_at(plane: float, wall: float) -> CargoDoorGate:
	var gate := CargoDoorGate.new()
	gate.plane_z = plane
	gate.wall_z = wall
	gate.doors.open_s = 1.0
	gate.doors.close_s = 1.0
	return gate


func test_the_doors_open_for_a_mover_waiting_and_shut_for_one_at_the_wall() -> void:
	var gate := _gate_at(0.0, 100.0)
	assert_false(gate.target_open(), "shut with nothing waiting")
	gate.report(&"a", CargoDoorGate.PASS)
	assert_true(gate.target_open(), "open for one waiting to cross")
	gate.report(&"b", CargoDoorGate.WALL)
	assert_false(gate.target_open(), "shut first for one at the wall")
	gate.report(&"a", CargoDoorGate.PASS | CargoDoorGate.DOORWAY)
	assert_true(gate.target_open(), "never while something is in the doorway")
	for i: int in 12:
		gate.report(&"a", CargoDoorGate.PASS | CargoDoorGate.DOORWAY)
		gate.report(&"b", CargoDoorGate.WALL)
		gate.step(DT)
	assert_true(gate.may_cross() and not gate.may_wall(), "open: through, not into the wall")
	gate.report(&"a", CargoDoorGate.PASS)
	gate.step(DT)
	assert_false(gate.may_cross(), "closing: no one goes into the doorway")
	for i: int in 12:
		gate.report(&"a", CargoDoorGate.PASS)
		gate.report(&"b", CargoDoorGate.WALL)
		gate.step(DT)
	assert_true(gate.may_wall(), "shut: into the wall")


func test_open_they_stay_so_for_a_block_still_coming_in() -> void:
	var gate := _gate_at(0.0, 100.0)
	gate.report(&"b", CargoDoorGate.WALL | CargoDoorGate.COMING)
	assert_false(gate.target_open(), "shut, they stay shut for the wall")
	for i: int in 12:
		gate.report(&"b", CargoDoorGate.PASS)
		gate.step(DT)
	assert_true(gate.doors.is_open())
	gate.report(&"b", CargoDoorGate.WALL | CargoDoorGate.PASS | CargoDoorGate.COMING)
	assert_true(gate.target_open(), "open, they wait for the block on its way")
	gate.report(&"b", CargoDoorGate.WALL | CargoDoorGate.PASS)
	assert_false(gate.target_open(), "then shut for the wall")


func test_a_claim_lapses_when_its_source_stops_telling_it() -> void:
	var gate := _gate_at(0.0, 100.0)
	gate.report(&"a", CargoDoorGate.PASS)
	for i: int in CargoDoorGate.CLAIM_STEPS + 1:
		gate.step(DT)
	assert_false(gate.target_open(), "a source gone quiet asks nothing")
	gate.report(&"b", CargoDoorGate.DOORWAY)
	gate.forget(&"b")
	assert_false(gate.target_open())


func test_the_console_holds_them_either_way() -> void:
	var gate := _gate_at(0.0, 100.0)
	gate.doors.mode = AirlockDoors.Mode.OPEN
	assert_true(gate.target_open())
	gate.doors.mode = AirlockDoors.Mode.SHUT
	gate.report(&"a", CargoDoorGate.DOORWAY)
	assert_false(gate.target_open())


func test_the_reference_bay_has_doors_between_its_mouth_and_where_the_pods_go_in() -> void:
	if bay.is_empty():
		pending("the reference station is not built here")
		return
	var gate: CargoDoorGate = CargoDoorGate.for_bay(bay)
	assert_not_null(gate)
	var entry: Vector3 = bay["cargo_bay_entry"]
	var throat: Vector3 = bay["cargo_bay_clear_min"]
	assert_between(gate.plane_z, throat.z + 100.0, entry.z - 50.0)
	assert_gt(gate.wall_z, entry.z)
	assert_eq(bay["cargo_bay_doors_across"], Vector3.RIGHT)
	assert_null(CargoDoorGate.for_bay({"cargo_bay_clear_max": Vector3.ZERO}), "no doors, no gate")


func test_every_cargo_vessel_both_ways_passes_only_open_doors_and_works_only_behind_shut_ones() -> void:
	if bay.is_empty():
		pending("the reference station is not built here")
		return
	for hull: String in HULLS:
		for loading: bool in [false, true]:
			before_each()
			var label: String = "%s %s" % [hull, "load" if loading else "unload"]
			var plan: CargoFerryPlan = CargoFerryPlan.for_freighter(bay, FreighterCargo.chunk_boxes_of(hull),
					Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(hull).path_join("hardpoints.json")))
			assert_true(plan.valid, "%s: %s" % [label, plan.error])
			if not plan.valid:
				continue
			var job: CargoFerryJob = CargoFerryJob.create(plan, loading)
			job.gate = CargoDoorGate.for_bay(bay)
			job.steps_gate = true
			job.berth()
			var t: float = _run(job)
			assert_lt(t, LIMIT_S, "%s finishes (%.0f s)" % [label, t])
			assert_eq(job.pods_done(), job.pods.size(), "%s: every block carried" % label)
			assert_gt(crossing_ticks, 0, "%s: things crossed the doors' plane" % label)
			assert_eq(crossing_unopen, [] as Array[String], "%s: crossed only while open" % label)
			assert_gt(wall_changes, 0, "%s: things went into the wall or came out" % label)
			assert_eq(wall_unshut, [] as Array[String], "%s: in and out of the wall only while shut" % label)
			assert_between(most_behind, 1, job.gate.most_behind, "%s: blocks on no more lanes behind the doors than the room takes" % label)
			if loading:
				assert_eq(most_behind, mini(plan.trips.size(), job.gate.most_behind), "%s: all go out together" % label)
			if hull == "saturn_8_transport":
				assert_eq(most_blocks, 8, "%s: the whole formation behind the doors at once" % label)
			assert_eq(crowded, [] as Array[String], "%s: no strangers on one lane behind the doors, none touching" % label)
			gut.p("%s with the doors: %.0f s" % [label, t])


# Steps the job until every block is done and its pods are home (they cross the doors too), checking the doors every tick.
func _run(job: CargoFerryJob) -> float:
	var t: float = 0.0
	while t < LIMIT_S:
		if job.cargo_done() and job.crew_inside():
			break
		for m: CargoPodMotion in job.crew:
			m.step(DT, false)
		job.update(DT)
		t += DT
		_check(job, "%.1f s" % t)
	return t


func _check(job: CargoFerryJob, at: String) -> void:
	var gate: CargoDoorGate = job.gate
	var crossing: Array[String] = []
	var boxes: Array[AABB] = []
	var lanes: Dictionary = {}
	var behind: int = 0
	for i: int in job.pods.size():
		var p: FerryPod = job.pods[i]
		var box: AABB = p.trip.pose_at(p.s) * AABB(-p.trip.size * 0.5, p.trip.size)
		if not p.done() and box.position.z < gate.plane_z and box.end.z > gate.plane_z:
			crossing.append("block %d" % i)
		if not p.inside_wall() and box.end.z > gate.plane_z and not (p.done() and p.aboard()):
			behind += 1
			for other: int in lanes.get_or_add(p.trip.slot, []):
				if not job.plan.together(job.trip_of[i], other):
					crowded.append("block %d shares lane %d at %s" % [i, p.trip.slot, at])
			(lanes[p.trip.slot] as Array).append(job.trip_of[i])
		# In the back wall a block is in the station's store, hidden: more than four wait there for a lane.
		if not p.done() and not p.inside_wall():
			for k: int in boxes.size():
				if boxes[k].intersects(box):
					crowded.append("block %d touches another at %s" % [i, at])
			boxes.append(box)
		_seen_change("block %d" % i, p.inside_wall(), at, gate)
	for k: int in job.crew.size():
		var m: CargoPodMotion = job.crew[k]
		if m.is_visible() and absf(m.position.z - gate.plane_z) < CargoFerryPlan.CRAFT_HALF_M:
			crossing.append("pod %d" % k)
		_seen_change("pod %d" % k, not m.is_visible(), at, gate)
	most_behind = maxi(most_behind, lanes.size())
	most_blocks = maxi(most_blocks, behind)
	if not crossing.is_empty():
		crossing_ticks += 1
		if not gate.doors.is_open():
			crossing_unopen.append("%s at %s (%.2f open)" % [", ".join(crossing), at, gate.doors.fraction])


# Something went into the wall or came out of it this tick: the doors must be shut.
func _seen_change(key: String, in_wall: bool, at: String, gate: CargoDoorGate) -> void:
	if _seen.has(key) and bool(_seen[key]) != in_wall:
		wall_changes += 1
		if not gate.doors.is_shut():
			wall_unshut.append("%s %s at %s (%.2f open)" % [key, "in" if in_wall else "out", at, gate.doors.fraction])
	_seen[key] = in_wall
