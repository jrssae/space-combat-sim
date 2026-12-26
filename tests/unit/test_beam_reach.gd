extends GutTest
## What a beam reaches (`BeamReach`): a point within its length, or the skin of a big hull on the way to one that is not.


func _hull(half: Vector3) -> Node3D:
	var body := Node3D.new()
	add_child_autofree(body)
	var hull := Damageable.new()
	body.add_child(hull)
	var box := BoxShape3D.new()
	box.size = half * 2.0
	hull.setup([{"name": "hull", "transform": Transform3D.IDENTITY, "shape": box}] as Array[Dictionary], 100.0, &"raiders")
	return body


func test_a_big_ships_skin_is_reached_before_its_middle() -> void:
	var ship: Node3D = _hull(Vector3(100.0, 100.0, 1000.0))
	for row: Array in [[1500.0, 1500.0, true], [2400.0, 1500.0, true], [2600.0, 1500.0, false]]:
		assert_eq(BeamReach.strikes(Vector3.ZERO, Vector3(0.0, 0.0, -row[0]), row[1], ship, Vector3(0.0, 0.0, -row[0])), row[2], "bow on, %s" % [row])
	ship.basis = Basis(Vector3.UP, PI * 0.5)
	assert_false(BeamReach.strikes(Vector3.ZERO, Vector3(0.0, 0.0, -2400.0), 1500.0, ship, Vector3(0.0, 0.0, -2400.0)), "broadside its skin is 2.3 km off")


func test_a_part_picked_on_the_far_side_is_reached_through_the_near_one() -> void:
	var ship: Node3D = _hull(Vector3(100.0, 100.0, 1000.0))
	var origin := Vector3(0.0, 0.0, -2000.0)
	assert_true(BeamReach.strikes(Vector3.ZERO, origin + Vector3(0.0, 0.0, -950.0), 1500.0, ship, origin))
	assert_false(BeamReach.strikes(Vector3.ZERO, origin + Vector3(0.0, 0.0, -950.0), 900.0, ship, origin))


func test_without_a_hull_the_point_alone_counts() -> void:
	assert_true(BeamReach.strikes(Vector3.ZERO, Vector3(0.0, 0.0, -1500.0), 1500.0, null, Vector3.ZERO))
	assert_false(BeamReach.strikes(Vector3.ZERO, Vector3(0.0, 0.0, -1501.0), 1500.0, null, Vector3.ZERO))
