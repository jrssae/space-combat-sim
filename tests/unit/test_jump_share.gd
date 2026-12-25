extends GutTest
## A ship's way to its lane across a jump point's mouth (`JumpShare`), flown by the numbers.


# Flies `off_m` to the side from `mps` at the speeds `aside_mps` allows, `far` m/s2 beyond `near_m` and `near` within; `[s, m past it]`.
func _fly(off_m: float, mps: float, far: float, near: float, near_m: float) -> Array:
	var left: float = off_m
	var v: float = mps
	var s: float = 0.0
	while left > 1.0 and s < 300.0:
		var a: float = far if left > near_m else near
		v = minf(v + a * 0.01, JumpShare.aside_mps(left, far, near, near_m))
		left -= v * 0.01
		s += 0.01
	return [s, -left]


func test_the_time_to_a_lane_is_what_flying_there_takes(p: Array = use_parameters([[800.0, 0.0], [800.0, 20.0], [300.0, 0.0], [2400.0, -15.0], [5000.0, 30.0]])) -> void:
	var takes: float = JumpShare.aside_s(p[0], p[1], 3.0, 2.0, 360.0)
	var flown: Array = _fly(p[0], p[1], 3.0, 2.0, 360.0)
	assert_almost_eq(float(flown[0]), takes, 0.1 * takes, "%s m from %s m/s" % p)
	assert_lt(float(flown[1]), 5.0, "and it does not fly past")


func test_a_ship_on_its_lane_needs_no_time() -> void:
	assert_almost_eq(JumpShare.aside_s(0.0, 0.0, 3.0, 2.0, 360.0), 0.0, 1e-3)
	assert_almost_eq(JumpShare.aside_mps(0.0, 3.0, 2.0, 360.0), 0.0, 1e-3)
