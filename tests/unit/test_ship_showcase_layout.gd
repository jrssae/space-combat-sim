extends GutTest
## The ship showcase's layout against Babylon 5: the rows run along the station's axis on its sunlit side, each starting level
## with the docking bay's mouth and running toward the tail; the player starts ahead of the mouth and sunward of every row, so
## the sides seen are the lit ones, facing the lineup with the mouth in view; every ship faces the station's front, its bow seen
## from the start; and every ship stands in the sun, out of the station's shadow and of every other ship's, for the rows
## and the ships of a group climb like stairs away from the sun. Reads JSON, the star system and the station's
## manifest only. The stations' level above Babylon 5 has a test of its own (`test_ship_showcase_stations.gd`) and is left out here.

const SCENARIO: String = "res://data/scenarios/ship_showcase.json"
## How far a row's first marker may sit from the mouth along the axis, m.
const LEVEL_M: float = 5.0
## The player's start: this far ahead of the mouth and this far beyond the sunward-most row, within the tolerance, m.
const AHEAD_M: float = 2000.0
const BEYOND_ROWS_M: float = 3000.0
const START_TOLERANCE_M: float = 50.0
## The lineup's middle within this cone of the start's forward, and every ship and the mouth within the wider one (cosines).
const AIM_COS: float = 0.95
const IN_VIEW_COS: float = 0.75
## Every row alike, as `scripts/showcase_layout.py` lays them out: from a beacon to the first bow behind it, the least clear space between
## two ships nose to tail and between two rows, and how far off the row's line a beacon or the middle of a ship or a wing may lie, m.
const AFTER_BEACON_M: float = 400.0
const SHIP_GAP_MIN_M: float = 58.0
const ROW_GAP_MIN_M: float = 290.0
const LINE_M: float = 2.0
## How long after the epoch the lineup must stay in the sun (a long fly-past), s.
const LIT_FOR_S: float = 4.0 * 3600.0
## How far a shadow is followed, and how far off its row's level a ship of a group may stand, m.
const SHADOW_REACH_M: float = 40000.0
const GROUP_RISE_M: float = 40.0

var _data: Dictionary = {}
var _station: Vector3 = Vector3.ZERO
var _mouth: Vector3 = Vector3.ZERO  # in the station's frame
var _hull: Array[AABB] = []


func before_all() -> void:
	_data = JSON.parse_string(FileAccess.get_file_as_string(SCENARIO))
	_station = _vec((_data["anchor"] as Dictionary)["at"])
	_data["props"] = (_data["props"] as Array).filter(func(e: Dictionary) -> bool: return e["name"] != "STATIONS")
	_data["capitals"] = (_data["capitals"] as Array).filter(func(e: Dictionary) -> bool:
			return not ShipCatalog.entry_text(StringName(e["type"]), "role") in ["station", "platform"])
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	if manifest.is_empty():
		return
	var pivot: Vector3 = _vec(((manifest["pieces"] as Dictionary)["drum"] as Dictionary)["pivot"])
	var hardpoints := StationHardpoints.from_manifest(manifest)
	_mouth = StationHardpoints.to_station(hardpoints.main_docking_bay["main_docking_bay_mouth"], "drum", pivot, 0.0)
	for piece: Dictionary in (manifest["collision"] as Dictionary)["pieces"]:
		for shape: Dictionary in piece["shapes"]:
			var points: Array = shape.get("points", [])
			if points.is_empty():
				continue
			var shift: Vector3 = pivot if piece["name"] == "drum" else Vector3.ZERO
			var box := AABB(_vec(points[0]) + shift, Vector3.ZERO)
			for p: Array in points:
				box = box.expand(_vec(p) + shift)
			_hull.append(box)


