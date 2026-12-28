extends GutTest
## The numbers behind the player's own jump point (`OwnJumpPoint`) and its camera takes (`OwnJumpShots`), without a game around them.


func test_only_a_ship_on_its_way_through_the_mouth_crosses_it() -> void:
	var fit: VortexFit = VortexFit.for_ship(400.0, 1700.0)
	assert_almost_eq(OwnJumpCourse.crossing_s(Vector3(0.0, 0.0, -1000.0), Vector3(0.0, 0.0, 100.0), fit), 10.0, 0.001)
	assert_almost_eq(OwnJumpCourse.crossing_s(Vector3(900.0, 0.0, -1000.0), Vector3(-90.0, 0.0, 100.0), fit), 10.0, 0.001, "drifting onto it")
	for case: Array in [[Vector3(0.0, 0.0, -1000.0), Vector3(90.0, 0.0, 100.0), "past the rim"], [Vector3(0.0, 0.0, -1000.0), Vector3.ZERO, "at rest"],
			[Vector3(0.0, 0.0, -1000.0), Vector3(0.0, 0.0, -50.0), "leaving"], [Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, 50.0), "behind it"]]:
		assert_eq(OwnJumpCourse.crossing_s(case[0], case[1], fit), INF, case[2])


func test_the_hold_range_leaves_room_to_drift_and_the_warning_comes_in_time() -> void:
	for half_m: float in [60.0, 160.0, 857.0]:
		var mouth_m: float = half_m + 1000.0
		var range_m: float = OwnJumpCourse.hold_range_m(4.0 * half_m, half_m, mouth_m)
		var room_m: float = range_m - mouth_m
		assert_gte(room_m, OwnJumpPoint.ROOM_M - 0.001)
		assert_false(OwnJumpPoint.near_edge(room_m, room_m, 0.0), "none as it opens")
		assert_true(OwnJumpPoint.near_edge(0.3 * room_m, room_m, 0.0))
		assert_true(OwnJumpPoint.near_edge(0.9 * room_m, room_m, 200.0), "fast on its way out")
	assert_eq(OwnJumpCourse.hold_range_m(9000.0, 100.0, 1100.0), 9000.0, "a hull's own longer range stands")


func test_the_takes_keep_the_length_and_the_angle_rules_and_stay_off_the_hull() -> void:
	for hull: Array in [[&"ea_omega", 500.0, 1714.0], [&"centauri_vorchan_ii", 200.0, 300.0]]:
		for takes: Array[Array] in [OwnJumpShots.WAY_IN, OwnJumpShots.WAY_OUT]:
			var shot: CinematicShot = OwnJumpShots.shot(&"t", takes, hull[1], hull[2])
			assert_true(shot.keeps_length_rule() and shot.loop)
			var before: CinematicShot.Pose = null
			for k: int in shot.take_count() + 1:
				var t: float = (float(k % shot.take_count()) + 0.01) * OwnJumpShots.TAKE_S
				var pose: CinematicShot.Pose = shot.pose_at(t, func(_a: String) -> Variant: return Transform3D.IDENTITY,
						func(_o: PackedFloat64Array) -> Vector3: return Vector3.ZERO)
				assert_gt(Vector2(pose.transform.origin.x, pose.transform.origin.y).length(), 0.6 * float(hull[1]), "%s: beside the way of the ship" % hull[0])
				if before != null:
					var turned: float = rad_to_deg((pose.look_at - pose.transform.origin).angle_to(before.look_at - before.transform.origin))
					assert_gt(turned, 30.0, "%s: a clearly new angle at take %d" % [hull[0], k])
				before = pose


func test_the_funnel_thins_for_a_camera_that_looks_through_it_and_never_goes() -> void:
	assert_eq(VortexVeil.share(Vector3(0.0, 400.0, 900.0), 620.0), 1.0)
	assert_eq(VortexVeil.share(Vector3(0.0, 400.0, -100.0), 620.0), 0.0, "out in front of the mouth")
	assert_eq(VortexVeil.share(Vector3(3000.0, 0.0, 900.0), 620.0), 0.0, "seen from the side it hides nothing")
	assert_between(VortexVeil.share(Vector3.ZERO, 620.0), 0.4, 0.6, "no jump as the camera comes out")
	assert_between(JumpPassageRules.BEHIND_ALPHA, 0.15, 0.6, "still plain to see")
	assert_gt(JumpPassageRules.RIM_ALPHA, JumpPassageRules.BEHIND_ALPHA)
