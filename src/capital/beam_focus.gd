class_name BeamFocus
extends RefCounted
## The emitters on a hull whose beams meet at one point, from where they go on as one: the hull's `emitters` (`name`, `section`,
## `position`, `forward`) and its `meeting_point` (`name`, `position`) in `hardpoints.json`, in the body frame. Only where they are; what
## they fire is the weapon's that uses them. Pure.

## Fewer emitters than this do not meet.
const LEAST: int = 2
## Nearer than this two of these points are the same one, m.
const APART_M: float = 0.1

var names := PackedStringArray()
var sections := PackedStringArray()
var positions := PackedVector3Array()
var forwards := PackedVector3Array()
var meeting_name: String = ""
var meeting_point: Vector3 = Vector3.ZERO
## What is wrong with the entries, "" when nothing is.
var error: String = ""


## The focus of a hull whose damage sections are `hull`; null for a hull with neither entry. Check `error`.
static func of_hardpoints(hardpoints: Dictionary, hull: CapitalSections) -> BeamFocus:
	if not hardpoints.has("emitters") and not hardpoints.has("meeting_point"):
		return null
	var out := BeamFocus.new()
	out.error = out._read(hardpoints.get("emitters"), hardpoints.get("meeting_point"), hull)
	return out


func _read(emitters: Variant, meeting: Variant, hull: CapitalSections) -> String:
	if not emitters is Array or (emitters as Array).size() < LEAST:
		return "hardpoints emitters must list %d or more" % LEAST
	var on_hull: Array = hull.on(CapitalSections.HULL).map(func(s: Dictionary) -> String: return s["name"])
	for raw: Variant in emitters:
		var entry: Dictionary = raw if raw is Dictionary else {}
		var name: String = str(entry.get("name", ""))
		var at: Vector3 = _vec3(entry.get("position"))
		var forward: Vector3 = _vec3(entry.get("forward"))
		if name.is_empty() or names.has(name):
			return "hardpoints emitters need a name each (%s)" % name
		if not at.is_finite() or not forward.is_finite() or forward.is_zero_approx():
			return "hardpoints emitters.%s needs a position and a forward [x, y, z]" % name
		if not on_hull.has(str(entry.get("section", ""))):
			return "hardpoints emitters.%s must name a section of the hull that does not turn" % name
		if _is_taken(at):
			return "hardpoints emitters.%s stands on another" % name
		names.append(name)
		sections.append(str(entry["section"]))
		positions.append(at)
		forwards.append(forward.normalized())
	var point: Dictionary = meeting if meeting is Dictionary else {}
	meeting_name = str(point.get("name", ""))
	meeting_point = _vec3(point.get("position"))
	if meeting_name.is_empty() or names.has(meeting_name) or not meeting_point.is_finite():
		return "hardpoints meeting_point needs a name of its own and a position [x, y, z]"
	return "hardpoints meeting_point stands on an emitter" if _is_taken(meeting_point) else ""


func _is_taken(at: Vector3) -> bool:
	for other: Vector3 in positions:
		if other.distance_to(at) < APART_M:
			return true
	return false


# A point of three finite numbers, else one that is not finite.
static func _vec3(raw: Variant) -> Vector3:
	if not raw is Array or (raw as Array).size() != 3 or not (raw as Array).all(func(v: Variant) -> bool: return v is float or v is int):
		return Vector3.INF
	return Vector3(float(raw[0]), float(raw[1]), float(raw[2]))