func test_each_row_starts_level_with_the_docking_bay_mouth_and_runs_toward_the_tail() -> void:
	if not _ready_or_pending():
		return
	var rows: Dictionary = {}  # row index -> [{name, at (station frame), marker}]
	for prop: Dictionary in _data["props"]:
		_add(rows, String(prop["name"]), _vec(prop["position"]), prop["type"] == "nav_buoy")
	for cap: Dictionary in _data["capitals"]:
		_add(rows, String(cap["type"]), _vec(cap["offset"]), false)
	for spawn: Dictionary in _data["spawns"]:
		assert_eq(String(spawn.get("anchor", "player")), "origin", "%s is placed from the origin" % spawn["name"])
		_add(rows, String(spawn["name"]), _vec(spawn["offset"]), false)
	assert_eq(rows.size(), 13, "a row per faction")
	for row: int in rows:
		var entries: Array = rows[row]
		var markers: Array = entries.filter(func(e: Dictionary) -> bool: return e["marker"])
		markers.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["at"].z < b["at"].z)
		assert_gt(markers.size(), 0, "row %d has a marker" % row)
		var first: Dictionary = markers[0]
		assert_almost_eq(first["at"].z, _mouth.z, LEVEL_M, "%s level with the mouth" % first["name"])
		for i: int in range(1, markers.size()):
			assert_gt(markers[i]["at"].z, markers[i - 1]["at"].z, "%s behind %s, toward the tail" % [markers[i]["name"],
					markers[i - 1]["name"]])
		for e: Dictionary in entries:
			assert_gte(e["at"].z, first["at"].z - LEVEL_M, "%s at or behind its row's first marker" % e["name"])
			assert_lt(e["at"].z, _hull_tail(), "%s alongside the station" % e["name"])


func test_beacons_and_ships_stand_on_their_row_s_line_with_even_gaps() -> void:
	if not _ready_or_pending():
		return
	var lines: Array[float] = _row_lines()
	assert_eq(lines.size(), 13, "one line a faction: its beacons stand on it")
	var last_edge: float = -INF
	for row: int in lines.size():
		var beacons: Array[float] = []
		for prop: Dictionary in _data["props"]:
			if prop["type"] == "nav_buoy" and is_equal_approx(_vec(prop["position"]).x, lines[row]):
				beacons.append(_vec(prop["position"]).z)
		var left: float = INF
		var right: float = -INF
		var stern: float = -INF
		for box: AABB in _boxes_of(row):
			var what: String = "row %d, the ship at z %.0f" % [row, box.get_center().z]
			assert_almost_eq(box.get_center().x, lines[row], LINE_M, "%s: on its beacon's line" % what)
			var heads: Array = beacons.filter(func(z: float) -> bool: return z > stern and z < box.position.z)
			if heads.is_empty():
				assert_gt(box.position.z - stern, SHIP_GAP_MIN_M, "%s: clear of the one before it" % what)
			else:
				assert_almost_eq(box.position.z - float(heads.max()), AFTER_BEACON_M, LINE_M, "%s: the same way behind its beacon" % what)
			left = minf(left, box.position.x)
			right = maxf(right, box.end.x)
			stern = box.end.z
		assert_gt(left - last_edge, ROW_GAP_MIN_M, "row %d stands clear of the one beside it" % row)
		last_edge = right


func test_the_player_starts_ahead_of_the_mouth_sunward_of_the_rows_facing_the_lineup() -> void:
	if not _ready_or_pending():
		return
	var to_star: Vector3 = _to_star(0.0)
	var sunward: Vector3 = Vector3(to_star.x, to_star.y, 0.0).normalized()  # across the station's axis
	var player: Dictionary = _data["player"]
	var at: Vector3 = _vec(player["position"]) - _station
	var start: Vector3 = at - _mouth
	var ships: Array[Vector3] = _ships()
	var outermost: float = -INF
	for ship: Vector3 in ships:
		outermost = maxf(outermost, ship.dot(sunward))
	assert_almost_eq(-start.z, AHEAD_M, START_TOLERANCE_M, "ahead of the mouth along the bow axis")
	assert_almost_eq(at.dot(sunward) - outermost, BEYOND_ROWS_M, START_TOLERANCE_M, "sunward of every row")
	assert_almost_eq((start - start.dot(sunward) * sunward - Vector3(0, 0, start.z)).length(), 0.0, START_TOLERANCE_M,
			"and nowhere else")
	var forward: Vector3 = _vec(player["forward"]).normalized()
	var middle: Vector3 = Vector3.ZERO
	for ship: Vector3 in ships:
		middle += ship / ships.size()
	assert_gt(forward.dot((middle - at).normalized()), AIM_COS, "facing the lineup's middle")
	assert_gt(forward.dot((_mouth - at).normalized()), IN_VIEW_COS, "the docking bay's mouth in view")
	for ship: Vector3 in ships:
		assert_gt(forward.dot((ship - at).normalized()), IN_VIEW_COS, "the ship at %s in view" % ship)


