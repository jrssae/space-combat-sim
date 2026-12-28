class_name StationMend
extends RefCounted
## What a tender's welder can do for a station: the damage sections and the grid mounts on its frame, the part that stands still. Never
## anything on the turning drum, and nothing lost, which only the station's own bots bring back. A part goes by its area number, as the
## bots' (`BotRepairAreas`): the sections, then the mounts. The tender's work and the bots' go through `put_back`, so what they tell
## and bring back is the same; the hull gains what the part's hits took from it.

## What the HUD calls each kind of mount (`StationGrid.Kind`).
const MOUNT_WORDS: Dictionary[int, String] = {1: "TURRET", 2: "HEAVY CANNON", 3: "INTERCEPTOR", 4: "TURRET"}
const NONE: int = -1


## The part a tool at `local` (the frame's frame) works on: the nearest hurt mount within its own radius, else the section there.
static func area_at(station: Station, local: Vector3) -> int:
	var near: Array = mount_near(station, local)
	if not near.is_empty():
		var kind: int = station.damage.mounts.kinds[int(near[0]) - station.sections.count()]
		if float(near[1]) <= GridMountHealth.RADIUS_M.get(kind, 30.0):
			return near[0]
	return station.sections.section_at(StationHardpoints.FRAME, local)


## The hurt mount nearest `local` as `[its part, how far its pivot is]`, or [] for none: some stand well out of the skin.
static func mount_near(station: Station, local: Vector3) -> Array:
	var mounts: GridMountHealth = station.damage.mounts
	if mounts == null or not station.has_power():
		return []
	var best: int = NONE
	var best_m: float = INF
	var health: PackedFloat64Array = mounts.health
	for i: int in health.size():
		if health[i] <= 0.0 or health[i] >= mounts.max_health[i] or mounts.bodies[i] != StationHardpoints.FRAME:
			continue
		var d: float = mounts.positions[i].distance_to(local)
		if d < best_m:
			best = station.sections.count() + i
			best_m = d
	return [best, best_m] if best != NONE else []


## Whether the part has points missing that the welder can put back.
static func is_hurt(station: Station, area: int) -> bool:
	var left: float = fraction(station, area)
	return _stands_still(station, area) and station.has_power() and left > 0.0 and left < 1.0


## Whether work on the part gets anything back: its own points, or on a whole section what else the hull misses.
static func is_open(station: Station, area: int) -> bool:
	if is_hurt(station, area):
		return true
	return area >= 0 and area < station.sections.count() and _stands_still(station, area) and station.has_power() \
			and not station.sections.is_lost(area) and _hull_is_open(station.damage)


## Whether any of its parts is.
static func can_be_mended(station: Station) -> bool:
	if not hurt_areas(station).is_empty():
		return true
	if not station.has_power() or not _hull_is_open(station.damage):
		return false
	for area: int in station.sections.count():
		if is_open(station, area):
			return true
	return false


## The hurt parts it can mend.
static func hurt_areas(station: Station) -> PackedInt32Array:
	var out := PackedInt32Array()
	if not station.has_power():
		return out
	var health: PackedFloat64Array = station.sections.health
	var full: PackedFloat64Array = station.sections.max_health
	for i: int in health.size():
		if health[i] > 0.0 and health[i] < full[i] and _stands_still(station, i):
			out.append(i)
	if station.damage.mounts != null:
		var first: int = health.size()
		health = station.damage.mounts.health
		full = station.damage.mounts.max_health
		for i: int in health.size():
			if health[i] > 0.0 and health[i] < full[i] and _stands_still(station, first + i):
				out.append(first + i)
	return out


## `seconds` of work on the part; the hull points it brought. The station's bots leave the part to the tender meanwhile.
static func mend(station: Station, area: int, seconds: float) -> float:
	if not is_open(station, area):
		return 0.0
	if station.bots != null:
		station.bots.leave_to_tender(area)
	var i: int = area - station.sections.count()
	var full: float = station.sections.max_health[area] if i < 0 else station.damage.mounts.max_health[i]
	return put_back(station, area, full * seconds / WeldWork.rule("section_s" if i < 0 else "mount_s"))


## Up to `points` of work on the part, a tender's or a bot's: its own points first, and with them what its hits took from the hull; on
## a whole part, what else the hull misses. The hull points it brought: none without power.
static func put_back(station: Station, area: int, points: float) -> float:
	var i: int = area - station.sections.count()
	var missing: float = station.sections.max_health[area] - station.sections.health[area] if i < 0 \
			else station.damage.mounts.max_health[i] - station.damage.mounts.health[i]
	if missing > 0.0:
		if i < 0:
			station.repair_section(area, points)
		else:
			station.grid.repair_some(i, points)
		points = minf(points, missing) * (station.damage.hull_worth(area) if i < 0 else station.damage.mount_worth())
	return station.hull.mend(station.damage.mend_hull(points))


## Whether the hull misses more than its hurt parts do: hits on a part already lost took it.
static func hull_is_left(station: Station) -> bool:
	return station.has_power() and _hull_is_open(station.damage)


static func is_mount(station: Station, area: int) -> bool:
	return area >= station.sections.count()


## 0 (lost) to 1 of the part's own points.
static func fraction(station: Station, area: int) -> float:
	if area < 0 or area >= _count(station):
		return 0.0
	var i: int = area - station.sections.count()
	return station.sections.fraction(area) if i < 0 else station.damage.mounts.health[i] / maxf(station.damage.mounts.max_health[i], 1e-6)


static func name_of(station: Station, area: int) -> String:
	if area < 0 or area >= _count(station):
		return ""
	if not is_mount(station, area):
		return String(station.sections.sections[area]["name"])
	var i: int = area - station.sections.count()
	return "%s %s" % [MOUNT_WORDS.get(station.damage.mounts.kinds[i], "TURRET"), station.damage.mounts.names[i]]


## Its middle, in the frame's frame.
static func middle_of(station: Station, area: int) -> Vector3:
	if is_mount(station, area):
		return station.damage.mounts.positions[area - station.sections.count()]
	return (station.sections.sections[area]["aabb"] as AABB).get_center()


static func _count(station: Station) -> int:
	return station.sections.count() + (station.damage.mounts.count() if station.damage.mounts != null else 0)


static func _stands_still(station: Station, area: int) -> bool:
	if area < 0 or area >= _count(station):
		return false
	var body: String = station.damage.mounts.bodies[area - station.sections.count()] if is_mount(station, area) \
			else String(station.sections.sections[area]["body"])
	return body == StationHardpoints.FRAME


static func _hull_is_open(damage: StationDamage) -> bool:
	return damage.mend_top() - damage.hull_hp > 1e-6 * damage.hull_max
