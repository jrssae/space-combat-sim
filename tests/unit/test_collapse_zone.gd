extends GutTest
## Who a collapsing jump point takes with it, who can still get clear, the way the ball flies in, and a hit's countdown on an opening
## (`CollapseZone`, `VortexTiming.doom`), with no scene.

const R: float = 200.0
const DEPTH: float = 400.0

var fit: VortexFit = VortexFit.new(R, DEPTH)


# A ship's pose with its middle at `at` in the point's frame, its nose down the funnel.
func _going_in(at: Vector3) -> Transform3D:
	return Transform3D(Basis.looking_at(Vector3.BACK, Vector3.UP), at)


func _capability(a: float) -> ShipCapability:
	var out := ShipCapability.new()
	out.a_main = a
	out.a_retro = a
	out.a_rcs = Vector2(a, a)
	return out


func test_a_ship_within_one_mouth_radius_is_in_it_and_one_farther_off_is_not() -> void:
	assert_true(CollapseZone.catches(fit, _going_in(Vector3(0.0, 0.0, -R + 1.0)), 5.0), "before the mouth")
	assert_false(CollapseZone.catches(fit, _going_in(Vector3(0.0, 0.0, -R - 10.0)), 5.0))
	assert_true(CollapseZone.catches(fit, _going_in(Vector3(R - 1.0, 0.0, 0.0)), 5.0), "beside its middle")
	assert_false(CollapseZone.catches(fit, _going_in(Vector3(R + 10.0, 0.0, 0.0)), 5.0))


func test_a_ship_in_the_funnel_is_in_it_however_deep() -> void:
	assert_true(CollapseZone.catches(fit, _going_in(Vector3(0.0, 0.0, 0.9 * DEPTH)), 5.0))
	assert_false(CollapseZone.catches(fit, _going_in(Vector3(0.0, 0.0, DEPTH + 50.0)), 5.0), "behind its base")


func test_a_long_ship_with_its_bow_in_the_funnel_is_in_it() -> void:
	assert_true(CollapseZone.catches(fit, _going_in(Vector3(0.0, 0.0, -700.0)), 720.0))
	assert_false(CollapseZone.catches(fit, _going_in(Vector3(0.0, 0.0, -700.0)), 480.0), "its bow short of the mouth")
	assert_false(CollapseZone.catches(fit, _going_in(Vector3(R + 80.0, 0.0, 100.0)), 720.0), "alongside the funnel")


func test_a_gates_wide_mouth_reaches_as_far_as_it_is_wide() -> void:
	var gate := VortexFit.new(750.0, 1200.0, 0.0, 1200.0)
	assert_true(CollapseZone.catches(gate, _going_in(Vector3(1150.0, 0.0, 0.0)), 5.0))
	assert_false(CollapseZone.catches(gate, _going_in(Vector3(0.0, 1150.0, 0.0)), 5.0))


func test_who_can_still_get_clear_in_the_time_left() -> void:
	var near: Transform3D = _going_in(Vector3(0.0, 0.0, -R - 60.0))
	assert_true(CollapseZone.can_get_clear(fit, near, Vector3.ZERO, 5.0, _capability(0.0), 2.0), "at rest outside")
	assert_false(CollapseZone.can_get_clear(fit, near, Vector3(0.0, 0.0, 100.0), 5.0, _capability(10.0), 2.0), "too fast to stop")
	assert_true(CollapseZone.can_get_clear(fit, near, Vector3(0.0, 0.0, 100.0), 5.0, _capability(90.0), 2.0), "strong enough brakes")
	assert_false(CollapseZone.can_get_clear(fit, _going_in(Vector3(0.0, 0.0, -50.0)), Vector3.ZERO, 5.0, _capability(5.0), 2.0))
	assert_true(CollapseZone.can_get_clear(fit, near, Vector3(0.0, 0.0, -100.0), 5.0, null, 2.0), "already on its way out")


