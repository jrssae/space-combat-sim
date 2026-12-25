extends GutTest
## How a fleet shares out its jump points, and the lanes through one: the opener on the axis, everyone else clear of the rest on the side it
## has in the fleet, inside the mouth its opener gives it; a second row or a second point only when that has no room.


func _shares(types: Array[StringName], places: PackedVector3Array, wings: Array = []) -> Dictionary:
	return FleetLanes.shares(types, places, wings)


func test_the_opener_has_the_axis_and_the_others_keep_their_side() -> void:
	var lanes: PackedVector2Array = FleetLanes.pack(PackedVector2Array([Vector2(100, 200), Vector2(50, 50), Vector2(50, 50), Vector2(10, 10)]),
			PackedVector2Array([Vector2.ZERO, Vector2(900, 0), Vector2(-900, 0), Vector2.ZERO]))
	assert_eq(lanes[0], Vector2.ZERO)
	assert_almost_eq(lanes[1].x, 250.0, FleetLanes.STEP_M)
	assert_almost_eq(lanes[2].x, -250.0, FleetLanes.STEP_M)
	assert_almost_eq(absf(lanes[3].y), 310.0, FleetLanes.STEP_M, "with no side of its own: above or below")


func test_every_fleet_fits_the_point_its_largest_hull_opens() -> void:
	for id: StringName in FleetData.ids():
		var fleet: Dictionary = FleetData.load_fleet(id)
		var shares: Array[FleetShare] = FleetSandbox.fleet_shares(fleet)
		if shares.is_empty():
			var lead: StringName = fleet["capitals"][0]["type"]
			assert_true(FleetData.size_of(lead) == Vector3.ZERO or CapitalData.fades(lead), "%s has a ship that opens a point, or fades in" % id)
			continue
		assert_eq(shares.size(), 1, String(id))
		var share: FleetShare = shares[0]
		var opener: Vector3 = FleetData.size_of(fleet["capitals"][share.lead]["type"])
		assert_almost_eq(share.fit.mouth_radius_m, 2.0 * maxf(opener.x, opener.y), 0.01, "%s: four times the opener's larger side across" % id)
		assert_eq([share.capitals.size(), share.wings.size()], [(fleet["capitals"] as Array).size(), (fleet["wings"] as Array).size()], "all of it")
		for k: int in share.capitals.size():
			var size: Vector3 = FleetData.size_of(fleet["capitals"][share.capitals[k]]["type"])
			assert_lt((share.capital_lanes[k].abs() + 0.5 * Vector2(size.x, size.y)).length(), share.fit.mouth_radius_m, "%s: inside the rim" % id)
			for j: int in k:
				var other: Vector3 = FleetData.size_of(fleet["capitals"][share.capitals[j]]["type"])
				var apart: Vector2 = (share.capital_lanes[k] - share.capital_lanes[j]).abs() - 0.5 * Vector2(size.x + other.x, size.y + other.y)
				assert_true(share.capital_rows[k] != share.capital_rows[j] or maxf(apart.x, apart.y) >= FleetLanes.LEAST_GAP_M, "%s: room between them" % id)


func test_the_ships_stay_clear_of_each_other_on_the_way_to_their_places() -> void:
	for id: StringName in FleetData.ids():
		var fleet: Dictionary = FleetData.load_fleet(id)
		for share: FleetShare in FleetSandbox.fleet_shares(fleet):
			for step: int in 21:
				var boxes: Array[AABB] = []
				for k: int in share.capitals.size():
					var entry: Dictionary = fleet["capitals"][share.capitals[k]]
					var from: Vector3 = share.mouth + Vector3(share.capital_lanes[k].x, share.capital_lanes[k].y, 0.0)
					var size: Vector3 = FleetData.size_of(entry["type"])
					boxes.append(AABB(from.lerp(entry["offset"], step / 20.0) - 0.5 * size, size))
				for i: int in boxes.size():
					for j: int in range(i + 1, boxes.size()):
						assert_false(boxes[i].intersects(boxes[j]), "%s: ships %d and %d at %d%%" % [id, i, j, step * 5])


func test_those_with_no_room_abreast_come_behind() -> void:
	var types: Array[StringName] = []
	var places := PackedVector3Array()
	for k: int in 6:
		types.append(&"raider_strike_carrier")
		places.append(Vector3(900.0 * k, 0.0, 0.0))
	var shares: Array[FleetShare] = _shares(types, places)["shares"]
	assert_eq(shares.size(), 1)
	assert_eq(shares[0].capital_rows[shares[0].capital_rows.size() - 1], 1, "a second row")
	assert_eq(shares[0].after_s(0), 0.0)
	assert_almost_eq(shares[0].after_s(1, 40.0), (FleetData.size_of(&"raider_strike_carrier").z + FleetLanes.GAP_M) / 40.0, 0.01, "clear of the first")


func test_a_further_point_opens_only_for_those_the_first_has_no_time_for() -> void:
	var types: Array[StringName] = [&"ea_hyperion", &"ea_hyperion"]
	var places := PackedVector3Array([Vector3.ZERO, Vector3(900, 0, 0)])
	assert_eq((_shares(types, places)["shares"] as Array).size(), 1)
	for k: int in 6:
		types.append(&"ea_nova")
		places.append(Vector3(1800.0 + 900.0 * k, 0, 0))
	var out: Dictionary = _shares(types, places)
	var shares: Array[FleetShare] = out["shares"]
	assert_eq(shares.size(), 2)
	assert_gt(Vector2(shares[0].mouth.x - shares[1].mouth.x, shares[0].mouth.y - shares[1].mouth.y).length(),
			shares[0].fit.mouth_radius_m + shares[1].fit.mouth_radius_m, "clear of each other")
	var total: int = (out["left"] as PackedInt32Array).size()
	for share: FleetShare in shares:
		total += share.capitals.size()
		assert_lte(share.after_s(share.capital_rows[-1]), share.hold_s, "in time")
	assert_eq(total, types.size(), "everybody once")


func test_the_ship_with_the_longer_way_out_has_the_outer_lane() -> void:
	var places := PackedVector3Array([Vector3(900.0, 0.0, 0.0), Vector3.ZERO, Vector3(400.0, 0.0, 0.0), Vector3(-400.0, 0.0, 0.0)])
	assert_eq(FleetLanes.order(places, 1), PackedInt32Array([1, 2, 3, 0]))
