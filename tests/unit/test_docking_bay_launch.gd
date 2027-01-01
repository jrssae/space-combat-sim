extends GutTest
## Where the player's ship lies and goes on a launch out of Babylon 5's main docking bay, and where a hull too big for the bay
## starts free flight (M10-T100, Q122): in the void nose out, wholly behind the inner doors and short of the back wall; a long hull
## docking goes deep enough for the doors to shut behind it; the pilot takes it 300 m out; the oversize start sits near the docking
## sphere, nose on the mouth, clear of the station's traffic lanes and waiting points. On the generated station and the data.

## Least room between the oversize start and any lane or waiting point, metres (a Saturn 8 is 258 m long).
const CLEAR_M: float = 300.0

var hardpoints: StationHardpoints
var plan: DockingPlan
var doors: Vector3
var void_depth: float
var inward: Vector3
var drum: Vector3


func before_all() -> void:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	hardpoints = StationHardpoints.from_manifest(manifest)
	if not hardpoints.valid:
		return
	var pivot: Array = manifest.get("pieces", {}).get("drum", {}).get("pivot", [0.0, 0.0, 0.0])
	drum = Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2]))
	plan = DockingPlan.build(hardpoints, drum)
	var bay: Dictionary = hardpoints.main_docking_bay
	doors = (bay["main_docking_bay_doors"] as Vector3) + drum
	inward = (plan.mouth - (plan.dock_in[0]["at"] as Vector3)).normalized()
	void_depth = ((bay["main_docking_bay_airlock"] as Vector3) + drum - doors).dot(inward)


func _ready_station() -> bool:
	if plan == null or not plan.valid:
		pending("the babylon5_station_ref asset is not generated")
		return false
	return true


func _depth(p: Vector3) -> float:
	return (p - doors).dot(inward)


func test_the_start_lies_nose_out_wholly_behind_the_doors() -> void:
	if not _ready_station():
		return
	var gap: float = DockingBayFit.WALL_GAP_M
	for reach: Vector2 in [Vector2(4.4, 5.6), Vector2(23.5, 14.5), Vector2(73.8, 47.8)]:  # a Starfury, the crew shuttle, the Panama
		var pose: Transform3D = DockingBayLaunch.start_pose(plan.airlock, doors, inward, void_depth, reach, Vector3.UP)
		assert_almost_eq(-pose.basis.z.dot(inward), -1.0, 1e-4, "nose out of the bay")
		assert_almost_eq(pose.basis.y.dot(Vector3.UP), 1.0, 1e-4, "lying square, top to the drum's top")
		var centre: float = _depth(pose.origin)
		assert_gte(centre - reach.x, gap - 1e-3, "nose behind the doors (%s)" % reach)
		assert_lte(centre + reach.y, void_depth - gap + 1e-3, "stern short of the back wall (%s)" % reach)
	var small: Transform3D = DockingBayLaunch.start_pose(plan.airlock, doors, inward, void_depth, Vector2(4.4, 5.6), Vector3.UP)
	assert_almost_eq(small.origin.distance_to(plan.airlock), 0.0, 1e-3, "a short hull starts where the traffic's undocking ships do")


func test_a_long_hull_stops_deep_enough_for_the_doors_to_shut() -> void:
	if not _ready_station():
		return
	var lane_end: float = _depth(plan.airlock)
	var clear: float = 3.0
	assert_eq(DockingBayLaunch.stop_depth(lane_end, void_depth, Vector2(4.4, 5.6), clear), lane_end, "a Starfury stops at the lane's end")
	var panama := Vector2(73.8, 47.8)
	var stop: float = DockingBayLaunch.stop_depth(lane_end, void_depth, panama, clear)
	assert_gt(stop - panama.y, clear, "the Panama's stern is past the doors")
	assert_lte(stop + panama.x, void_depth - DockingBayFit.WALL_GAP_M + 1e-3, "and its nose short of the back wall")


func test_the_pilot_takes_over_out_of_the_mouth() -> void:
	assert_false(DockingBayLaunch.released(-DockingBayLaunch.RELEASE_OUT_M + 1.0))
	assert_true(DockingBayLaunch.released(-DockingBayLaunch.RELEASE_OUT_M))
	assert_true(DockingBayLaunch.in_mouth(-10.0, 15.0), "its stern still in the mouth")
	assert_false(DockingBayLaunch.in_mouth(-20.0, 15.0), "wholly out")


# The oversize start, for a hull reaching `reach` from its origin (0: a ship, whose room the start's own numbers hold).
func _outside(reach: float = 0.0) -> Transform3D:
	var tuning := DockingTuning.new()
	tuning.load_file(DockingDirector.DATA_PATH)
	var at: Vector3 = tuning.capital_start(reach)
	return DockingBayLaunch.outside_pose(plan.mouth, inward, Vector3.UP, at.x, at.y, at.z)


