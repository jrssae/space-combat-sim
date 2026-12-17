extends GutTest
## The cargo bay's line (M10-T101, Q138): a freighter being worked or pulling out keeps the player waiting in line; one still
## positioning gives way, so the player goes first; the waiting spot lies off the lane, away from the docking lane below it, clear
## of the lane, the freighter at the hold point and its pods, and of the station's other lanes and waiting places.

## Least room between the waiting spot and the cargo lane, the hold point or a docking lane, m: a Saturn 8 (about 250 m long)
## turning there, with margin.
const CLEAR_M: float = 400.0


func test_the_freighters_phase_follows_its_cargo_state() -> void:
	assert_eq(CargoTraffic.phase_of(&""), CargoTraffic.Phase.POSITIONING, "no pods yet: on its way in or backing in")
	assert_eq(CargoTraffic.phase_of(&"working"), CargoTraffic.Phase.WORKING)
	assert_eq(CargoTraffic.phase_of(&"done"), CargoTraffic.Phase.LEAVING)
	assert_eq(CargoTraffic.phase_of(&"gone"), CargoTraffic.Phase.LEAVING)
	assert_eq(CargoTraffic.phase_name(CargoTraffic.Phase.FREE), "free")


func test_the_player_waits_behind_work_and_goes_before_a_freighter_still_positioning() -> void:
	assert_false(CargoTraffic.player_waits(CargoTraffic.Phase.FREE))
	assert_false(CargoTraffic.player_waits(CargoTraffic.Phase.POSITIONING), "the player has priority")
	assert_true(CargoTraffic.gives_way(CargoTraffic.Phase.POSITIONING), "the freighter gives way")
	assert_true(CargoTraffic.player_waits(CargoTraffic.Phase.WORKING), "pods at work: next in line")
	assert_true(CargoTraffic.player_waits(CargoTraffic.Phase.LEAVING), "pulling out: wait until the lane is clear")
	assert_false(CargoTraffic.gives_way(CargoTraffic.Phase.WORKING) or CargoTraffic.gives_way(CargoTraffic.Phase.LEAVING))
	assert_eq(CargoTraffic.busier(CargoTraffic.Phase.POSITIONING, CargoTraffic.Phase.WORKING), CargoTraffic.Phase.WORKING)
	assert_eq(CargoTraffic.busier(CargoTraffic.Phase.LEAVING, CargoTraffic.Phase.POSITIONING), CargoTraffic.Phase.LEAVING)
	assert_eq(CargoTraffic.busier(CargoTraffic.Phase.FREE, CargoTraffic.Phase.POSITIONING), CargoTraffic.Phase.POSITIONING)


func test_the_spot_is_out_along_the_lane_and_off_it_away_from_the_docking_lane() -> void:
	var hold := Vector3(0.0, 339.0, -4700.0)
	var toward := Vector3(0.0, 0.0, 1.0)
	var on_lane: Vector3 = hold - toward * CargoTraffic.SPOT_OUT_M
	var spot: Vector3 = CargoTraffic.spot(hold, toward, Vector3(0.0, -339.0, 30.0))
	assert_almost_eq((hold - spot).dot(toward), CargoTraffic.SPOT_OUT_M, 1e-3, "out along the lane")
	assert_almost_eq(spot.distance_to(on_lane), CargoTraffic.SPOT_SIDE_M, 1e-3, "off the lane")
	assert_almost_eq(spot.y, hold.y + CargoTraffic.SPOT_SIDE_M, 1e-3, "straight away from the docking lane below")
	var beside: Vector3 = CargoTraffic.spot(hold, toward)
	assert_almost_eq(absf(beside.x), CargoTraffic.SPOT_SIDE_M, 1e-3, "with nothing to keep clear of, beside the lane")
	assert_almost_eq(beside.y, hold.y, 1e-3)


func test_the_spot_is_clear_of_the_lanes_and_waiting_places_on_the_station() -> void:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	var hardpoints: StationHardpoints = StationHardpoints.from_manifest(manifest)
	if not hardpoints.valid:
		pending("the babylon5_station_ref asset is not generated")
		return
	var pivot: Array = manifest.get("pieces", {}).get("drum", {}).get("pivot", [0.0, 0.0, 0.0])
	var plan: DockingPlan = DockingPlan.build(hardpoints, Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2])))
	var cargo: Dictionary = hardpoints.cargo_bay
	var hold: Vector3 = cargo["cargo_bay_hold"]
	var toward: Vector3 = (cargo["cargo_bay_hold_forward"] as Vector3).normalized()
	var out: Vector3 = (cargo["cargo_bay_approach"] as Array)[0]
	var inward: Vector3 = (plan.dock_in[1]["at"] as Vector3) - (plan.dock_in[0]["at"] as Vector3)
	var turn: Vector3 = hold - toward * DockingPlan.TURN_SHORT_M
	assert_eq(CargoTraffic.to_dock_lane(null, turn), Vector3.ZERO)
	var spot: Vector3 = CargoTraffic.spot(hold, toward, CargoTraffic.to_dock_lane(plan, hold - toward * CargoTraffic.SPOT_OUT_M))
	var entry: Vector3 = out - toward * StationTraffic.ENTRY_OUT_M
	assert_gt(_to_segment(spot, entry, cargo["cargo_bay_entry"]), CLEAR_M, "%s clear of the cargo lane and the pods' way" % spot)
	assert_gt(spot.distance_to(hold), CLEAR_M, "%s clear of the freighter at the hold point" % spot)
	assert_gt(spot.distance_to(turn), CLEAR_M, "%s clear of a freighter turning at the turning point" % spot)
	var queue_end: Vector3 = (plan.dock_in[0]["at"] as Vector3) - inward.normalized() \
			* (StationTraffic.ENTRY_OUT_M + 6.0 * StationTraffic.QUEUE_SPACING_M)
	assert_gt(_to_segment(spot, plan.airlock, queue_end), _to_segment(turn, plan.airlock, queue_end) + CLEAR_M,
			"%s farther from the docking lane and its queue than the cargo lane is" % spot)
	for liner: Vector3 in StandoffArea.station().spots:
		assert_gt(spot.distance_to(liner), StandoffArea.station().room_m + CLEAR_M, "%s clear of a liner's spot" % spot)
	assert_lt(spot.distance_to(hold), Station.BAY_REACH_M, "%s within the cargo bay's reach of the hold point" % spot)


static func _to_segment(p: Vector3, a: Vector3, b: Vector3) -> float:
	var ab: Vector3 = b - a
	var t: float = clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a + ab * t)
