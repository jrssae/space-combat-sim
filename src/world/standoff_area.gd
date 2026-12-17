class_name StandoffArea
extends RefCounted
## Where an oversize hull that is not a cargo vessel holds station at Babylon 5 (M10-T101, Q124; `StationCall.Kind.STANDOFF`, the
## Asimov): the liners' standoff spots forward of the docking sphere, wide of the docking lane, the cargo bay's lane and T100's
## oversize free-flight start, each with `room_m` round it for the hull. Its shuttles fly from there to the main docking bay.
## The spots are the AI liners' own (`traffic.json`'s `liner.spots`, `LinerTraffic`), so the traffic and the player share them.
## Pure, in the station's frame.

const DEFAULT_SPOTS: Array[Vector3] = [Vector3(2500.0, 1500.0, -11965.0), Vector3(2500.0, -1500.0, -11965.0)]
## Room round a spot, m: an Asimov's length (600 m), so a liner turning on its spot stays inside.
const DEFAULT_ROOM_M: float = 600.0

var spots: Array[Vector3] = DEFAULT_SPOTS.duplicate()
var room_m: float = DEFAULT_ROOM_M

static var _loaded: StandoffArea = null


## The area from traffic.json's `liner` block (`spots`, `standoff_room_m`); absent keys keep the defaults.
static func from_data(data: Dictionary) -> StandoffArea:
	var area := StandoffArea.new()
	area.room_m = maxf(float(data.get("standoff_room_m", area.room_m)), 50.0)
	var raw: Variant = data.get("spots")
	if raw is Array and not (raw as Array).is_empty():
		area.spots.clear()
		for spot: Variant in raw:
			area.spots.append(Vector3(float(spot[0]), float(spot[1]), float(spot[2])))
	return area


## The area from the station traffic's data file, read once.
static func station() -> StandoffArea:
	if _loaded == null:
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(StationTraffic.DATA_PATH)) \
				if FileAccess.file_exists(StationTraffic.DATA_PATH) else null
		var liner: Variant = (parsed as Dictionary).get("liner", {}) if parsed is Dictionary else {}
		_loaded = from_data(liner as Dictionary if liner is Dictionary else {})
	return _loaded


## The spot nearest `p` (station frame).
func nearest(p: Vector3) -> Vector3:
	var best: Vector3 = spots[0]
	for spot: Vector3 in spots:
		if spot.distance_to(p) < best.distance_to(p):
			best = spot
	return best


## How far `p` is from the nearest spot, m.
func distance_to(p: Vector3) -> float:
	return nearest(p).distance_to(p)


## Whether `p` lies within a spot's room.
func contains(p: Vector3) -> bool:
	return distance_to(p) <= room_m
