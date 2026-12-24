extends GutTest
## A fleet's lanes through one jump point: the opener on the axis, everyone else clear of the rest on the side it has in the fleet,
## inside the mouth.


func _plan(id: StringName) -> Dictionary:
	return FleetSandbox.fleet_point(FleetData.load_fleet(id))


func test_the_opener_has_the_axis_and_the_others_keep_their_side() -> void:
	var lanes: PackedVector2Array = FleetLanes.pack(PackedVector2Array([Vector2(100, 200), Vector2(50, 50), Vector2(50, 50), Vector2(10, 10)]),
			PackedVector2Array([Vector2.ZERO, Vector2(900, 0), Vector2(-900, 0), Vector2.ZERO]))
	assert_eq(lanes[0], Vector2.ZERO)
	assert_almost_eq(lanes[1].x, 250.0, FleetLanes.STEP_M)
	assert_almost_eq(lanes[2].x, -250.0, FleetLanes.STEP_M)
	assert_almost_eq(absf(lanes[3].y), 310.0, FleetLanes.STEP_M, "with no side of its own: above or below")


func test_every_fleet_fits_one_point_with_room_between_the_hulls() -> void:
	for id: StringName in FleetData.ids():
		var fleet: Dictionary = FleetData.load_fleet(id)
		var plan: Dictionary = _plan(id)
		if plan.is_empty():
			assert_true(FleetData.size_of(fleet["capitals"][0]["type"]) == Vector3.ZERO, "%s has a ship that opens a point" % id)
			continue
		var fit: VortexFit = plan["fit"]
		for lane: Vector2 in plan["lanes"]:
			assert_true(fit.contains(lane, 0.95), "%s: %s inside the mouth of %.0f m" % [id, lane, fit.mouth_radius_m])
		assert_lt(float(plan["spread_s"]), 60.0, "%s is in its places soon" % id)


func test_the_ships_stay_clear_of_each_other_on_the_way_to_their_places() -> void:
	for id: StringName in FleetData.ids():
		var fleet: Dictionary = FleetData.load_fleet(id)
		var plan: Dictionary = _plan(id)
		if plan.is_empty():
			continue
		var types: Array[StringName] = []
		var places := PackedVector3Array()
		for entry: Dictionary in fleet["capitals"]:
			types.append(entry["type"])
			places.append(entry["offset"])
		var ranks: PackedInt32Array = FleetLanes.order(places, FleetData.opener(types))
		for step: int in 21:
			var boxes: Array[AABB] = []
			for k: int in ranks.size():
				var from: Vector3 = (plan["mouth"] as Vector3) + Vector3(plan["lanes"][k].x, plan["lanes"][k].y, 0.0)
				var size: Vector3 = FleetData.size_of(types[ranks[k]])
				boxes.append(AABB(from.lerp(fleet["capitals"][ranks[k]]["offset"], step / 20.0) - 0.5 * size, size))
			for i: int in boxes.size():
				for j: int in range(i + 1, boxes.size()):
					assert_false(boxes[i].intersects(boxes[j]), "%s: ships %d and %d at %d%%" % [id, i, j, step * 5])


func test_the_ship_with_the_longer_way_out_has_the_outer_lane() -> void:
	var places := PackedVector3Array([Vector3(900.0, 0.0, 0.0), Vector3.ZERO, Vector3(400.0, 0.0, 0.0), Vector3(-400.0, 0.0, 0.0)])
	assert_eq(FleetLanes.order(places, 1), PackedInt32Array([1, 2, 3, 0]))