func test_debris_is_thrown_outward_from_the_mouth() -> void:
	for at: Vector3 in [Vector3(0.0, 0.0, 0.8 * DEPTH), Vector3(0.5 * R, 0.0, 0.0), Vector3(-0.3 * R, 0.4 * R, -0.5 * R), Vector3(0.0, 0.0, DEPTH)]:
		var way: Vector3 = CollapseZone.outward(fit, at)
		assert_almost_eq(way.length(), 1.0, 1.0e-4)
		assert_lt(way.z, -0.5, "out of the mouth, from %s" % at)
	assert_gt(CollapseZone.outward(fit, Vector3(0.5 * R, 0.0, 0.0)).x, 0.05, "and apart")


func test_the_balls_way_in_ends_in_the_mouth_coming_from_outside() -> void:
	for from: Vector3 in [Vector3(0.0, 0.0, -9000.0), Vector3(6000.0, 500.0, -3000.0), Vector3(-2000.0, 0.0, 7000.0), Vector3(0.0, 0.0, 5000.0)]:
		var path := BallPath.new(fit, from)
		assert_almost_eq(path.at(0.0).distance_to(from), 0.0, 0.01)
		var end: Vector3 = path.at(1.0)
		assert_almost_eq(end.z, 0.0, 0.01, "at the mouth's plane")
		assert_true(fit.contains(Vector2(end.x, end.y), 0.8), "inside the rim")
		assert_gt(Vector2(end.x, end.y).length(), 0.3 * R, "clear of the ship on the axis")
		assert_lt(path.at(0.97).z, 0.0, "it comes in from the front, from %s" % from)
		assert_gte(path.length_m(), from.distance_to(end) - 0.1)
		assert_lt(path.length_m(), 1.6 * from.distance_to(end) + 4.0 * R)
		assert_gt(path.sunk(1.0).z, 0.7 * DEPTH, "then down to the throat")


func test_a_hit_counts_an_opening_down_and_a_new_one_starts_clean() -> void:
	var timing := VortexTiming.for_point(20.0)
	assert_false(timing.is_doomed())
	timing.doom(6.0, 2.0)
	assert_true(timing.is_doomed())
	assert_almost_eq(timing.doomed_at_s, 8.0, 1.0e-6)
	timing.doom(7.0, 2.0)
	assert_almost_eq(timing.doomed_at_s, 8.0, 1.0e-6, "a second hit changes nothing")
	timing.collapse_now(8.0)
	assert_false(timing.is_doomed(), "it has collapsed")
	timing.reset(4.0)
	assert_false(timing.is_doomed())


func test_an_opening_that_was_hit_has_only_its_countdown_left() -> void:
	var vortex: JumpVortex = autofree(JumpVortex.create({}, true, false))
	add_child(vortex)
	vortex.open_at(Transform3D.IDENTITY, fit, JumpVortex.Direction.DEPARTURE, 30.0)
	vortex.advance(5.0)
	assert_eq(vortex.left_s(), INF)
	vortex.timing.doom(vortex.age_s, 2.0)
	assert_almost_eq(vortex.left_s(), 2.0, 1.0e-3)
	assert_almost_eq(JumpRun.left_s(vortex), 2.0, 1.0e-3, "whoever holds it")


func test_the_settled_numbers() -> void:
	var rules: Dictionary = CapitalData.table("jump_collapser")
	assert_eq(float(rules["range_m"]), 9000.0)
	assert_eq(float(rules["fuse_s"]), 2.0)
	assert_eq(float(rules["gate_out_s"]), 30.0)
	for hull: String in ["shadow_battlecrab", "shadow_battlecrab_1500", "shadow_battlecrab_2000"]:
		assert_has(rules["hulls"], hull)
		var ship: CapitalShip = autofree(CapitalShip.create(StringName(hull), &"shadows", hull, Vector3.ZERO))
		assert_not_null(ship)
		assert_ne(JumpCollapser.muzzle_of(ship), Vector3.ZERO, "%s has the ball's place on its crown" % hull)
