extends GutTest
## The place alongside Babylon 5 where a capital ship is repaired: for every capital the player may fly, its turning circle with the room
## the pilot may miss the place by is clear of the station, the lanes, and the waiting ships, and is within 2 km of the station.

const CLEAR_M: float = 100.0

var plan: DockingPlan
var drum: Vector3
var inward: Vector3
var hardpoints: StationHardpoints
var tuning := DockingTuning.new()
var rule: Dictionary


func before_all() -> void:
	rule = JsonFile.load_checked(StationRepairs.DATA_PATH)["data"]
	tuning.load_file(DockingDirector.DATA_PATH)
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	hardpoints = StationHardpoints.from_manifest(manifest)
	if hardpoints.valid:
		drum = JsonFile.vec3(manifest["pieces"]["drum"]["pivot"])
		plan = DockingPlan.build(hardpoints, drum)
		inward = (plan.mouth - (plan.dock_in[0]["at"] as Vector3)).normalized()


static func _to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	return p.distance_to(Geometry3D.get_closest_point_to_segment(p, a, b))


static func _reaches() -> Dictionary[StringName, float]:
	var out: Dictionary[StringName, float] = {}
	for type: StringName in FreeFlightShips.types():
		if ShipCatalog.is_capital(type):
			var manifest: Dictionary = MeshAssets.read_manifest(ShipCatalog.hull_spec(type).asset_id)
			out[type] = JsonFile.vec3(manifest["aabb_min"]).abs().max(JsonFile.vec3(manifest["aabb_max"]).abs()).length()
	return out


func test_every_capitals_place_is_near_the_station_and_clear() -> void:
	if plan == null or not plan.valid:
		pending("the babylon5_station_ref asset is not generated")
		return
	var reaches: Dictionary[StringName, float] = _reaches()
	assert_gt(reaches.size(), 25)
	for type: StringName in reaches:
		for side: float in [1.0, -1.0]:
			_look(type, RepairBerth.place(plan.mouth, inward, reaches[type], side, rule["berth"]), reaches[type] + float(rule["arrive_m"]), reaches[type])


func _look(type: StringName, at: Vector3, room: float, reach: float) -> void:
	var gap: float = INF
	for box: AABB in tuning.boxes:
		gap = minf(gap, at.distance_to(at.clamp(box.position, box.end)))
	assert_gt(gap, room, "%s: clear of the station" % type)
	assert_lt(gap - reach, 2000.0, "%s: within 2 km of it" % type)
	var far: Vector3 = plan.dock_in[0]["at"]
	var queue_end: Vector3 = far - inward * (StationTraffic.ENTRY_OUT_M + 6.0 * StationTraffic.QUEUE_SPACING_M)
	assert_gt(_to_segment(at, plan.airlock, queue_end), room + CLEAR_M, "%s: clear of the docking lane" % type)
	var cargo: Dictionary = hardpoints.cargo_bay
	assert_gt(_to_segment(at, (cargo["cargo_bay_approach"] as Array)[0], cargo["cargo_bay_entry"]), room + CLEAR_M, "%s: clear of the cargo lane" % type)
	var radius: float = tuning.hold_radius_m
	for way: Vector3 in DockingLane.hold_directions(radius, tuning.hold_spacing_m):
		var hold: Vector3 = far + (-inward * way.x + Vector3.DOWN * way.y + (-inward).cross(Vector3.DOWN) * way.z) * radius
		assert_gt(at.distance_to(hold), room + CLEAR_M, "%s: clear of the fighters' holding places" % type)
	for bay: Dictionary in hardpoints.cobra_bays:
		var door_z: float = (bay["door"] as Vector3).z + drum.z
		assert_gt(door_z - at.z, room + CLEAR_M, "%s: clear of %s's way out, whatever the drum's turn" % [type, bay["name"]])


func test_the_far_side_serves_when_the_near_one_is_taken() -> void:
	var mouth := Vector3(0.0, 0.0, -9000.0)
	var near: Vector3 = RepairBerth.free_place(mouth, Vector3.BACK, 1000.0, [], rule["berth"])
	var far: Vector3 = RepairBerth.free_place(mouth, Vector3.BACK, 1000.0, [[near, 500.0]], rule["berth"])
	assert_almost_eq(far, Vector3(-near.x, near.y, near.z), Vector3.ONE * 0.01)
	assert_null(RepairBerth.free_place(mouth, Vector3.BACK, 1000.0, [[near, 500.0], [far, 500.0]], rule["berth"]))
