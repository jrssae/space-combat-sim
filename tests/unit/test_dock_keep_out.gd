extends GutTest
## DockKeepOut (M8-T06): the way round the station to the docking lane. From anywhere within the bay's reach the next target is
## reached in a straight line that meets no solid, and following the targets ends on the lane.

## The mouth in the station's frame: the drum's point (z -5360.6) plus the drum's pivot, 3623.2 m forward of the station's middle.
const MOUTH := Vector3(0.0, 0.0, -8983.8)
const STEP_M: float = 8.0


func _game_boxes() -> Array[AABB]:
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(DockingDirector.DATA_PATH))
	return DockKeepOut.boxes_from(data["keep_out"])


func _game() -> DockKeepOut:
	return DockKeepOut.build(_game_boxes(), MOUTH + Vector3(0.0, 0.0, -400.0), 35.0, 60.0)


func _in_solid(point: Vector3, boxes: Array[AABB]) -> bool:
	for box: AABB in boxes:
		if box.has_point(point):
			return true
	return false


# Follows the targets from `start`; returns the steps taken, or -1 when it entered a solid or never arrived.
func _fly(keep: DockKeepOut, start: Vector3, boxes: Array[AABB]) -> int:
	var at: Vector3 = start
	for step: int in 1500:
		if at.distance_to(keep.goal) < STEP_M:
			return step
		at = at.move_toward(keep.next_target(at), STEP_M)
		if _in_solid(at, boxes):
			return -1
	return -1


func test_a_clear_line_goes_straight_to_the_goal() -> void:
	var keep: DockKeepOut = _game()
	var start: Vector3 = MOUTH + Vector3(60.0, -40.0, -680.0)
	assert_false(keep.blocked(start, keep.goal))
	assert_eq(keep.next_target(start), keep.goal)
	assert_almost_eq(keep.distance_left(start), start.distance_to(keep.goal), 1e-3)


func test_a_ship_beside_the_drum_is_led_round_to_the_bow() -> void:
	var keep: DockKeepOut = _game()
	var start: Vector3 = MOUTH + Vector3(1500.0, 0.0, 1000.0)
	assert_true(keep.blocked(start, keep.goal), "the drum is in the way")
	var first: Vector3 = keep.next_target(start)
	assert_ne(first, keep.goal)
	assert_false(keep.blocked(start, first), "the first leg is clear")
	assert_gt(keep.distance_left(start), start.distance_to(keep.goal), "the way round is longer than the straight line")


func test_every_start_within_the_bays_reach_arrives_without_touching_the_station() -> void:
	var boxes: Array[AABB] = _game_boxes()
	var keep: DockKeepOut = _game()
	var flown: int = 0
	var failed := PackedStringArray()
	for x: int in range(-1800, 1801, 450):
		for y: int in range(-1800, 1801, 450):
			for z: int in range(-1900, 1901, 380):
				var start: Vector3 = MOUTH + Vector3(float(x), float(y), float(z))
				if start.distance_to(MOUTH) > 2000.0 or _in_solid(start, boxes):
					continue
				flown += 1
				if _fly(keep, start, boxes) < 0:
					failed.append(str(start))
	assert_gt(flown, 250, "a grid of starts through the 2 km sphere")
	assert_eq(failed.size(), 0, "starts that hit the station or never arrived: %s" % ", ".join(failed.slice(0, 6)))


func test_a_ship_inside_a_margin_is_sent_out_of_it_first() -> void:
	var keep: DockKeepOut = _game()
	var hugging := Vector3(1205.0, 0.0, -5000.0)  # 20 m off the drum's box, inside its 35 m margin
	assert_gte(keep.inside(hugging), 0)
	var out: Vector3 = keep.next_target(hugging)
	assert_gt(out.x, hugging.x, "straight out through the nearest face")
	assert_eq(keep.inside(out), -1)


func test_a_turning_point_reached_hands_on_to_the_next() -> void:
	var keep: DockKeepOut = _game()
	assert_gt(keep.nodes.size(), 8)
	for i: int in keep.nodes.size():
		var onward: Vector3 = keep.next_target(keep.nodes[i])
		assert_false(onward.is_equal_approx(keep.nodes[i]), "a ship standing on turning point %d is sent on" % i)


