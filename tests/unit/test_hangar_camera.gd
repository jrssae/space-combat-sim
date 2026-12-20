extends GutTest
## The front end's camera in the Cobra hall (Q182, Q183): one slow loop (the catwalk, a pan down, the floor, a pan up) that closes
## without a jump in place, speed or turn rate, never cuts or turns faster than about 8 degrees a second, stays in the hall, at
## least 3 m from the fighters, and keeps the racks out of the menu's column the whole way round.

const HALL_Z := Vector2(-106.5, 106.5)
const HALL_HALF_X: float = 16.0
const DECK_Y: float = 0.5
const CEILING_Y: float = 17.5
## The Starfury's parts about its hang point (`starfury_aurora`): its body and the two halves of each of its four arms, each the
## bounds of the vertices in it, so the X they make leaves its bounding box's corners empty; and how near the camera may come.
const FURY_PARTS: Array[AABB] = [
	AABB(Vector3(-2, -1.86, -4.41), Vector3(4.00, 3.48, 5.56)),
	AABB(Vector3(2.5, 0.78, -2.01), Vector3(2.50, 2.38, 6.24)),
	AABB(Vector3(5, 1.21, -2.05), Vector3(2.70, 2.63, 7.48)),
	AABB(Vector3(2.5, -2.97, -2.04), Vector3(2.50, 2.13, 6.27)),
	AABB(Vector3(5, -3.64, -2.05), Vector3(2.70, 2.63, 7.48)),
	AABB(Vector3(-5, 0.78, -2.01), Vector3(2.50, 2.38, 6.24)),
	AABB(Vector3(-7.7, 1.21, -2.05), Vector3(2.70, 2.63, 7.48)),
	AABB(Vector3(-5, -2.97, -2.04), Vector3(2.50, 2.13, 6.27)),
	AABB(Vector3(-7.7, -3.64, -2.05), Vector3(2.70, 2.63, 7.48)),
]
const CLEARANCE_M: float = 3.0
## The menu's column: the left share of the window its panel and notice take (1920 px wide: the panel ends at 568 px).
const MENU_COLUMN: float = 0.3
## The front end camera's field of view (vertical, deg) and the window's aspect.
const FOV_DEG: float = 75.0
const ASPECT: float = 16.0 / 9.0
const STEP_S: float = 0.05
## The step the seam is measured with: short, so the loop's own acceleration does not count.
const SEAM_STEP_S: float = 0.01
const MAX_SPEED: float = 1.5
const MAX_TURN_DEG: float = 8.0


func _camera() -> HangarCamera:
	var hang: Array[Vector3] = []
	for k: int in 12:
		hang.append(Vector3(0.0, 7.5, -84.75 + 16.75 * k))
	hang.reverse()  # any order
	return HangarCamera.create(hang, HALL_Z)


func test_the_loop_walks_the_catwalk_pans_down_walks_the_floor_and_pans_up() -> void:
	var camera: HangarCamera = _camera()
	assert_almost_eq(camera.period(), 465.0, 15.0, "about seven and a half minutes round")
	var legs: Array = []
	for leg: int in 4:
		legs.append(camera.leg_at(camera.leg_start(leg as HangarCamera.Leg) + 0.5))
	assert_eq(legs, [HangarCamera.Leg.CATWALK, HangarCamera.Leg.PAN_DOWN, HangarCamera.Leg.FLOOR, HangarCamera.Leg.PAN_UP])
	var start: Transform3D = camera.pose(0.0)
	var down: Transform3D = camera.pose(camera.leg_start(HangarCamera.Leg.PAN_DOWN))
	var floor_start: Transform3D = camera.pose(camera.leg_start(HangarCamera.Leg.FLOOR))
	var up: Transform3D = camera.pose(camera.leg_start(HangarCamera.Leg.PAN_UP))
	var last: Vector3 = camera.hang[-1]
	assert_true(start.origin.is_equal_approx(Vector3(HangarCamera.CATWALK.x, HangarCamera.CATWALK.y,
			HALL_Z.x + HangarCamera.CATWALK_FORE_M)), "the catwalk's fore end")
	assert_gt(-start.basis.z.z, 0.9, "the catwalk walk looks aft, at the noses")
	assert_almost_eq(down.origin.y, HangarCamera.CATWALK.y, 1e-3, "the walk keeps to the catwalk")
	assert_gt(down.origin.z, last.z, "until past the last fighter")
	assert_lt(floor_start.origin.x, 0.0, "the floor walk is on the side opposite the catwalk")
	assert_almost_eq(floor_start.origin.y, HangarCamera.FLOOR.y, 1e-3, "at eye height")
	assert_lt(-floor_start.basis.z.z, -0.9, "and looks fore, past the tails")
	assert_lt(up.origin.z, -80.0, "it walks to the fore end")


func test_the_camera_holds_catwalk_height_until_past_the_last_fighter() -> void:
	var camera: HangarCamera = _camera()
	var last: Vector3 = camera.hang[-1]
	var t: float = camera.leg_start(HangarCamera.Leg.PAN_DOWN)
	while camera.leg_at(t) == HangarCamera.Leg.PAN_DOWN:
		var at: Vector3 = camera.pose(t).origin
		if at.y < HangarCamera.CATWALK.y - 0.5:
			assert_gt(at.z, last.z + HangarCamera.FURY_TAIL_M - 0.5, "it starts down only past the last fighter's tail (%.1f s: %s)" % [t, at])
			return
		t += 0.25
	fail_test("the pan down never left the catwalk")


