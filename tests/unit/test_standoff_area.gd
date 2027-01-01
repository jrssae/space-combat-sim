extends GutTest
## Where an oversize hull that is not a cargo vessel (the Asimov) holds station at Babylon 5 (M10-T101, Q124): the standoff area's
## spots lie forward of the docking sphere, each with its room clear of the docking lane and its queue, the yield slots, the
## fighters' entry and waiting points, the cargo bay's lane and T100's oversize free-flight start; the AI liners hold at the same
## spots. On the generated station and the data.

## Least room between a spot's room and any lane or waiting point, metres (as T100's oversize start).
const CLEAR_M: float = 300.0

var hardpoints: StationHardpoints
var plan: DockingPlan
var inward: Vector3
var area: StandoffArea


func before_all() -> void:
	area = StandoffArea.station()
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	hardpoints = StationHardpoints.from_manifest(manifest)
	if not hardpoints.valid:
		return
	var pivot: Array = manifest.get("pieces", {}).get("drum", {}).get("pivot", [0.0, 0.0, 0.0])
	plan = DockingPlan.build(hardpoints, Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2])))
	inward = (plan.mouth - (plan.dock_in[0]["at"] as Vector3)).normalized()


func _ready_station() -> bool:
	if plan == null or not plan.valid:
		pending("the babylon5_station_ref asset is not generated")
		return false
	return true


static func _to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab: Vector3 = b - a
	var t: float = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func _data() -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(DockingDirector.DATA_PATH))


func test_the_area_is_the_liners_spots_with_room_for_an_asimov() -> void:
	assert_eq(area.spots.size(), LinerSchedule.MAX_AT_ONCE, "a spot for each liner at once")
	assert_gte(area.room_m, 599.5, "room for the Asimov's length")
	var liners := LinerTraffic.new(null)
	var parsed: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(StationTraffic.DATA_PATH))
	liners.load_data(parsed["liner"])
	assert_eq(liners.spots, area.spots, "the AI liners hold at the area's spots")
	assert_true(area.contains(area.spots[0] + Vector3(0.0, 0.0, area.room_m - 1.0)))
	assert_false(area.contains(area.spots[0] + Vector3(area.room_m + 1.0, 0.0, 0.0)))


func test_the_spots_are_forward_of_the_docking_sphere() -> void:
	if not _ready_station():
		return
	for spot: Vector3 in area.spots:
		assert_lt((spot - plan.mouth).dot(inward) + area.room_m, 0.0, "%s wholly in front of the bow" % spot)
		assert_between(spot.distance_to(plan.mouth), 2000.0, 6000.0, "%s near enough for the shuttles" % spot)


func test_the_spots_are_clear_of_the_lanes_and_the_oversize_start() -> void:
	if not _ready_station():
		return
	var data: Dictionary = _data()
	var far: Vector3 = plan.dock_in[0]["at"]
	var below: Vector3 = Vector3.DOWN
	var side: Vector3 = inward.cross(Vector3.UP).normalized()
	var queue_end: Vector3 = far - inward * (StationTraffic.ENTRY_OUT_M + 6.0 * StationTraffic.QUEUE_SPACING_M)
	var cargo: Dictionary = hardpoints.cargo_bay
	var cargo_from: Vector3 = (cargo["cargo_bay_approach"] as Array)[0]
	var o: Dictionary = data["outside_start"]
	var start: Vector3 = DockingBayLaunch.outside_pose(plan.mouth, inward, Vector3.UP, float(o["out_m"]), float(o["side_m"]),
			float(o["up_m"])).origin
	var priority: Dictionary = data["priority"]
	var wingman: Dictionary = data["wingman"]
	var wait: Dictionary = data["wing_wait"]
	var need: float = area.room_m + CLEAR_M
	for spot: Vector3 in area.spots:
		assert_gt(_to_segment(spot, plan.airlock, queue_end), need, "%s clear of the docking lane and its queue" % spot)
		assert_gt(_to_segment(spot, cargo_from, cargo["cargo_bay_entry"]), need, "%s clear of the cargo bay's lane" % spot)
		assert_gt(spot.distance_to(start), need, "%s away from the oversize free-flight start" % spot)
		for k: int in 4:
			var off: float = float(priority["yield_off_m"]) + StationTraffic.YIELD_SPACING_M * float(k)
			for s: float in [-1.0, 1.0]:
				var a: Vector3 = plan.mouth - inward * float(priority["commit_out_m"]) + side * s * off
				assert_gt(_to_segment(spot, a, far + side * s * off), need, "%s clear of yield slot %d" % [spot, k])
				var stand: Vector3 = plan.mouth - inward * float(wait["out_m"]) \
						+ side * s * (float(wait["side_m"]) + float(wait["spacing_m"]) * k) + below * float(wait["below_m"])
				assert_gt(spot.distance_to(stand), need, "%s clear of wing stand-off %d" % [spot, k])
		var holds: Array[Vector3] = DockingLane.hold_directions(float(wingman["hold_radius_m"]), float(wingman["hold_spacing_m"]))
		for k: int in holds.size():
			var entry: Vector3 = far + (-inward * holds[k].x + below * holds[k].y + (-inward).cross(below) * holds[k].z) * float(wingman["hold_radius_m"])
			assert_gt(spot.distance_to(entry), need, "%s clear of fighter holding place %d" % [spot, k])
	assert_gt(area.spots[0].distance_to(area.spots[1]), 2.0 * area.room_m, "two liners never share room")
