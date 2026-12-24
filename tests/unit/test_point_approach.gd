extends GutTest
## How ships get into line with a jump point's mouth: a capital steering for a friendly ship's point, round that ship's hull
## (`CapitalWithdraw.steer`), and a fighter's route in (`CarrierJumps.departure_route`).

const HALF_M: float = 560.0
const REACH_M: float = 310.0
const MOUTH_M: float = 620.0
const CLEAR_M: float = 720.0
## The opener's hull before the mouth: its stern and its bow.
const OPENER: Vector2 = Vector2(-3140.0, -1430.0)
const NONE: Vector2 = Vector2.INF


func _steer(at: Vector3, opener_z: Vector2 = NONE) -> Vector3:
	return CapitalWithdraw.steer(at, HALF_M, REACH_M, MOUTH_M, opener_z, CLEAR_M)


# Flies from `at` as steered until it is through the mouth's plane. Returns its distance off the axis there, INF when it never is;
# `nearest` gets the least distance off the axis beside the opener's hull.
func _fly(at: Vector3, opener_z: Vector2, nearest: Array[float]) -> float:
	for step: int in 2000:
		var next: Vector3 = at + (_steer(at, opener_z) - at).limit_length(20.0)
		if at.z < 0.0 and next.z >= 0.0 and Vector2(next.x, next.y).length() < MOUTH_M:
			return Vector2(next.x, next.y).length()
		at = next
		if at.z > opener_z.x and at.z < opener_z.y:
			nearest[0] = minf(nearest[0], Vector2(at.x, at.y).length())
	return INF


func test_in_line_it_flies_down_the_axis() -> void:
	var to: Vector3 = _steer(Vector3(100.0, 0.0, -3000.0))
	assert_eq(Vector2(to.x, to.y), Vector2.ZERO)
	assert_gt(to.z, -3000.0, "ahead of it")


func test_from_anywhere_its_hull_goes_in_clear_of_the_rim() -> void:
	for start: Vector3 in [Vector3(0.0, -1200.0, -2600.0), Vector3(3000.0, 500.0, -4000.0), Vector3(0.0, 0.0, -3000.0),
			Vector3(900.0, 0.0, 100.0), Vector3(200.0, 0.0, 1500.0)]:
		var off: float = _fly(start, NONE, [INF] as Array[float])
		assert_lt(off + REACH_M, MOUTH_M, "from %s it crosses %.0f m off the axis" % [start, off])


func test_it_goes_round_the_opener_in_its_way() -> void:
	for start: Vector3 in [Vector3(0.0, 0.0, -6000.0), Vector3(0.0, -1200.0, -2300.0), Vector3(400.0, 300.0, -4500.0)]:
		var nearest: Array[float] = [INF]
		var off: float = _fly(start, OPENER, nearest)
		assert_gte(nearest[0], CLEAR_M - 1.0, "from %s it keeps clear of the opener's hull" % start)
		assert_lt(off + REACH_M, MOUTH_M, "from %s it crosses %.0f m off the axis" % [start, off])


func test_a_fighter_beside_the_way_in_lines_up_near_the_mouth() -> void:
	var world := WorldFrame.new()
	add_child_autofree(world)
	var pool := JumpPointPool.new()
	pool.world = world
	world.add_child(pool)
	pool.prepare(1)
	var point: JumpVortex = pool.open_with(Transform3D.IDENTITY, VortexFit.for_ship(1000.0), JumpVortex.Direction.DEPARTURE)
	var first_z: Callable = func(from: Vector3) -> float:
		var route: Route = CarrierJumps.departure_route(point, world, 100.0, Vector2(200.0, 0.0), from)
		return (point.true_frame().affine_inverse() * world.universe_to_local(route.waypoints[0].position)).z
	assert_almost_eq(first_z.call(Vector3(100.0, 0.0, -900.0)), 0.0, 0.1, "before the mouth already: straight in")
	assert_almost_eq(first_z.call(Vector3(1700.0, 0.0, -900.0)), -900.0, 0.1, "beside it: as far out as it has to come across")
	assert_almost_eq(first_z.call(Vector3(9000.0, 0.0, -900.0)), -2000.0, 0.1, "far out: two radii at most")
	assert_almost_eq(first_z.call(Vector3(200.0, 0.0, 500.0)), -2000.0, 0.1, "behind the mouth: round to the front")
	pool.stop_all()
