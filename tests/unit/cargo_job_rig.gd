extends GutTest
## What the tests of a freighter's cargo work share (`CargoFerryJob` at the reference station's cargo bay with its doors): the plan of a
## hull, the clock, and how near blocks and pods come to each other outside the bay's back wall. Not a test file itself.

const DT: float = 0.1
const LIMIT_S: float = 1500.0
## Two pods' centres (a 6 m craft), a pod from a block not its own, and two blocks, m.
const CRAFT_GAP_M: float = 6.0
const CRAFT_BLOCK_M: float = 2.0
const BLOCK_GAP_M: float = 1.0

## One step of the clock, s (a longer one for the long sweeps).
var step_s: float = DT
var bay: Dictionary = {}
var least_block: float = INF
var least_craft: float = INF
var nearest_craft: String = ""
var least_craft_block: float = INF
## Times the doors began to open.
var openings: int = 0
var _was_shut: bool = true


func before_all() -> void:
	var hardpoints := StationHardpoints.from_manifest(MeshAssets.read_manifest(Station.ASSET_ID))
	bay = hardpoints.cargo_bay if hardpoints.valid else {}


func before_each() -> void:
	_reset()


func _reset() -> void:
	least_block = INF
	least_craft = INF
	least_craft_block = INF
	openings = 0
	_was_shut = true


func _plan(hull: String) -> CargoFerryPlan:
	return CargoFerryPlan.for_freighter(bay, FreighterCargo.chunk_boxes_of(hull),
			Hardpoints.load_collision_only(ShipSpec.ASSET_ROOT.path_join(hull).path_join("hardpoints.json")))


# Steps the job until `until` (else until its blocks are done), with fighting near while `alarm`; seconds.
func _run(job: CargoFerryJob, limit_s: float, until: Callable = Callable(), alarm: bool = false) -> float:
	var t: float = 0.0
	while t < limit_s and not (until.call() if until.is_valid() else job.cargo_done()):
		for m: CargoPodMotion in job.crew:
			m.step(step_s, alarm)
		job.update(step_s)
		t += step_s
		_measure(job)
	return t


static func _box(p: FerryPod) -> AABB:
	return p.pose() * AABB(-p.trip.size * 0.5, p.trip.size)


func _measure(job: CargoFerryJob) -> void:
	if job.gate.doors.is_shut() != _was_shut:
		openings += 1 if _was_shut else 0
		_was_shut = not _was_shut
	var boxes: Dictionary = {}
	for p: FerryPod in job.pods:
		if not p.inside_wall() and (not p.done() or p.aboard()):
			boxes[p] = _box(p)
	var present: Array = boxes.keys()
	for i: int in present.size():
		for j: int in range(i + 1, present.size()):
			if not (present[i].aboard() and present[j].aboard()):
				least_block = minf(least_block, CargoFerryPlan._gap(boxes[present[i]], boxes[present[j]]))
	for a: int in job.crew.size():
		var m: CargoPodMotion = job.crew[a]
		if not _seen(job, m):
			continue
		for b: int in range(a + 1, job.crew.size()):
			if _seen(job, job.crew[b]):
				var apart: float = m.position.distance_to(job.crew[b].position)
				if apart < least_craft:
					least_craft = apart
					nearest_craft = "pods %d and %d, %s and %s, at %s" % [a, b, m.phase_name(), job.crew[b].phase_name(), m.position]
		for p: FerryPod in present:
			if p != m.pod:
				least_craft_block = minf(least_craft_block, CargoFerryPlan._clearance(m.position, [boxes[p]] as Array[AABB]))


# Whether pod `m` is this side of the back wall.
static func _seen(job: CargoFerryJob, m: CargoPodMotion) -> bool:
	return m.is_visible() and m.position.z < job.gate.wall_z


func _assert_apart(label: String) -> void:
	assert_gt(least_block, BLOCK_GAP_M, "%s: blocks never touch (%.1f m)" % [label, least_block])
	assert_gte(least_craft, CRAFT_GAP_M, "%s: pods keep apart (%.1f m, %s)" % [label, least_craft, nearest_craft])
	assert_gte(least_craft_block, CRAFT_BLOCK_M, "%s: a pod keeps off the others' blocks (%.1f m)" % [label, least_craft_block])
