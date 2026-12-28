class_name WeldWork
extends RefCounted
## Repairing another ship's hull from close by: what the welder reaches, whether the ship can use it, and the points it gets back. A
## one-piece hull is mended as a whole, its drive and turrets work again once it is whole; a capital by the section the tool is at. A
## lost section, a hulk, a wreck and an enemy get nothing. A station by its part there (`StationMend`). The numbers are `data/ships/welder.json`.

const PATH: String = "res://data/ships/welder.json"
## A hull with less than this missing is whole.
const WHOLE: float = 0.9995

static var _rules: Dictionary = {}

## The ship, and the piece of it that is nearest the tool (a capital's rotor is a body of its own).
var ship: Node3D = null
var piece: Node3D = null
## The hull's point nearest the tool, in `piece`'s frame, and how far the tool is from it, m.
var point: Vector3 = Vector3.ZERO
var distance_m: float = INF
## The capital's section there, or the station's part; "" on a one-piece hull and on a station's turning drum.
var section: String = ""
## The station's part by its number.
var area: int = StationMend.NONE


static func rule(key: String) -> float:
	return float(_table()[key])


## Where hull `type_id` carries its welder, body frame; null for one without.
static func tool_of(type_id: StringName) -> Variant:
	var at: Variant = (_table()["tools"] as Dictionary).get(String(type_id))
	return Vector3(float(at[0]), float(at[1]), float(at[2])) if at is Array else null


## The place on `body` nearest the World point `tool`; null for a body with no hull.
static func nearest_on(body: Node3D, tool: Vector3) -> WeldWork:
	if body is Station:
		return _on_station(body as Station, tool)
	var cap := body as CapitalShip
	var out := WeldWork.new()
	out.ship = body
	for hull: Damageable in hulls_of(body):
		var on: Node3D = hull.body()
		var local: Vector3 = on.global_transform.affine_inverse() * tool
		for shape: HitShape in hull.shapes:
			var p: Vector3 = shape.nearest_point(local)
			var d: float = p.distance_to(local)
			if d < out.distance_m:
				out.distance_m = d
				out.point = p
				out.piece = on
	if out.piece == null:
		return null
	if cap != null:
		var rotor := out.piece as CapitalRotor
		out.section = cap.sections.section_at(rotor.piece_name if rotor != null else CapitalSections.HULL, out.point)
	return out


## Every hull a ship's `body` has: its own and its rotors'.
static func hulls_of(body: Node3D) -> Array[Damageable]:
	var cap := body as CapitalShip
	var out: Array[Damageable] = [cap.damageable if cap != null else Damageable.of(body)]
	for rotor: CapitalRotor in (cap.rotors if cap != null else [] as Array[CapitalRotor]):
		out.append(rotor.hull)
	return out.filter(func(hull: Damageable) -> bool: return hull != null)


# The station's hull is far too many shapes to look through here; the core does it.
static func _on_station(station: Station, tool: Vector3) -> WeldWork:
	if station.surfaces.radar_hull == null or station.damage == null or not station.drum_body.is_inside_tree():
		return null
	var found: PackedFloat64Array = station.surfaces.radar_hull.nearest_skin(station.radar_places(), tool)
	if found.is_empty():
		return null
	var out := WeldWork.new()
	out.ship = station
	out.distance_m = found[0]
	out.point = Vector3(found[2], found[3], found[4])
	out.piece = station if int(found[1]) == 0 else station.drum_body as Node3D
	var mount: Array = StationMend.mount_near(station, station.global_transform.affine_inverse() * tool)
	if not mount.is_empty() and float(mount[1]) < out.distance_m:
		out.distance_m = mount[1]
		out.piece = station
		out.area = mount[0]
		out.point = StationMend.middle_of(station, out.area)
	elif out.piece == station:
		out.area = StationMend.area_at(station, out.point)
	if out.piece == station:
		out.section = StationMend.name_of(station, out.area)
	return out


## Whether it lies on a station's drum, which turns under the tool.
func is_turning() -> bool:
	return ship is Station and piece != ship


## Whether `ship`, whose small craft's `parts` may be null, still has anything to mend anywhere.
static func can_be_mended(body: Node3D, parts: CraftParts) -> bool:
	if body is Station:
		return StationMend.can_be_mended(body as Station)
	var cap := body as CapitalShip
	if cap != null:
		return cap.damage.sections.values().any(func(s: CapitalSection) -> bool: return cap.damage.mendable(s.name))
	var hull: Damageable = Damageable.of(body)
	return hull != null and not hull.hull.destroyed and (hull.hull.hp < hull.hull.max_hp or parts != null and not parts.is_whole())


## Whether work at this very place gets anything back.
func is_open(parts: CraftParts) -> bool:
	if ship is Station:
		return StationMend.is_open(ship as Station, area)
	return (ship as CapitalShip).damage.mendable(section) if ship is CapitalShip else can_be_mended(ship, parts)


## `seconds` of work here; the hull points it brought.
func mend(seconds: float, parts: CraftParts, sim: SimCore) -> float:
	if ship is Station:
		return StationMend.mend(ship as Station, area, seconds)
	var hull: Damageable = Damageable.of(ship)
	var gained: float = 0.0
	if ship is CapitalShip:
		gained = (ship as CapitalShip).damage.mend(section, seconds / rule("section_s"), hull.hull)
	else:
		var missing: float = hull.hull.max_hp - hull.hull.hp
		gained = hull.hull.mend(hull.hull.max_hp * seconds / rule("small_s" if hull.bounding_radius <= rule("small_radius_m") else "large_s"))
		if missing > 0.0:
			hull.zones.scale(1.0 - gained / missing)
		if parts != null and hull.hull.hp >= hull.hull.max_hp and not parts.is_whole():
			parts.restore()
	if gained > 0.0 and sim != null and sim.core != null:
		sim.core.note_hull(ship.get_instance_id(), hull.hull.hp, hull.hull.max_hp)
	return gained


## How much of the place being mended is there, 0 to 1: the section's points until it is whole, else the ship's.
func share() -> float:
	if ship is Station:
		var left: float = StationMend.fraction(ship as Station, area)
		return left if left < 1.0 else (ship as Station).damage.hull_fraction()
	if ship is CapitalShip:
		var s: CapitalSection = (ship as CapitalShip).damage.sections.get(section)
		if s != null and s.hp < s.max_hp:
			return s.fraction()
		return (ship as CapitalShip).damage.hull_fraction()
	return Damageable.of(ship).hull.fraction()


static func _table() -> Dictionary:
	if _rules.is_empty():
		var read: Variant = JsonFile.read(PATH)
		assert(read is Dictionary, "%s does not parse" % PATH)
		_rules = read
	return _rules
