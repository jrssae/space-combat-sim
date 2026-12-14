class_name StationAbViews
extends RefCounted
## Where the station comparison puts its camera (scripts/station_ab_node.gd), worked out from the model itself: its manifest's
## hardpoints when they are real, its pieces' boxes otherwise, and its meshes' vertices for how far the hull is. Everything is in
## the station's frame with the drum at angle 0, so the same rules fit a station of any length.

const FOV_DEG: float = 50.0
## The path: metres from the nearest hull point on one bearing (starboard, above, ahead), then in along the docking axis.
const PATH_M: Array[float] = [30000.0, 10000.0, 4000.0, 2000.0, 500.0]
const PATH_BEARING: Vector3 = Vector3(0.8, 0.3, -0.55)
const DOCKING_M: Array[float] = [4000.0, 2000.0, 1000.0, 500.0, 200.0]
## `side_full`: the hull's length fills this share of the picture's width, on a 16:9 view.
const FULL_SHARE: float = 0.9
const ASPECT: float = 16.0 / 9.0
const BOW_BEARING: Vector3 = Vector3(0.25, 0.15, -1.0)
const SIDE_BEARING: Vector3 = Vector3(1.0, 0.12, 0.0)
const FAR_BEARING: Vector3 = Vector3(0.45, 0.25, -1.0)
## Most hull vertices kept for the distance, and how close to it the camera is brought, m.
const MAX_POINTS: int = 20000
const STEP_M: float = 1.0

## Whether the aim points come from real hardpoints, or stand-ins from the pieces' boxes.
var from_hardpoints: bool = false
var points := PackedVector3Array()
var box := AABB()
var mouth := Vector3.ZERO
var mouth_out := Vector3.FORWARD
var bay := Vector3.ZERO
var bay_out := Vector3.RIGHT


static func make(manifest: Dictionary, hull_points: PackedVector3Array) -> StationAbViews:
	var made := StationAbViews.new()
	made.points = hull_points
	var drum: Dictionary = (manifest["pieces"] as Dictionary)["drum"]
	var pivot: Vector3 = _vector(drum.get("pivot", [0.0, 0.0, 0.0]))
	var drum_box: AABB = _box(drum)
	drum_box.position += pivot
	made.box = drum_box.merge(_box((manifest["pieces"] as Dictionary)["frame"]))
	var raw: Dictionary = manifest.get("hardpoints", {}) if manifest.get("hardpoints") is Dictionary else {}
	var hp: StationHardpoints = StationHardpoints.from_manifest(manifest)
	if hp.valid and not bool(raw.get("placeholder", false)):
		made.from_hardpoints = made._read_hardpoints(hp, pivot, drum_box)
	if not made.from_hardpoints:
		made._stand_in(drum_box)
	return made


## The samples to measure, in order: `name`, `kind` (`path`, `docking`, `shot`), `at`, `aim` and `hull_m` (metres to the nearest
## hull vertex).
func samples() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var centre: Vector3 = box.get_center()
	var bow := Vector3(centre.x, centre.y, box.position.z + 0.12 * box.size.z)
	var full_m: float = 0.5 * box.size.z / FULL_SHARE / (tan(deg_to_rad(0.5 * FOV_DEG)) * ASPECT)
	for d: float in PATH_M:
		out.append(_sample("hull_%s" % label(d), "path", _off_hull(centre, PATH_BEARING, d), centre))
	for d: float in DOCKING_M:
		out.append(_sample("docking_%s" % label(d), "docking", mouth + mouth_out * d, mouth))
	out.append(_sample("bow_4km", "shot", _off_hull(bow, BOW_BEARING, 4000.0), bow))
	out.append(_sample("side_10km", "shot", _off_hull(centre, SIDE_BEARING, 10000.0), centre))
	out.append(_sample("side_full", "shot", centre + SIDE_BEARING.normalized() * full_m, centre))
	out.append(_sample("dock_500m", "shot", mouth + mouth_out * 500.0, mouth))
	out.append(_sample("cobra_200m", "shot", bay + (bay_out + Vector3(0.0, 0.15, -0.35)).normalized() * 200.0, bay))
	out.append(_sample("far_30km", "shot", _off_hull(centre, FAR_BEARING, 30000.0), centre))
	return out


static func label(metres: float) -> String:
	return "%dkm" % roundi(metres / 1000.0) if metres >= 1000.0 else "%dm" % roundi(metres)


## Metres from `at` to the nearest hull vertex.
func clearance(at: Vector3) -> float:
	var best: float = INF
	for p: Vector3 in points:
		best = minf(best, at.distance_squared_to(p))
	return sqrt(best)


func _sample(name: String, kind: String, at: Vector3, aim: Vector3) -> Dictionary:
	return {"name": name, "kind": kind, "at": at, "aim": aim, "hull_m": clearance(at)}


# The first point met coming in along `bearing` toward `from` that stands `d` metres off the nearest hull vertex.
func _off_hull(from: Vector3, bearing: Vector3, d: float) -> Vector3:
	var out: Vector3 = bearing.normalized()
	var t: float = 2.0 * box.size.length() + d
	for i: int in 100:
		var spare: float = clearance(from + out * t) - d
		if spare < STEP_M or t <= 0.0:
			break
		t -= spare
	return from + out * t


# The docking mouth and the Cobra bay that faces starboard most; false when they do not lie on this model.
func _read_hardpoints(hp: StationHardpoints, pivot: Vector3, drum_box: AABB) -> bool:
	if not hp.main_docking_bay.has("main_docking_bay_mouth") or hp.cobra_bays.is_empty():
		return false
	mouth = (hp.main_docking_bay["main_docking_bay_mouth"] as Vector3) + pivot
	var approach: Array = hp.main_docking_bay.get("main_docking_bay_approach", [])
	if not approach.is_empty():
		mouth_out = ((approach[0] as Vector3) + pivot - mouth).normalized()
	var facing: float = -INF
	for entry: Dictionary in hp.cobra_bays:
		var normal: Vector3 = (entry["normal"] as Vector3).normalized()
		if normal.x > facing + 0.01:
			facing = normal.x
			bay = (entry["door"] as Vector3) + pivot
			bay_out = normal
	var near: AABB = drum_box.grow(0.05 * drum_box.size.length())
	return mouth_out.is_normalized() and near.has_point(mouth) and near.has_point(bay)


# No hardpoints: the mouth is the drum's front on its axis, the bay the outermost starboard vertex of the drum's forward third.
func _stand_in(drum_box: AABB) -> void:
	var centre: Vector3 = drum_box.get_center()
	mouth = Vector3(centre.x, centre.y, drum_box.position.z)
	mouth_out = Vector3.FORWARD
	bay_out = Vector3.RIGHT
	bay = Vector3(drum_box.end.x, centre.y, drum_box.position.z + 0.2 * drum_box.size.z)
	var best: float = -INF
	for p: Vector3 in points:
		if drum_box.has_point(p) and p.z < drum_box.position.z + drum_box.size.z / 3.0 and p.x > best:
			best = p.x
			bay = p


static func _box(piece: Dictionary) -> AABB:
	var lo: Vector3 = _vector(piece.get("aabb_min", [0.0, 0.0, 0.0]))
	return AABB(lo, _vector(piece.get("aabb_max", [0.0, 0.0, 0.0])) - lo)


static func _vector(value: Array) -> Vector3:
	return Vector3(float(value[0]), float(value[1]), float(value[2]))
