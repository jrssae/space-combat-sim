class_name BotRepairAreas
extends RefCounted
## What the maintenance crew can repair (M7-T35): the station's damage sections (T06) and then its grid mounts (T07), one area
## each, in that order. It says which are damaged, which first (a knocked-out mount or a lost section before a worn one) and where
## a bot works on each, and hands a bot's work to whoever owns the health (`StationMend.put_back`, which also raises the hull's total).
## Pure: the health objects are T06's and T07's own, the side effects go through two callables.

var sections: StationSections = null
var mounts: GridMountHealth = null
## The kinds that open out of a casemate: the twin turret and the rapid gun, back-mounted in the hull or set in a side wall, their
## door facing the mount's `forward` (the hull's normal there, Q167). The deck bays (interceptor, heavy cannon) open along `up`.
const CASEMATE_KINDS: Array[String] = ["light_pulse", "rapid_fire"]

## Each mount's hardpoint (`name`, `kind`, `body`, `position`, `up`, `forward`), in the health's order.
var mount_points: Array[Dictionary] = []
## `repair_section.call(index, amount)` and `repair_mount.call(index, amount)`; by default straight on the health objects.
var repair_section: Callable
var repair_mount: Callable
## Whether the hull's total misses points that no part misses, and the section a bot works them off at (-1 for none).
var hull_is_left: Callable
var hull_area: int = -1
## How long the bots stay off a part after the last work a tender did on it, s.
const TENDER_KEEPS_S: float = 3.0

var _tenders: int = -1  # the area a tender works on, and how long it is still its own
var _tenders_s: float = 0.0


static func make(p_sections: StationSections, p_mounts: GridMountHealth, p_mount_points: Array[Dictionary]) -> BotRepairAreas:
	var made := BotRepairAreas.new()
	made.sections = p_sections
	made.mounts = p_mounts
	made.mount_points = p_mount_points
	made.repair_section = func(i: int, amount: float) -> void: p_sections.repair(i, amount)
	made.repair_mount = func(i: int, amount: float) -> void:
		if p_mounts != null:
			p_mounts.heal(i, amount)
	return made


## A tender works on `area` now: no bot is sent to it, and one there stands back until the tender is done.
func leave_to_tender(area: int) -> void:
	_tenders = area
	_tenders_s = TENDER_KEEPS_S


func is_tenders(area: int) -> bool:
	return area >= 0 and area == _tenders


func step(delta: float) -> void:
	_tenders_s -= delta
	if _tenders_s <= 0.0:
		_tenders = -1


func section_count() -> int:
	return sections.count() if sections != null else 0


func count() -> int:
	return section_count() + (mounts.count() if mounts != null else 0)


func is_mount(area: int) -> bool:
	return area >= section_count()


func name_of(area: int) -> String:
	if is_mount(area):
		return "mount %s" % mounts.names[area - section_count()]
	return "section %s" % sections.sections[area]["name"]


func is_damaged(area: int) -> bool:
	if is_mount(area):
		return not mounts.is_whole(area - section_count())
	return not sections.is_whole(area) or (area == hull_area and hull_is_left.is_valid() and bool(hull_is_left.call()))


## 0 for a mount knocked out or a section lost, 1 for one only worn, 2 for a whole section where only the hull's total misses points.
func urgency(area: int) -> int:
	if is_mount(area):
		return 0 if mounts.is_out(area - section_count()) else 1
	return 0 if sections.is_lost(area) else 2 if sections.is_whole(area) else 1


## Health now and full, `[health, max]`.
func health_of(area: int) -> Vector2:
	if is_mount(area):
		var i: int = area - section_count()
		return Vector2(mounts.health[i], mounts.max_health[i])
	return Vector2(sections.health[area], sections.max_health[area])


## The damaged areas, the most urgent first, then in order.
func damaged() -> PackedInt32Array:
	var by_urgency: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	for a: int in count():
		if is_damaged(a):
			by_urgency[urgency(a)].append(a)
	return by_urgency[0] + by_urgency[1] + by_urgency[2]


## Adds `amount` of health to `area`; true when it is whole now.
func repair(area: int, amount: float) -> bool:
	if is_mount(area):
		repair_mount.call(area - section_count(), amount)
	else:
		repair_section.call(area, amount)
	return not is_damaged(area)


## Where a bot works on `area`: `name`, `body` (`frame` or `drum`) and, for a section, its name; for a mount its hardpoint and
## `out`, the way its door faces (the hull's normal there), which the bot works along.
func target(area: int) -> Dictionary:
	if is_mount(area):
		var m: Dictionary = mount_points[area - section_count()]
		var up: Vector3 = (m.get("up", Vector3.UP) as Vector3).normalized()
		var forward: Vector3 = m.get("forward", Vector3.ZERO)
		var casemate: bool = CASEMATE_KINDS.has(String(m.get("kind", ""))) and not forward.is_zero_approx()
		return {"name": String(m["name"]), "mount": true, "body": String(m["body"]), "kind": String(m.get("kind", "")),
				"position": m["position"] as Vector3, "up": up, "out": forward.normalized() if casemate else up}
	return {"name": String(sections.sections[area]["name"]), "mount": false, "body": String(sections.sections[area]["body"])}