func test_the_way_from_between_the_drums_arms_leads_out_first_and_then_round() -> void:
	var boxes: Array[AABB] = _game_boxes()
	var goal: Vector3 = MOUTH + Vector3(0.0, -150.0, -2000.0)
	var keep := DockKeepOut.build(boxes, goal, 35.0, 60.0)
	for degrees: int in range(0, 360, 15):
		# Where a fighter just out of a Cobra bay is: behind the mouth, inside the ring the drum's arms sweep.
		var side: Vector2 = Vector2.from_angle(deg_to_rad(float(degrees))) * 745.0
		var start: Vector3 = MOUTH + Vector3(side.x, side.y, 1550.0)
		var way: PackedVector3Array = keep.way(start)
		assert_gt(way.size(), 2, "not straight at the goal from %d degrees" % degrees)
		assert_almost_eq(way[0].z, start.z, 1e-2, "straight out first")
		assert_gt(Vector2(way[0].x, way[0].y).length(), 1185.0, "to clear of the arms")
		assert_eq(way[way.size() - 1], goal)
		for i: int in range(1, way.size()):
			assert_false(keep.blocked(way[i - 1], way[i]), "leg %d from %d degrees is clear" % [i, degrees])
	assert_eq(keep.way(MOUTH + Vector3(0.0, -400.0, -900.0)), PackedVector3Array([goal]), "with a clear line, straight there")


func test_the_boxes_hold_the_station_s_hull_forward_of_its_vanes() -> void:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID)
	if manifest.is_empty():
		pending("the station is not generated")
		return
	var boxes: Array[AABB] = []
	for box: AABB in _game_boxes():
		boxes.append(box.grow(1.0))
	var pivot: Array = ((manifest["pieces"] as Dictionary)["drum"] as Dictionary)["pivot"]
	var outside := PackedStringArray()
	for piece: Dictionary in (manifest["collision"] as Dictionary)["pieces"]:
		for shape: Dictionary in piece["shapes"]:
			for p: Array in shape.get("points", []):
				var point := Vector3(float(p[0]), float(p[1]), float(p[2]))
				if piece["name"] == "drum":
					# The drum turns: its points sweep a ring about the axis, held when the drum's square box takes its radius.
					point = Vector3(Vector2(point.x, point.y).length(), 0.0, point.z + float(pivot[2]))
					if not boxes[0].has_point(point):
						outside.append("%s %s" % [shape["name"], point])
				elif point.z < -1100.0 and not _in_solid(point, boxes):
					outside.append("%s %s" % [shape["name"], point])
	assert_eq(outside.size(), 0, "hull points outside every keep-out box: %s" % ", ".join(outside.slice(0, 6)))


func test_boxes_from_data_skip_what_is_not_a_box() -> void:
	var boxes: Array[AABB] = DockKeepOut.boxes_from([{"min": [0, 0, 0], "max": [10, 20, 30]}, {"min": [1, 2]}, "nonsense",
			{"min": [5, 5, 5], "max": [-5, -5, -5]}])
	assert_eq(boxes.size(), 2)
	assert_eq(boxes[0].size, Vector3(10.0, 20.0, 30.0))
	assert_eq(boxes[1].size, Vector3(10.0, 10.0, 10.0), "min and max the wrong way round still make a box")
	assert_eq(DockKeepOut.boxes_from(null).size(), 0)


func test_with_no_boxes_every_line_is_clear() -> void:
	var keep := DockKeepOut.build([] as Array[AABB], Vector3(0.0, 0.0, -100.0), 35.0, 60.0)
	assert_eq(keep.next_target(Vector3(500.0, 0.0, 0.0)), keep.goal)


func test_a_ship_among_a_boxs_parts_flies_straight_out_past_the_box_beside_it() -> void:
	var boxes: Array[AABB] = [AABB(Vector3(-1000, -1000, -5000), Vector3(2000, 2000, 6000)), AABB(Vector3(-500, 300, -5000), Vector3(1000, 1200, 6000))]
	var ways := DockKeepOut.build(boxes, Vector3(0, 0, 3000), 35.0, 60.0)
	var open := Vector3(700, -100, -3000)
	var to: Vector3 = ways.way_clear(open, Vector3(60, -40, 0))
	assert_eq(ways.inside(to), -1)
	assert_almost_eq((to - open).normalized().dot(Vector3(60, -40, 0).normalized()), 1.0, 0.001, "one just let go keeps its course")
	assert_gt(ways.way_clear(open, Vector3(-60, 0, 0)).x, 1000.0, "never inward")
	to = ways.way_clear(Vector3(560, 700, -3000), Vector3.ZERO)
	assert_eq(ways.inside(to), -1)
	assert_false(ways.blocked(to, to + Vector3(500, 0, 0)), "out to the open side, not through the box above")
	assert_eq(ways.way_clear(Vector3(3000, 0, 0), Vector3.ONE), Vector3(3000, 0, 0), "one in the open is clear already")