# How far each capital the player may fly reaches from its origin, by type.
func _capital_reaches() -> Dictionary:
	var out: Dictionary = {}
	for type: StringName in FreeFlightShips.types():
		if ShipCatalog.is_capital(type):
			var manifest: Dictionary = MeshAssets.read_manifest(ShipCatalog.hull_spec(type).asset_id)
			var low: Array = manifest["aabb_min"]
			var high: Array = manifest["aabb_max"]
			out[type] = Vector3(maxf(-low[0], high[0]), maxf(-low[1], high[1]), maxf(-low[2], high[2])).length()
	return out


static func _to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab: Vector3 = b - a
	var t: float = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)


func test_the_oversize_start_is_near_the_sphere_facing_the_bay() -> void:
	if not _ready_station():
		return
	var pose: Transform3D = _outside()
	var to_mouth: Vector3 = plan.mouth - pose.origin
	assert_between(to_mouth.length(), 1000.0, 2500.0, "near the docking sphere (the old start was 8 km out)")
	assert_almost_eq(-pose.basis.z.dot(to_mouth.normalized()), 1.0, 1e-4, "nose on the mouth")
	assert_gt(to_mouth.dot(inward), 0.0, "in front of the bow")


func test_the_oversize_start_is_clear_of_the_traffic() -> void:
	if _ready_station():
		_assert_clear("a ship", 0.0)


## A capital starts farther out by its own size: no part of it reaches a lane or a waiting point, and it still faces the bay.
func test_every_flyable_capitals_start_is_clear_of_the_traffic() -> void:
	if not _ready_station():
		return
	var reaches: Dictionary = _capital_reaches()
	assert_eq(reaches.size(), 31, "every capital in the free-flight list")
	for type: StringName in reaches:
		_assert_clear(String(type), reaches[type])
		var pose: Transform3D = _outside(reaches[type])
		assert_almost_eq(-pose.basis.z.dot((plan.mouth - pose.origin).normalized()), 1.0, 1e-4, "%s: nose on the mouth" % type)
		for spot: Vector3 in StandoffArea.station().spots:
			assert_gt(pose.origin.distance_to(spot), reaches[type] + StandoffArea.station().room_m + CLEAR_M,
					"%s: clear of the liners' spots" % type)


func _assert_clear(who: String, reach: float) -> void:
	var at: Vector3 = _outside(reach).origin
	var room: float = CLEAR_M + reach
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DockingDirector.DATA_PATH))
	var far: Vector3 = plan.dock_in[0]["at"]
	var below: Vector3 = Vector3.DOWN
	var side: Vector3 = inward.cross(Vector3.UP).normalized()
	# The docking lane, from the airlock out past the traffic's queue (StationTraffic.ENTRY_OUT_M, six ships) on its axis.
	var queue_end: Vector3 = far - inward * (StationTraffic.ENTRY_OUT_M + 6.0 * StationTraffic.QUEUE_SPACING_M)
	assert_gt(_to_segment(at, plan.airlock, queue_end), room, who + ": clear of the docking lane and its queue")
	# The cargo bay's lane along the spine, from its approach to the bay.
	var cargo: Dictionary = hardpoints.cargo_bay
	var cargo_from: Vector3 = (cargo["cargo_bay_approach"] as Array)[0]
	assert_gt(_to_segment(at, cargo_from, cargo["cargo_bay_entry"]), room, who + ": clear of the cargo bay's lane")
	# Where docking civilians stand aside for a fighter: either side of the lane, four slots out, from the commit point out.
	var priority: Dictionary = data["priority"]
	for k: int in 4:
		var off: float = float(priority["yield_off_m"]) + StationTraffic.YIELD_SPACING_M * float(k)
		for s: float in [-1.0, 1.0]:
			var a: Vector3 = plan.mouth - inward * float(priority["commit_out_m"]) + side * s * off
			assert_gt(_to_segment(at, a, far + side * s * off), room, "%s: clear of yield slot %d" % [who, k])
	# The fighters' entry points below the lane and the wingmen's stand-offs beside and below the bow.
	var wingman: Dictionary = data["wingman"]
	var holds: Array[Vector3] = DockingLane.hold_directions(float(wingman["hold_radius_m"]), float(wingman["hold_spacing_m"]))
	for q: int in holds.size():
		var entry: Vector3 = far + (-inward * holds[q].x + below * holds[q].y + (-inward).cross(below) * holds[q].z) * float(wingman["hold_radius_m"])
		assert_gt(at.distance_to(entry), room, "%s: clear of fighter entry point %d" % [who, q])
	var wait: Dictionary = data["wing_wait"]
	for k: int in 4:
		for s: float in [-1.0, 1.0]:
			var stand: Vector3 = plan.mouth - inward * float(wait["out_m"]) \
					+ side * s * (float(wait["side_m"]) + float(wait["spacing_m"]) * k) + below * float(wait["below_m"])
			assert_gt(at.distance_to(stand), room, "%s: clear of wing stand-off %d" % [who, k])
	# The Cobra bays launch out of the drum's arms, well aft of the start whatever the drum's turn.
	for bay: Dictionary in hardpoints.cobra_bays:
		var door: Vector3 = (bay["door"] as Vector3) + drum
		assert_gt((door - at).dot(inward), 1000.0, "%s: well forward of %s" % [who, bay["name"]])
