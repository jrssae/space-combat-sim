class_name StationDeathPlan
extends RefCounted
## One way the station is seen to come apart (`data/station/death.json`): when the fire reaches each section, when that lets go, how much of
## it is burnt, and how its scraps fly. Pure: times are seconds after the death, places the station's frame, draws from a seed, so the same
## death plays the same way every time.

const PATH: String = "res://data/station/death.json"
## Where the open front of the docking sphere lies along the hull, and a place inside the docking bay's mouth, m (the station's frame).
const FACE_Z: float = -9094.0
const BAY_Z: float = -8900.0
## How near to the hull's own line a far view may look, rad: toward its rear, where the views before it look too, and toward its front.
const ALONG_REAR_RAD: float = deg_to_rad(50.0)
const ALONG_FRONT_RAD: float = deg_to_rad(145.0)

var id: StringName = &""
var last_s: float = 0.0
var over_s: float = 0.0
## How long before the fire reaches a section its plating begins to drop out of its glowing frame.
var lead_s: float = 2.2
## How long after the fire reaches a section it lets go, and how long it burns from then on until none is left.
var loose_s: float = 0.7
var burn_s: float = 3.4
## How many times slower than the others everything of this one goes: its fire, its scraps, and the three times above.
var slow: float = 1.0
var flashes: Array = []
var sounds: Array = []
## The flat ring a blast drives out, `[s, z, how far it gets m, life s]`; empty for none.
var ring: Array = []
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
	plan.slow = float(row.get("slow", plan.slow))
	plan.lead_s = float(data.get("lead_s", plan.lead_s)) * plan.slow
	plan.loose_s = float(data.get("loose_s", plan.loose_s)) * plan.slow
	plan.burn_s = float(data.get("burn_s", plan.burn_s)) * plan.slow
	plan.flashes = row.get("flashes", [])
	plan.sounds = row.get("sounds", [])
	plan.ring = row.get("ring", [])
	plan._front = row["front"]
	plan._apart = row.get("apart", {})
	plan._scraps = data.get("scraps", {})
	plan._wreck = data.get("wreck", {})
	return plan


## One of the ways there are, drawn by `seed_value`, never `last` again.
static func drawn(seed_value: int, last: StringName = &"") -> StringName:
	var all: Array = Array(names()).filter(func(variant: String) -> bool: return StringName(variant) != last)
	return StringName(all[absi(hash([seed_value, "station_death"])) % all.size()])


## Where a far view is measured from: the station's place, +z away from the planet that lies along `to_planet`, x along the hull as far as
## it goes (toward the docking bay). Turned aside where the planet lies nearly along the hull, so the view never looks along it.
static func far_side(home: Transform3D, to_planet: Vector3) -> Transform3D:
	var hull: Vector3 = home.basis.z.normalized()
	var way: Vector3 = to_planet.normalized()
	var across: Vector3 = way - hull * way.dot(hull)
	across = across.normalized() if across.length() > 0.01 else home.basis.x.normalized()
	var angle: float = clampf(way.angle_to(hull), ALONG_REAR_RAD, ALONG_FRONT_RAD)
	way = hull * cos(angle) + across * sin(angle)
	var right: Vector3 = (way * way.dot(hull) - hull).normalized()
	return Transform3D(Basis(right, way.cross(right).normalized() * -1.0, -way), home.origin)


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


## When the fire starts, at whichever end.
func starts_s() -> float:
	return float((_front[0] as Array)[0])


## Where the fire stands along the hull at `age_s`: the way it is seen to go, for its light.
func front_z(age_s: float) -> float:
	for i: int in _front.size() - 1:
		var a: Array = _front[i]
		var b: Array = _front[i + 1]
		if age_s <= float(b[0]) or i == _front.size() - 2:
			return lerpf(float(a[1]), float(b[1]), clampf(inverse_lerp(float(a[0]), float(b[0]), age_s), 0.0, 1.0))
	return 0.0


## How much of a section's plating has dropped out of its frame at `age_s`, 0 to 1, for one the fire reaches at `opens`.
func bared(opens: float, age_s: float) -> float:
	var lead: float = lead_of(opens)
	return 0.85 * pow(clampf((age_s - opens + lead) / (lead + loose_s), 0.0, 1.0), 1.4)


## How long before `opens` the plating there begins to go: shorter for the first sections, which the fire takes by surprise.
func lead_of(opens: float) -> float:
	return minf(lead_s, 0.35 * opens)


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


## Whether a section of `box` goes round the hull's axis.
static func goes_round(box: AABB) -> bool:
	return absf(box.size.x / box.size.y - 1.0) < 0.05 and absf(box.get_center().x) + absf(box.get_center().y) < 0.05 * box.size.x


## The seeds a section of `box` (its piece's frame) tears round: spread about the axis for one that goes round it, else as far from one another
## as they get inside the box.
static func seeds_for(box: AABB, count: int, seed_value: int) -> PackedVector3Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var out := PackedVector3Array()
	if goes_round(box):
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
