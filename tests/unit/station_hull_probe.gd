extends RefCounted
## Whether a place is on Babylon 5's hull, or inside it, at a moment of its death: for the tests of what is born there (`StationDeathFx`).
## It asks the meshes the station is drawn with, each scrap of a torn section where it has flown to by then, and the drum turned as far.
## The station's frame, with the drum at angle 0 when it dies.

enum Found { ON_HULL, INSIDE, WHERE_IT_WAS, OFF }

const SIDES: int = 8
const REACH_M: float = 3000.0
## How long after it tears the scraps of a section still stand round what was inside it, s.
const CLOSE_S: float = 1.2

var breakup: StationBreakup = null
## How far off the hull still counts as on it, m.
var tolerance_m: float = 20.0

var _hulls: Array[TriangleMesh] = []
var _boxes: Array[AABB] = []
var _ways: Array[Vector3] = []


func _init(p_breakup: StationBreakup, p_tolerance_m: float = 20.0) -> void:
	breakup = p_breakup
	tolerance_m = p_tolerance_m
	for s: StationBreakup.Section in breakup.sections:
		_hulls.append(s.node.mesh.generate_triangle_mesh())
		_boxes.append(s.node.mesh.get_aabb().grow(tolerance_m))
	for x: int in [-1, 0, 1]:
		for y: int in [-1, 0, 1]:
			for z: int in [-1, 0, 1]:
				if Vector3(x, y, z) != Vector3.ZERO:
					_ways.append(Vector3(x, y, z).normalized() * tolerance_m)


## Where `at` is when the station has been dying for `at_s`.
func find(at: Vector3, at_s: float) -> Found:
	var was: bool = false
	for k: int in _hulls.size():
		var s: StationBreakup.Section = breakup.sections[k]
		var torn_s: float = s.opens_s + breakup.plan.loose_s
		if _touches(k, _turned(s, at_s).affine_inverse() * at - s.origin):
			if at_s <= torn_s:
				return Found.ON_HULL
			was = true
		if at_s > torn_s:
			for scrap: int in s.seeds.size():
				if at_s > torn_s + breakup.plan.burn_s and not s.scraps[scrap].stays:
					continue  # burnt away
				var own: Vector3 = _flown(s, scrap, at_s).affine_inverse() * at
				if _nearest(s, own) == scrap and _touches(k, own - s.origin):
					return Found.ON_HULL
	if _inside(at, at_s):
		return Found.INSIDE
	return Found.WHERE_IT_WAS if was else Found.OFF


func _turned(s: StationBreakup.Section, at_s: float) -> Transform3D:
	var station: Station = breakup.station
	return Transform3D(Basis(Vector3.BACK, station.spin.rate_rad_s * at_s), station.drum_origin) if s.on_drum else Transform3D.IDENTITY


# The pose of a torn section's scrap, as `StationBreakup` moves it.
func _flown(s: StationBreakup.Section, scrap: int, at_s: float) -> Transform3D:
	var of: StationBreakup.Scrap = s.scraps[scrap]
	var torn_s: float = s.opens_s + breakup.plan.loose_s
	var base: Transform3D = _turned(s, torn_s)
	var turning := Vector3(0.0, 0.0, breakup.station.spin.rate_rad_s if s.on_drum else 0.0)
	var flown_s: float = at_s - torn_s
	var at: Vector3 = base.basis * (of.way + turning.cross(of.pivot)) * flown_s
	if of.stays:  # adrift in the world from the moment it tore off
		at += base.basis * of.thrown * 0.5 * flown_s
		return Transform3D(Basis(of.axis, of.turn_rad_s * flown_s), at + base * of.pivot) * Transform3D(base.basis, Vector3.ZERO) * Transform3D(Basis.IDENTITY, -of.pivot)
	at += base.basis * of.thrown * maxf(at_s - maxf(breakup.plan.last_s, torn_s), 0.0)
	return Transform3D(Basis.IDENTITY, at) * base * Transform3D(Basis(of.axis, of.turn_rad_s * flown_s), of.pivot) * Transform3D(Basis.IDENTITY, -of.pivot)


static func _nearest(s: StationBreakup.Section, at: Vector3) -> int:
	var best: int = 0
	for k: int in s.seeds.size():
		if at.distance_squared_to(s.seeds[k]) < at.distance_squared_to(s.seeds[best]):
			best = k
	return best


func _touches(k: int, at: Vector3) -> bool:
	return _boxes[k].has_point(at) and _ways.any(func(way: Vector3) -> bool: return not _hulls[k].intersect_segment(at - way, at + way).is_empty())


# Whether the hull stands round `at` on all sides but one at most, each section for as long as its scraps are still close together.
func _inside(at: Vector3, at_s: float) -> bool:
	var open: int = 0
	for side: int in SIDES:
		var way := Vector3(cos(TAU * side / SIDES), sin(TAU * side / SIDES), 0.0) * REACH_M
		var met: bool = false
		for k: int in _hulls.size():
			var s: StationBreakup.Section = breakup.sections[k]
			if at_s > s.opens_s + breakup.plan.loose_s + CLOSE_S:
				continue
			var back: Transform3D = _turned(s, at_s).affine_inverse()
			var from: Vector3 = back * at - s.origin
			if from.z < _boxes[k].position.z or from.z > _boxes[k].end.z:
				continue
			if not _hulls[k].intersect_segment(from, from + back.basis * way).is_empty():
				met = true
				break
		if not met:
			open += 1
			if open > 1:
				return false
	return true
