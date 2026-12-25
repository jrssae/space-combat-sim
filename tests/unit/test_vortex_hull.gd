extends GutTest
## The largest size at which a long hull stands whole inside a jump vortex's funnel (`VortexHull` in `VortexShape`).

const HALF_M: float = 500.0


# A slab 1 km long with a cross of fins 200 m high at its stern, for a round mouth.
func _hull() -> VortexHull:
	var body := PackedVector3Array([Vector3(40, 40, -HALF_M), Vector3(-40, -40, -HALF_M), Vector3(40, -40, HALF_M), Vector3(-40, 40, HALF_M)])
	var fins := PackedVector3Array([Vector3(0, 200, 400), Vector3(0, -200, 400), Vector3(0, 200, HALF_M), Vector3(0, -200, HALF_M)])
	return VortexHull.of_parts([body, fins] as Array[PackedVector3Array], 1.0)


func _fit() -> VortexFit:
	return VortexFit.for_ship(200.0, 2.0 * HALF_M)


func test_the_outline_is_as_wide_as_the_parts_at_each_place() -> void:
	var hull: VortexHull = _hull()
	assert_eq([hull.along[0], hull.along[-1]], [-HALF_M, HALF_M])
	assert_almost_eq(hull.reach[0], sqrt(2.0) * 40.0, 0.01)
	assert_almost_eq(hull.reach[-1], 200.0, 0.01, "the fins")
	assert_almost_eq(hull.reach[12], sqrt(2.0) * 40.0, 0.01, "not amidships")


func test_astern_the_funnel_is_narrower_so_it_shrinks_more_than_by_its_middle() -> void:
	var hull: VortexHull = _hull()
	var fit: VortexFit = _fit()
	var open := VortexShape.whole(fit)
	var last: float = 0.0
	for depth_m: float in [1000.0, 900.0, 700.0, 500.0, 300.0, 100.0, 0.0, -100.0, -300.0]:
		var by_middle: float = VortexTransit.scale_at(fit, depth_m, 210.0)
		var fits: float = hull.largest(open, Vector3(0.0, 0.0, depth_m), 1.0, 1.0, by_middle)
		assert_lte(fits, by_middle)
		assert_gte(fits, last, "%.0f m deep: it only grows on its way out" % depth_m)
		if depth_m < open.depth_m:  # on the base itself it has shrunk to nothing
			assert_true(hull.is_inside(open, depth_m, 0.0, 1.0, fits), "%.0f m deep" % depth_m)
		last = fits
	assert_lt(hull.largest(open, Vector3(0.0, 0.0, 1000.0), 1.0, 1.0, 1.0), 0.02, "on the base there is no room for it")
	assert_eq(last, 1.0, "out in front it is whole")


func test_bow_first_it_goes_deeper_than_stern_first() -> void:
	var hull: VortexHull = _hull()
	var open := VortexShape.whole(_fit())
	var in_m: float = hull.deepest_m(open, VortexTransit.RING_SHARE, -1.0)
	assert_gt(in_m, hull.deepest_m(open, VortexTransit.RING_SHARE, 1.0))
	assert_lte(in_m + VortexTransit.RING_SHARE * HALF_M, open.depth_m, "its bow is not through the base")


func test_while_the_funnel_unfolds_nothing_stands_behind_its_base() -> void:
	var hull: VortexHull = _hull()
	var fit: VortexFit = _fit()
	var timing := VortexTiming.new()
	var early := VortexShape.new(fit, timing, VortexTransit.emerge_age_s(0.0), VortexBurst.new(), 0.3, 0.4)
	assert_lt(early.depth_m, 0.7 * fit.depth_m)
	assert_lt(hull.largest(early, Vector3(0.0, 0.0, 0.8 * fit.depth_m), 1.0, 1.0, 1.0), 0.02)
	assert_eq(early.wall_m(1.0), 0.0, "past its rim nothing stands behind the mouth's plane")
	assert_eq(VortexShape.whole(fit).wall_m(0.0), fit.depth_m)


func test_across_a_wide_mouth_a_meter_counts_for_less() -> void:
	var wings := PackedVector3Array([Vector3(300, 0, -10), Vector3(-300, 0, -10), Vector3(300, 0, 10), Vector3(-300, 0, 10)])
	assert_almost_eq(VortexHull.of_parts([wings] as Array[PackedVector3Array], 1.5).reach[12], 200.0, 0.01)


func test_beside_the_axis_it_shrinks_as_it_goes_in_and_closes_on_the_axis() -> void:
	var hull: VortexHull = _hull()
	var open := VortexShape.whole(_fit())
	var lane_m: float = 0.5 * open.radius_m
	var last: float = 1.0
	for depth_m: float in range(-500, 1000, 50):
		var fits: float = hull.largest_closing(open, depth_m, lane_m, -1.0, 1.0)
		assert_lte(fits, last, "%.0f m deep: it only shrinks" % depth_m)
		assert_lt(last - fits, 0.25, "%.0f m deep: never at one stroke" % depth_m)
		if depth_m < 0.8 * open.depth_m:
			assert_gt(fits, 0.0, "%.0f m deep: there is room for it" % depth_m)
			assert_true(hull.is_inside(open, depth_m, lane_m * fits, -1.0, fits))
		last = fits
