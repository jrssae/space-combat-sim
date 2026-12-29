extends GutTest
## The ship line-up's stations (`scripts/showcase_layout.py`): every station and armed platform of the catalogue on a level of its own
## above Babylon 5, in one line along its length, the smallest next to the beacon that names the level. The gaps follow their sizes, no shadow falls
## between them, the rows and Babylon 5, and the traffic's lanes are clear. Reads JSON, the star system and the manifests only.

const SCENARIO: String = "res://data/scenarios/ship_showcase.json"
const BEACON: String = "STATIONS"
const LEVEL_ROLES: Array[String] = ["station", "platform"]
## Bow to tail, from the smallest to the largest.
const ORDER: Array[String] = ["narn_defense_platform", "centauri_blockade_platform", "ea_asteroid_colony", "ea_asteroid_base", "ea_aegis",
		"io_transfer_station", "centauri_station", "narn_jastat", "narn_jadul"]
## From the beacon to the first, m.
const FIRST_M: float = 100.0
## How far off the line a hull's middle may lie, and how much its gap may miss half the bigger neighbor's size by, m.
const LINE_M: float = 2.0
## The level hangs at least this far over everything under it, and this far from every lane, m.
const ABOVE_M: float = 495.0
const LANE_CLEAR_M: float = 3000.0
## How long after the epoch the line-up must stay in the sun, and how far a shadow is followed.
const LIT_FOR_S: float = 4.0 * 3600.0
const SHADOW_REACH_M: float = 40000.0

var _data: Dictionary = {}
var _station: Vector3 = Vector3.ZERO
var _babylon5: AABB = AABB()  # in the scenario's frame
var _plan: DockingPlan = null
var _level: Array[Dictionary] = []  # {type, box}, bow to tail
var _rows: Array[Dictionary] = []


func before_all() -> void:
	_data = JSON.parse_string(FileAccess.get_file_as_string(SCENARIO))
	_station = _vec((_data["anchor"] as Dictionary)["at"])
	for key: String in ["props", "capitals", "spawns"]:
		for entry: Dictionary in _data[key]:
			if entry["type"] == "nav_buoy":
				continue
			var type: String = entry["type"]
			var manifest: Dictionary = MeshAssets.read_manifest(String(entry.get("asset", ShipCatalog.entry_text(StringName(type), "asset"))))
			if manifest.is_empty():
				continue
			var hull: Dictionary = {"type": type, "box": _box(manifest, _vec(entry.get("offset", entry.get("position"))))}
			(_level if _is_level(type) else _rows).append(hull)
	_level.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return (a["box"] as AABB).position.z < (b["box"] as AABB).position.z)
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	if not manifest.is_empty():
		_babylon5 = _box(manifest, _station)
		_plan = DockingPlan.build(StationHardpoints.from_manifest(manifest), _vec(((manifest["pieces"] as Dictionary)["drum"] as Dictionary)["pivot"]))


func test_the_level_holds_every_station_and_platform_in_order_and_none_is_loaded_ahead() -> void:
	var parked: Dictionary = {}
	for cap: Dictionary in _data["capitals"]:
		if _is_level(cap["type"]):
			parked[cap["type"]] = _vec(cap["offset"]).z
			assert_false(bool(cap["hangar"]), "%s launches nothing" % cap["type"])
			assert_false(String(cap["name"]).is_empty(), "%s has a contact name" % cap["type"])
	var order: Array = parked.keys()
	order.sort_custom(func(a: String, b: String) -> bool: return parked[a] < parked[b])
	assert_eq(order, ORDER as Array, "bow to tail")
	for type: StringName in ShipCatalog.data().ids():
		if _is_level(type):
			assert_has(ORDER, String(type), "%s stands on the level" % type)
			assert_does_not_have(_data["pools"], String(type), "%s is built with the line-up, not kept in a pool" % type)
			assert_does_not_have(ShipCatalog.data().pooled_ids(), type, "nor in the game's")


func test_they_hang_in_one_line_over_babylon_5_behind_their_beacon() -> void:
	if not _ready_or_pending():
		return
	var beacon: Vector3 = _beacon()
	assert_almost_eq(beacon.x, _station.x, LINE_M, "the beacon over the station's axis")
	var before: AABB = AABB(beacon, Vector3.ZERO)
	for hull: Dictionary in _level:
		var box: AABB = hull["box"]
		var middle: Vector3 = box.get_center()
		assert_almost_eq(middle.x, beacon.x, LINE_M, "%s on the line" % hull["type"])
		assert_almost_eq(middle.y, beacon.y, LINE_M, "%s level with the beacon" % hull["type"])
		var gap: float = 0.5 * box.get_longest_axis_size() if before.has_volume() else FIRST_M
		assert_gte(box.get_longest_axis_size(), before.get_longest_axis_size() - LINE_M, "%s: no smaller than the one before it" % hull["type"])
		assert_almost_eq(box.position.z - before.end.z, gap, LINE_M, "%s: half its size behind the one before it" % hull["type"])
		assert_between(middle.z, _babylon5.position.z, _babylon5.end.z, "%s along the station's length" % hull["type"])
		for other: Dictionary in _rows + ([{"type": "Babylon 5", "box": _babylon5}] as Array[Dictionary]):
			assert_gt(box.position.y - (other["box"] as AABB).end.y, ABOVE_M, "%s above %s" % [hull["type"], other["type"]])
		before = box