func test_the_loop_closes_slowly_and_never_jumps() -> void:
	var camera: HangarCamera = _camera()
	var period: float = camera.period()
	assert_true(camera.pose(0.0).is_equal_approx(camera.pose(period)), "the end is the start")
	var worst_speed: float = 0.0
	var worst_turn: float = 0.0
	var worst_speed_step: float = 0.0
	var last_speed: float = _speed(camera, -STEP_S)
	var t: float = 0.0
	while t <= period:
		var speed: float = _speed(camera, t)
		worst_speed = maxf(worst_speed, speed)
		worst_turn = maxf(worst_turn, _turn_rate(camera, t))
		worst_speed_step = maxf(worst_speed_step, absf(speed - last_speed))
		last_speed = speed
		t += STEP_S
	gut.p("fastest %.2f m/s, quickest turn %.2f deg/s" % [worst_speed, worst_turn])
	assert_lt(worst_speed, MAX_SPEED, "slow: never faster than %.1f m/s" % MAX_SPEED)
	assert_lt(worst_turn, MAX_TURN_DEG, "and never turning faster than %.0f degrees a second" % MAX_TURN_DEG)
	assert_lt(worst_speed_step / STEP_S, 0.5, "the speed changes smoothly")


func test_the_seam_matches_speed_and_turn_rate() -> void:
	var camera: HangarCamera = _camera()
	var period: float = camera.period()
	var h: float = SEAM_STEP_S
	var before: Vector3 = (camera.pose(period).origin - camera.pose(period - h).origin) / h
	var after: Vector3 = (camera.pose(h).origin - camera.pose(0.0).origin) / h
	assert_lt(before.distance_to(after), 0.01, "the velocity at the end is the start's: %s, %s" % [before, after])
	assert_almost_eq(_turn_rate(camera, period - h, h), _turn_rate(camera, 0.0, h), 0.05, "and so is the turn rate")


func test_the_camera_stays_in_the_hall_and_clear_of_the_fighters() -> void:
	var camera: HangarCamera = _camera()
	var nearest: float = INF
	var t: float = 0.0
	while t < camera.period():
		var at: Vector3 = camera.pose(t).origin
		assert_true(absf(at.x) < HALL_HALF_X - 1.0 and at.y > DECK_Y + 1.0 and at.y < CEILING_Y - 2.0
				and at.z > HALL_Z.x + 1.0 and at.z < HALL_Z.y - 1.0, "inside the hall at %.1f s: %s" % [t, at])
		for hang: Vector3 in camera.hang:
			nearest = minf(nearest, _box_distance(at, hang))
		t += 0.25
	gut.p("nearest a fighter: %.2f m" % nearest)
	assert_gt(nearest, CLEARANCE_M, "never nearer a Starfury's bounds than %.1f m" % CLEARANCE_M)


func test_the_racks_stay_out_of_the_menus_column_the_whole_loop() -> void:
	var camera: HangarCamera = _camera()
	var worst: Dictionary = {}
	var t: float = 0.0
	while t < camera.period():
		var leg: HangarCamera.Leg = camera.leg_at(t)
		var left: float = _leftmost_fighter(camera.pose(t), camera.hang)
		worst[leg] = minf(float(worst.get(leg, 1.0)), left)
		if left <= MENU_COLUMN:
			fail_test("%s at %.1f s: a fighter at %.2f of the width" % [HangarCamera.LEG_NAMES[leg], t, left])
			return
		t += 0.25
	gut.p("leftmost fighter by leg (share of the width): %s" % [worst])
	assert_true(true)


static func _speed(camera: HangarCamera, t: float) -> float:
	return camera.pose(t + STEP_S).origin.distance_to(camera.pose(t).origin) / STEP_S


# How fast the view turns, deg/s: the angle the view's direction sweeps over `h` (the camera never rolls).
static func _turn_rate(camera: HangarCamera, t: float, h: float = STEP_S) -> float:
	var a: Vector3 = -camera.pose(t).basis.z
	var b: Vector3 = -camera.pose(t + h).basis.z
	return rad_to_deg(2.0 * asin(clampf(0.5 * a.distance_to(b), 0.0, 1.0))) / h


# The leftmost share of the window any fighter's parts reach, sampled on a grid through each part.
func _leftmost_fighter(pose: Transform3D, hangs: Array[Vector3]) -> float:
	var inverse: Transform3D = pose.affine_inverse()
	var half_h: float = tan(deg_to_rad(FOV_DEG) * 0.5)
	var leftmost: float = 1.0
	for hang: Vector3 in hangs:
		for part: AABB in FURY_PARTS:
			for i: int in 3:
				for j: int in 3:
					for k: int in 3:
						var p: Vector3 = inverse * (hang + part.position + part.size * Vector3(i / 2.0, j / 2.0, k / 2.0))
						if p.z > -0.3:
							continue
						var nx: float = p.x / -p.z / (half_h * ASPECT)
						var ny: float = p.y / -p.z / half_h
						if absf(nx) <= 1.0 and absf(ny) <= 1.0:
							leftmost = minf(leftmost, 0.5 + 0.5 * nx)
	return leftmost


static func _box_distance(at: Vector3, hang: Vector3) -> float:
	var nearest: float = INF
	for part: AABB in FURY_PARTS:
		var lo: Vector3 = hang + part.position
		nearest = minf(nearest, (at.clamp(lo, lo + part.size) - at).length())
	return nearest
