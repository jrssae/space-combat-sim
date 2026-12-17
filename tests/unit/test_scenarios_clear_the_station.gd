extends GutTest
## Every scenario that places Babylon 5 keeps what it places clear of the station's hull (M10-T141): the player's start, props,
## capital ships, spawns and wing members, and asteroid belts. Measured against each collision shape's box in the station's frame
## (the drum's as the ring it sweeps), grown by a margin for what stands there. Reads JSON and the manifest only.

const SCENARIO_DIR: String = "res://data/scenarios/"
## Room kept round a fighter, prop or start point, and round a capital ship's middle (the largest hull's half length), metres.
const POINT_MARGIN_M: float = 300.0
const CAPITAL_MARGIN_M: float = 1000.0
## Room kept between a belt's box, grown by its largest rock, and the hull.
const BELT_MARGIN_M: float = 200.0

var _boxes: Array[AABB] = []


func before_all() -> void:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	if manifest.is_empty():
		return
	var pivot: Array = ((manifest["pieces"] as Dictionary)["drum"] as Dictionary)["pivot"]
	for piece: Dictionary in (manifest["collision"] as Dictionary)["pieces"]:
		for shape: Dictionary in piece["shapes"]:
			var points: Array = shape.get("points", [])
			if points.is_empty():
				continue
			var box := AABB(_vec(points[0]), Vector3.ZERO)
			var ring: float = 0.0
			for p: Array in points:
				box = box.expand(_vec(p))
				ring = maxf(ring, Vector2(float(p[0]), float(p[1])).length())
			if piece["name"] == "drum":
				box = AABB(Vector3(-ring, -ring, box.position.z + float(pivot[2])), Vector3(2.0 * ring, 2.0 * ring, box.size.z))
			_boxes.append(box)


func test_every_scenario_at_the_station_keeps_clear_of_its_hull() -> void:
	if _boxes.is_empty():
		pending("the station is not generated")
		return
	var checked: int = 0
	var near := PackedStringArray()
	for file: String in DirAccess.get_files_at(SCENARIO_DIR):
		if not file.ends_with(".json"):
			continue
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SCENARIO_DIR + file))
		var anchor: Dictionary = data.get("anchor", {})
		if String(anchor.get("place", "babylon5")) != "babylon5" or anchor.has("body") or anchor.has("orbit"):
			continue
		checked += 1
		var station: Vector3 = _vec(anchor.get("at", [0, 0, 0]))
		var player: Dictionary = data.get("player", {})
		var start: Vector3 = _vec(player.get("position", [0, 0, 0]))
		var places: Array[Array] = [["player", start, POINT_MARGIN_M]]
		for prop: Dictionary in data.get("props", []):
			places.append(["prop %s" % prop.get("name", prop.get("type", "")), _vec(prop["position"]), POINT_MARGIN_M])
		for cap: Dictionary in data.get("capitals", []):
			places.append(["capital %s" % cap.get("type", ""), _vec(cap.get("offset", [0, 0, 0])), CAPITAL_MARGIN_M])
		for spawn: Dictionary in data.get("spawns", []):
			places.append(["spawn %s" % spawn.get("name", spawn.get("type", "")), _placed(spawn, start), POINT_MARGIN_M])
		for wing: Dictionary in data.get("wings", []):
			for member: Dictionary in wing.get("members", []):
				places.append(["wing %s" % wing.get("name", ""), _placed(member, start), POINT_MARGIN_M])
		for place: Array in places:
			if _near_hull(AABB(place[1] - station, Vector3.ZERO), place[2]):
				near.append("%s: %s at %s" % [file, place[0], place[1]])
		for belt: Dictionary in data.get("asteroid_belts", []):
			var size: Vector3 = _vec(belt["size"])
			var rock: float = float((belt.get("radius_m", [0, 0]) as Array)[1])
			var box := AABB(_vec(belt["centre"]) - station - 0.5 * size, size).grow(rock)
			if _near_hull(box, BELT_MARGIN_M):
				near.append("%s: the belt at %s" % [file, belt["centre"]])
	assert_gt(checked, 8, "the scenarios at the station")
	assert_eq(near.size(), 0, "too near the hull: %s" % "; ".join(near))


# Where a spawn or wing member starts: its offset from the scenario's origin or from the player's start.
func _placed(entry: Dictionary, start: Vector3) -> Vector3:
	var offset: Vector3 = _vec(entry.get("offset", [0, 0, 0]))
	return offset + (start if String(entry.get("anchor", "player")) == "player" else Vector3.ZERO)


func _near_hull(box: AABB, margin_m: float) -> bool:
	for hull: AABB in _boxes:
		if hull.grow(margin_m).intersects(box) or hull.grow(margin_m).has_point(box.position):
			return true
	return false


static func _vec(a: Variant) -> Vector3:
	var v: Array = a
	return Vector3(float(v[0]), float(v[1]), float(v[2]))