func test_no_shadow_falls_between_the_level_the_rows_and_babylon_5() -> void:
	if not _ready_or_pending():
		return
	var under: Array[Dictionary] = _rows.duplicate()
	under.append({"type": "Babylon 5", "box": _babylon5})
	var shaded := PackedStringArray()
	for time_s: float in [0.0, 0.5 * LIT_FOR_S, LIT_FOR_S]:
		var to_star: Vector3 = (_place(&"", time_s) - _station).normalized()
		for hull: Dictionary in _level:
			for other: Dictionary in under + _level:
				if other != hull and _in_the_way(hull["box"], other["box"], to_star):
					shaded.append("%s on %s" % [hull["type"], other["type"]])
			for other: Dictionary in under:
				if _in_the_way(other["box"], hull["box"], to_star):
					shaded.append("%s on %s" % [other["type"], hull["type"]])
	assert_eq(shaded.size(), 0, "no shadow falls: %s" % "; ".join(shaded))


func test_the_level_is_clear_of_the_traffic_lanes() -> void:
	if not _ready_or_pending():
		return
	assert_true(_plan.valid, _plan.error)
	var lanes: Dictionary = {"docking": _plan.dock_in, "leaving": _plan.dock_out, "cargo": _plan.freighter}
	var ways: Dictionary = {}
	for lane: String in lanes:
		var points := PackedVector3Array()
		for point: Dictionary in lanes[lane]:
			points.append(_station + (point["at"] as Vector3))
		ways[lane] = points
	var gate: Vector3 = _place(&"jumpgate", 0.0)
	assert_gt(gate.distance_to(_station), 20000.0, "the jumpgate is placed")
	for lane: String in ["docking", "cargo"]:
		ways["%s to the gate" % lane] = PackedVector3Array([(ways[lane] as PackedVector3Array)[0], gate])
	var traffic: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/station/traffic.json"))
	for spot: Array in (traffic["liner"] as Dictionary)["spots"]:
		ways["liner at %s" % [spot]] = PackedVector3Array([_station + _vec(spot), gate])
	for hull: Dictionary in _level:
		var kept: AABB = (hull["box"] as AABB).grow(LANE_CLEAR_M)
		for way: String in ways:
			var points: PackedVector3Array = ways[way]
			for i: int in range(1, points.size()):
				assert_null(kept.intersects_segment(points[i - 1], points[i]), "%s is clear of the lane: %s" % [hull["type"], way])


func _ready_or_pending() -> bool:
	if _plan == null or _level.size() < ORDER.size():
		pending("Babylon 5 or a station is not generated")
		return false
	return true


func _is_level(type: String) -> bool:
	return ShipCatalog.data().has(StringName(type)) and LEVEL_ROLES.has(ShipCatalog.entry_text(StringName(type), "role"))


func _beacon() -> Vector3:
	for prop: Dictionary in _data["props"]:
		if prop["name"] == BEACON:
			return _vec(prop["position"])
	fail_test("the level has its beacon")
	return Vector3.ZERO


# Whether `sunny` stands between `other` and the star: the box of all their differences meets the line to it.
func _in_the_way(sunny: AABB, other: AABB, to_star: Vector3) -> bool:
	return AABB(sunny.position - other.end, sunny.size + other.size).intersects_segment(Vector3.ZERO, to_star * SHADOW_REACH_M) != null


# A place of the star system (empty: its star) in the scenario's frame, `time_s` after the epoch.
func _place(id: StringName, time_s: float) -> Vector3:
	var system: StarSystem = StarSystem.load_system(StringName(_data["system_id"]))
	for body: StringName in system.body_ids:
		if id == &"" and system.info(body)["kind"] == &"star":
			id = body
	var spec: Variant = ScenarioFrame.parse(_data["anchor"], _data["epoch"], SCENARIO)
	var frame: Dictionary = ScenarioFrame.resolve(spec, system, 0, PackedFloat64Array([0, 0, 0]), Vector3.FORWARD)
	assert_true(frame["ok"], frame["error"])
	var seen: PackedFloat64Array = ScenarioFrame.place_in_scene(frame, system, id, float(frame["epoch_s"]) + time_s)
	assert_eq(seen.size(), 3, "%s is placed" % id)
	return Vector3(seen[0], seen[1], seen[2]) if seen.size() == 3 else Vector3.ZERO


static func _box(manifest: Dictionary, at: Vector3) -> AABB:
	var low: Vector3 = _vec(manifest["aabb_min"])
	return AABB(at + low, _vec(manifest["aabb_max"]) - low)


static func _vec(a: Variant) -> Vector3:
	var v: Array = a
	return Vector3(float(v[0]), float(v[1]), float(v[2]))
