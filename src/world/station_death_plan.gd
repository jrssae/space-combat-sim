class_name StationDeathPlan
extends RefCounted
## One way the station is seen to come apart (`data/station/death.json`): when the fire reaches each section, when that lets go, how much of
## it is burnt, and how its scraps fly. Pure: times are seconds after the death, places the station's frame, draws from a seed, so the same
## death plays the same way every time.

const PATH: String = "res://data/station/death.json"
## Where the open front of the docking sphere lies along the hull, and the docking bay's mouth in it, m (the station's frame).
const FACE_Z: float = -9094.0
const BAY_Z: float = -8990.0

var id: StringName = &""
var last_s: float = 0.0
var over_s: float = 0.0
## How long after the fire reaches a section it lets go, and how long it burns from then on until none is left.
var loose_s: float = 0.7
var burn_s: float = 3.4
var flashes: Array = []
var sounds: Array = []
var shot: CinematicShot = null

var _front: Array = []
var _apart: Dictionary = {}
var _scraps: Dictionary = {}
var _wreck: Dictionary = {}


## The names of the ways there are, in the file's order.
static func names() -> PackedStringArray:
	return PackedStringArray((JsonFile.object_if_any(PATH).get("variants", {}) as Dictionary).keys())


## The plan of variant `variant`; null when the file has no such one or it does not read.
static func load_variant(variant: StringName) -> StationDeathPlan:
	return from_data(JsonFile.object_if_any(PATH), variant)


static func from_data(data: Dictionary, variant: StringName) -> StationDeathPlan:
	var row: Dictionary = (data.get("variants", {}) as Dictionary).get(String(variant), {})
	if row.is_empty():
		return null
	var made: Dictionary = CinematicShot.from_dict(StringName("station_death_%s" % variant), row.get("shot"))
	if not bool(made["ok"]):
		push_error("StationDeathPlan: %s" % made["error"])
		return null
	var plan := StationDeathPlan.new()
	plan.id = variant
	plan.shot = made["shot"]
	plan.last_s = float(row["last_s"])
	plan.over_s = float(row["over_s"])
	plan.loose_s = float(data.get("loose_s", plan.loose_s))
	plan.burn_s = float(data.get("burn_s", plan.burn_s))
	plan.flashes = row.get("flashes", [])
	plan.sounds = row.get("sounds", [])
	plan._front = row["front"]
	plan._apart = row.get("apart", {})
	plan._scraps = data.get("scraps", {})
	plan._wreck = data.get("wreck", {})
	return plan


## When the fire reaches the place `z` along the hull.
func front_s(z: float) -> float:
	for i: int in _front.size() - 1:
		var a: Array = _front[i]
		var b: Array = _front[i + 1]
		var share: float = (z - float(a[1])) / (float(b[1]) - float(a[1]))
		if share <= 1.0 or i == _front.size() - 2:
			return lerpf(float(a[0]), float(b[0]), clampf(share, 0.0, 1.0))
	return 0.0


## When the fire reaches section `section`, whose middle is at `z`.
func opens_s(section: String, z: float) -> float:
	return float(_apart.get(section, front_s(z)))


## Where the fire stands along the hull at `age_s`: the way it is seen to go, for its light.
func front_z(age_s: float) -> float:
	for i: int in _front.size() - 1:
		var a: Array = _front[i]
		var b: Array = _front[i + 1]
		if age_s <= float(b[0]) or i == _front.size() - 2:
			return lerpf(float(a[1]), float(b[1]), clampf(inverse_lerp(float(a[0]), float(b[0]), age_s), 0.0, 1.0))
	return 0.0


## How much of a scrap is burnt away at `age_s`, 0 to 1, for a section the fire reached at `opens`. One that stays as wreckage only chars.
func burnt(opens: float, age_s: float, stays: bool) -> float:
	var open: float = 0.3 * clampf((age_s - opens) / loose_s, 0.0, 1.0)
	if age_s <= opens + loose_s:
		return open
	return lerpf(0.3, 0.42 if stays else 1.0, clampf((age_s - opens - loose_s) / burn_s, 0.0, 1.0))


func scraps_of(section: String) -> int:
	return clampi(int(_scraps.get(section, _scraps.get("default", 6))), 2, 8)


func stays(section: String, scrap: int) -> bool:
	return (_wreck.get(section, []) as Array).any(func(k: Variant) -> bool: return int(k) == scrap)


## The seeds a section of `box` (its piece's frame) tears round: spread about the axis for one that goes round it, else as far from one another
## as they get inside the box.
static func seeds_for(box: AABB, count: int, seed_value: int) -> PackedVector3Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := PackedVector3Array()
	var round_axis: bool = absf(box.size.x / box.size.y - 1.0) < 0.05 and absf(box.get_center().x) + absf(box.get_center().y) < 0.05 * box.size.x
	if round_axis:
		var turn: float = rng.randf() * TAU
		for k: int in count:
			var angle: float = turn + (k + rng.randf_range(-0.22, 0.22)) * TAU / count
			var z: float = box.get_center().z + box.size.z * (0.24 if k % 2 == 0 else -0.24) * rng.randf_range(0.6, 1.0)
			out.append(Vector3(cos(angle) * box.size.x * 0.44, sin(angle) * box.size.y * 0.44, z))
		return out
	out.append(box.position + box.size * Vector3(rng.randf(), rng.randf(), rng.randf()))
	while out.size() < count:
		var best := Vector3.ZERO
		var far: float = -1.0
		for k: int in 24:
			var at: Vector3 = box.position + box.size * Vector3(rng.randf_range(0.08, 0.92), rng.randf_range(0.08, 0.92), rng.randf_range(0.08, 0.92))
			var near: float = INF
			for other: Vector3 in out:
				near = minf(near, at.distance_to(other))
			if near > far:
				far = near
				best = at
		out.append(best)
	return out
