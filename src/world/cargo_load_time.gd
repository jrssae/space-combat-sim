class_name CargoLoadTime
extends RefCounted
## How long a load or unload at Babylon 5's cargo bay takes (M10-T101, Q124: as long as the traffic's own cargo-bay visit). The one
## source is the traffic's: the station's cargo pods' job for the hull (`CargoFerryPlan.for_freighter`, `CargoFerryJob`), run
## here off screen tick by tick, undisturbed, with the hull at the bay's hold point, until its last block is on the hull or in the
## bay (the crew's flight home after it is not the freighter's wait); the Bokmai's blocks are its pods (M10-T97). A cargo vessel
## without cargo blocks of its own takes the traffic's reference freighter's time. The job is the convoy's (Q131, Q134: up to 8
## cargo pods, one wave), and a partly loaded ship's time counts only the blocks it still has to move. Where the bay has doors (the
## reference station's), the run has its own and counts their waits (`CargoDoorGate`). Pure; each answer is worked out once, kept.

## The tick the pods are stepped at, s: within half a percent of the game's 60 Hz, at a sixth of the cost (a Saturn 8 is ~0.1 s).
const STEP_S: float = 1.0 / 10.0
## The longest a job is run, s (the traffic's own limit on a freighter's wait).
const LIMIT_S: float = DockingPlan.WAIT_S

static var _asset_id: String = ""  # the station model the answers are for
static var _cache: Dictionary = {}  # "type:loading" -> seconds
static var _bay: Dictionary = {}


## Seconds a hull of `type` takes to load (`loading`) or unload the blocks named in `blocks` (all when empty); 0 when the station
## or the hull's asset is missing.
static func of(type: StringName, loading: bool, blocks: PackedStringArray = PackedStringArray()) -> float:
	_follow_model()
	var sorted: PackedStringArray = blocks.duplicate()
	sorted.sort()
	var key: String = "%s:%s:%s" % [type, loading, ",".join(sorted)]
	if not _cache.has(key):
		var seconds: float = job_seconds(type, loading, STEP_S, sorted)
		if seconds <= 0.0 and type != DockingPlan.FREIGHTER_TYPE:
			seconds = of(DockingPlan.FREIGHTER_TYPE, loading)
		_cache[key] = seconds
	return float(_cache[key])


## Forgets the kept answers (tests that swap assets).
static func reset() -> void:
	_cache.clear()
	_bay.clear()


## The pods' job for `type`'s own cargo blocks, run to its end at `step_s` a tick: seconds, or 0 when it has none or cannot be
## planned.
static func job_seconds(type: StringName, loading: bool, step_s: float = STEP_S,
		blocks: PackedStringArray = PackedStringArray()) -> float:
	return job_seconds_at(_cargo_bay(), type, loading, step_s, blocks)


## The same at the cargo bay `bay` (a station's hardpoints' `cargo_bay`).
static func job_seconds_at(bay: Dictionary, type: StringName, loading: bool, step_s: float = STEP_S,
		blocks: PackedStringArray = PackedStringArray()) -> float:
	var spec: ShipSpec = ShipCatalog.spec_for(type) if ShipCatalog.has_type(type) else null
	if spec == null or bay.is_empty():
		return 0.0
	var dir: String = ShipSpec.ASSET_ROOT.path_join(spec.asset_id)
	var chunks: Array[Dictionary] = FreighterCargo.chunk_boxes_of(spec.asset_id)
	var collision: Array[Dictionary] = Hardpoints.load_collision_only(dir.path_join("hardpoints.json"))
	var has_cargo: bool = false
	for entry: Dictionary in chunks:
		has_cargo = has_cargo or FreighterCargo.is_cargo(String(entry["name"]))
	if not has_cargo or collision.is_empty():
		return 0.0
	var plan: CargoFerryPlan = CargoFerryPlan.for_freighter(bay, chunks, collision)
	if not plan.valid or plan.trips.is_empty():
		return 0.0
	var job: CargoFerryJob = CargoFerryJob.create(plan, loading, blocks)
	if job.pods.is_empty():
		return 0.0
	job.berth()
	job.gate = CargoDoorGate.for_bay(bay)
	job.steps_gate = true
	var t: float = 0.0
	while t < LIMIT_S:
		for m: CargoPodMotion in job.crew:
			m.step(step_s, false)
		t += step_s
		job.update(step_s)
		if job.cargo_done():
			return t
	return LIMIT_S


# Forgets the kept answers when the station model in use is another one.
static func _follow_model() -> void:
	var asset_id: String = StationModel.current_id()
	if asset_id != _asset_id:
		reset()
		_asset_id = asset_id


static func _cargo_bay() -> Dictionary:
	_follow_model()
	if _bay.is_empty():
		var hardpoints := StationHardpoints.from_manifest(MeshAssets.read_manifest(_asset_id))
		if hardpoints.valid:
			_bay = hardpoints.cargo_bay
	return _bay