func test_every_ship_faces_the_station_s_front_its_bow_seen_from_the_start() -> void:
	var start: Vector3 = _vec((_data["player"] as Dictionary)["position"])
	var ships: Array[Dictionary] = []
	ships.append_array(_data["capitals"])
	ships.append_array(_data["spawns"])
	for ship: Dictionary in ships:
		var name: String = String(ship.get("name", ship["type"]))
		var forward: Vector3 = _vec(ship.get("forward", [0, 0, -1])).normalized()
		assert_gt(forward.dot(Vector3.FORWARD), 0.9, "%s's bow toward the station's front (-z)" % name)
		assert_gt(forward.dot(start - _vec(ship["offset"])), 0.0, "%s shows its bow to the player's start" % name)


func test_every_ship_stands_in_the_sun() -> void:
	if not _ready_or_pending():
		return
	var ships: Array[Array] = []
	for cap: Dictionary in _data["capitals"]:
		ships.append([cap["type"], _vec(cap["offset"])])
	for spawn: Dictionary in _data["spawns"]:
		ships.append([spawn["name"], _vec(spawn["offset"])])
	var dark := PackedStringArray()
	for time_s: float in [0.0, LIT_FOR_S]:
		var to_star: Vector3 = _to_star(time_s)
		var shadow_radius: float = _shadow_radius(to_star)
		for ship: Array in ships:
			var off: Vector3 = ship[1] - _station
			var sunward: float = off.dot(to_star)
			if sunward <= 0.0:
				dark.append("%s on the dark side (%.0f s)" % [ship[0], time_s])
			if sunward < 0.0 and (off - sunward * to_star).length() < shadow_radius:
				dark.append("%s in the station's shadow (%.0f s)" % [ship[0], time_s])
	assert_eq(dark.size(), 0, "not in the sun: %s" % "; ".join(dark))


func test_no_ship_throws_its_shadow_on_another() -> void:
	if not _ready_or_pending():
		return
	var hulls: Array[Dictionary] = _hull_boxes()
	assert_gt(hulls.size(), 70, "the whole line-up is measured")
	var shaded := PackedStringArray()
	for time_s: float in [0.0, 0.5 * LIT_FOR_S, LIT_FOR_S]:
		var to_star: Vector3 = _to_star(time_s)
		for sunny: Dictionary in hulls:
			for other: Dictionary in hulls:
				# Seen from `other`, `sunny` is in the way when the box of all their differences meets the line to the sun.
				var a: AABB = sunny["box"]
				var b: AABB = other["box"]
				var between := AABB(a.position - b.end, a.size + b.size)
				if sunny != other and between.intersects_segment(Vector3.ZERO, to_star * SHADOW_REACH_M) != null:
					shaded.append("%s on %s" % [sunny["name"], other["name"]])
	assert_eq(shaded.size(), 0, "no shadow falls on a ship: %s" % "; ".join(shaded))


func test_the_rows_climb_like_stairs_and_the_beacons_with_them() -> void:
	var lines: Array[float] = _row_lines()
	var last: float = -INF
	for row: int in lines.size():
		var level: float = NAN
		for prop: Dictionary in _data["props"]:
			if prop["type"] == "nav_buoy" and is_equal_approx(_vec(prop["position"]).x, lines[row]):
				var y: float = _vec(prop["position"]).y
				assert_true(is_nan(level) or is_equal_approx(level, y), "%s level with its row's first beacon" % prop["name"])
				level = y
		for key: String in ["capitals", "spawns"]:
			for ship: Dictionary in _data[key]:
				var at: Vector3 = _vec(ship["offset"])
				if _row_of(at.x) == row:
					assert_almost_eq(at.y, level, GROUP_RISE_M, "%s level with its beacon" % ship.get("name", ship["type"]))
		assert_gt(level, last, "row %d stands higher than the one on its sunny side" % row)
		last = level


func _ready_or_pending() -> bool:
	if _hull.is_empty():
		pending("the station is not generated")
		return false
	return true


func _add(rows: Dictionary, name: String, at: Vector3, marker: bool) -> void:
	var local: Vector3 = at - _station
	var row: int = _row_of(at.x)
	if not rows.has(row):
		rows[row] = []
	rows[row].append({"name": name, "at": local, "marker": marker})


# The row an entry stands in: the one whose first beacon is nearest across the axis.
func _row_of(x: float) -> int:
	var xs: Array[float] = _row_lines()
	var best: int = 0
	for i: int in xs.size():
		if absf(xs[i] - x) < absf(xs[best] - x):
			best = i
	return best


