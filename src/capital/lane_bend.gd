class_name LaneBend
extends RefCounted
## Where the lanes of a capital's bay turn: straight out of the bay to a corner, round it, and straight on another way (the Victory's dip
## over its chin and pass under its bow). From the bay's `lane` in `hardpoints.json`: `bend_m`, how far ahead of the mouth the corner lies,
## `out`, the way it runs from there (the hull's frame), and `round_m`, the corner's radius. The curve itself is the native rows'
## (`ScsDockRows`), which fly the hangar's craft along it.

## The corner's distance from the place in the bay the lane starts at, m.
var corner_m: float = 0.0
var way: Vector3 = Vector3.FORWARD
var round_m: float = 0.0


## The bend of a lane of `bay` that starts `run_in_m` behind its mouth; null for a bay whose lanes are straight.
static func of_bay(bay: Dictionary, run_in_m: float) -> LaneBend:
	if not (bay.get("lane") is Dictionary):
		return null
	var lane: Dictionary = bay["lane"]
	var bend := LaneBend.new()
	bend.corner_m = run_in_m + float(lane["bend_m"])
	bend.way = Vector3(float(lane["out"][0]), float(lane["out"][1]), float(lane["out"][2])).normalized()
	bend.round_m = float(lane["round_m"])
	return bend


## Has the row of craft `key` fly along `bend`; one on a straight lane (null) as it is.
static func give(rows: ScsDockRows, key: int, bend: LaneBend) -> void:
	if bend != null:
		rows.set_bend(key, bend.corner_m, bend.way, bend.round_m)


## The place `along_m` out on a lane that leaves the bay along `out`, against where it starts, and the turn from `out` to the way it runs there.
func at(out: Vector3, along_m: float) -> Transform3D:
	return ScsDockRows.lane_at(out, corner_m, way, round_m, along_m)


## How far out along the lane the place nearest to `rel` lies, m.
func along(out: Vector3, rel: Vector3) -> float:
	return ScsDockRows.lane_along(out, corner_m, way, round_m, rel)
