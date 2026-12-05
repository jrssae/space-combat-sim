extends GutTest
## `UlpCompare` (M9-T04): the live comparisons' tolerance counts the representable values between two results.


func test_equal_values_are_zero_apart_and_signed_zeros_too() -> void:
	assert_eq(UlpCompare.distance64(1.5, 1.5), 0)
	assert_eq(UlpCompare.distance64(0.0, -0.0), 0)
	assert_eq(UlpCompare.distance32(-0.0, 0.0), 0)
	assert_eq(UlpCompare.distance64(NAN, NAN), 0, "a NaN matches a NaN, as the bytes did")


func test_neighbours_are_one_apart_in_their_own_width() -> void:
	var one_up: float = 1.0 + pow(2.0, -52.0)
	assert_eq(UlpCompare.distance64(1.0, one_up), 1)
	assert_eq(UlpCompare.distance64(-1.0, -one_up), 1)
	assert_eq(UlpCompare.distance32(1.0, 1.0 + pow(2.0, -23.0)), 1)
	assert_eq(UlpCompare.distance32(1.0, one_up), 0, "below a 32-bit ULP, a vector component cannot tell")


func test_a_sign_change_counts_both_sides_of_zero() -> void:
	var bits := PackedByteArray()
	bits.resize(8)
	bits.encode_s64(0, 1)
	var tiny: float = bits.decode_double(0)  # the smallest subnormal
	assert_eq(UlpCompare.distance64(tiny, -tiny), 2)
	assert_eq(UlpCompare.distance64(INF, -INF), UlpCompare.FAR, "past the integer range, the distance saturates")
	assert_gt(UlpCompare.distance64(1.0, -1.0), 1000000)


func test_vectors_and_arrays_take_the_worst_element() -> void:
	var v := Vector3(1.0, 2.0, 3.0)
	var w := Vector3(1.0, 2.0 + pow(2.0, -22.0) * 2.0, 3.0)
	assert_eq(UlpCompare.distance(v, w), 2)
	assert_eq(UlpCompare.distance(PackedFloat64Array([1.0, 2.0]), PackedFloat64Array([1.0, 2.0 + pow(2.0, -51.0)])), 1)
	assert_eq(UlpCompare.distance([1.0, Vector2(1.0, 1.0)], [1.0, Vector2(1.0, 1.0)]), 0)
	assert_true(UlpCompare.within(v, w, 2))
	assert_false(UlpCompare.within(v, w, 1))


func test_mismatched_shapes_and_other_types_are_far() -> void:
	assert_eq(UlpCompare.distance(1.0, Vector3.ZERO), UlpCompare.FAR)
	assert_eq(UlpCompare.distance(PackedFloat64Array([1.0]), PackedFloat64Array([1.0, 2.0])), UlpCompare.FAR)
	assert_eq(UlpCompare.distance(1.0, NAN), UlpCompare.FAR)
	assert_eq(UlpCompare.distance("a", "a"), 0)
	assert_eq(UlpCompare.distance(true, false), UlpCompare.FAR)


func test_a_scale_counts_small_values_in_the_scales_ulp() -> void:
	assert_eq(UlpCompare.ulp64(1.0), pow(2.0, -52.0))
	assert_eq(UlpCompare.ulp32(1.0), pow(2.0, -23.0))
	var small: float = pow(2.0, -20.0)
	var off: float = small + pow(2.0, -52.0) * 3.0
	assert_gt(UlpCompare.distance64(small, off), 1000, "in its own ULP a small value's error looks large")
	assert_eq(UlpCompare.distance64(small, off, 1.0), 3, "in the scale's ULP it is the operands' error")
	assert_eq(UlpCompare.distance64(2.0, 2.0 + pow(2.0, -51.0), 1.0), 1, "at or past the scale, its own ULP")
	var v := Vector3(pow(2.0, -10.0), 1.0, 0.0)
	var w := Vector3(pow(2.0, -10.0) + pow(2.0, -23.0), 1.0, 0.0)
	assert_eq(UlpCompare.distance(v, w, 1.0), 1, "a unit vector's small component counts in the ULP of 1")