# Each row's line: the x of its beacons, sunward row first.
func _row_lines() -> Array[float]:
	var xs: Array[float] = []
	for prop: Dictionary in _data["props"]:
		var x: float = _vec(prop["position"]).x
		if prop["type"] == "nav_buoy" and not xs.has(x):
			xs.append(x)
	xs.sort()
	return xs


# The boxes of a row's ships in the scenario's frame, each group flown side by side as one, front to back.
func _boxes_of(row: int) -> Array[AABB]:
	var boxes: Array[AABB] = []
	for key: String in ["props", "capitals", "spawns"]:
		for entry: Dictionary in _data[key]:
			var at: Vector3 = _vec(entry.get("offset", entry.get("position")))
			if entry["type"] == "nav_buoy" or _row_of(at.x) != row:
				continue
			var asset: String = String(entry.get("asset", ShipCatalog.entry_text(StringName(entry["type"]), "asset")))
			var manifest: Dictionary = MeshAssets.read_manifest(asset)
			if manifest.is_empty():
				continue
			var low: Vector3 = _vec(manifest["aabb_min"])
			boxes.append(AABB(at + low, _vec(manifest["aabb_max"]) - low))
	boxes.sort_custom(func(a: AABB, b: AABB) -> bool: return a.position.z < b.position.z)
	var groups: Array[AABB] = []
	for box: AABB in boxes:
		if not groups.is_empty() and box.position.z < groups[-1].end.z:
			groups[-1] = groups[-1].merge(box)
		else:
			groups.append(box)
	return groups


# Every parked hull's box in the scenario's frame, with its name.
func _hull_boxes() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for key: String in ["props", "capitals", "spawns"]:
		for entry: Dictionary in _data[key]:
			if entry["type"] == "nav_buoy":
				continue
			var asset: String = String(entry.get("asset", ShipCatalog.entry_text(StringName(entry["type"]), "asset")))
			var manifest: Dictionary = MeshAssets.read_manifest(asset)
			if manifest.is_empty():
				continue
			var low: Vector3 = _vec(manifest["aabb_min"])
			var at: Vector3 = _vec(entry.get("offset", entry.get("position")))
			out.append({"name": entry.get("name", entry["type"]), "box": AABB(at + low, _vec(manifest["aabb_max"]) - low)})
	return out


# Every ship's place in the station's frame.
func _ships() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for cap: Dictionary in _data["capitals"]:
		out.append(_vec(cap["offset"]) - _station)
	for spawn: Dictionary in _data["spawns"]:
		out.append(_vec(spawn["offset"]) - _station)
	return out


func _hull_tail() -> float:
	var tail: float = -INF
	for box: AABB in _hull:
		tail = maxf(tail, box.end.z)
	return tail


# The direction to the system's star from the station at `time_s` after the scenario's epoch, game axes.
func _to_star(time_s: float) -> Vector3:
	var system: StarSystem = StarSystem.load_system(StringName(_data["system_id"]))
	assert_true(system.is_valid(), "; ".join(system.errors))
	var star: StringName = &""
	for id: StringName in system.body_ids:
		if star == &"" and system.info(id)["kind"] == &"star":
			star = id
	var spec: Variant = ScenarioFrame.parse(_data["anchor"], _data["epoch"], SCENARIO)
	var frame: Dictionary = ScenarioFrame.resolve(spec, system, 0, PackedFloat64Array([0, 0, 0]), Vector3.FORWARD)
	assert_true(frame["ok"], frame["error"])
	var seen: PackedFloat64Array = ScenarioFrame.place_in_scene(frame, system, star, float(frame["epoch_s"]) + time_s)
	assert_eq(seen.size(), 3, "the star is placed")
	return (Vector3(seen[0], seen[1], seen[2]) - _station).normalized() if seen.size() == 3 else Vector3.ZERO


# How far the station's shadow reaches from its axis for a star in direction `to_star`: its farthest hull corner across that line.
func _shadow_radius(to_star: Vector3) -> float:
	var reach: float = 0.0
	for box: AABB in _hull:
		for i: int in 8:
			var corner: Vector3 = box.get_endpoint(i)
			reach = maxf(reach, (corner - corner.dot(to_star) * to_star).length())
	return reach


static func _vec(a: Variant) -> Vector3:
	var v: Array = a
	return Vector3(float(v[0]), float(v[1]), float(v[2]))
