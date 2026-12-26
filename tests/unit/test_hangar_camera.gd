extends GutTest
## The front end's camera in the Cobra hall (Q182, Q183): one slow loop (the catwalk, a pan down, the floor, a pan up) that closes
## without a jump in place, speed or turn rate, never cuts or turns faster than about 8 degrees a second, stays in the hall, at
## least 3 m from the fighters and on the metal beside the bay doors, always has a Starfury in the frame, and never has the nearest
## one behind the menu's column, in a small window or a full HD one.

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
const FURY_TAIL_M: float = 5.42
const CLEARANCE_M: float = 3.0
## The bay doors under every other fighter, caution stripes included: half their width and half their length.
const DOOR_HALF := Vector2(11.8, 12.06)
## The wall's canisters and consoles begin this far from the hall's middle.
const WALL_CLUTTER_X: float = 13.9
## A fighter this near counts as one in the frame, with at least this share of it clear of the menu's column; less where the camera
## goes close under the last one's nose, which fills more than the frame.
const NEAR_M: float = 30.0
const SHARE_IN_FRAME: float = 0.6
const SHARE_CLOSE_UNDER: float = 0.35
const WINDOW_WIDTHS: Array[float] = [1920.0, 1280.0]
## The menu's column: its panel ends this far from the window's left edge, px, whatever the window's size.
const MENU_END_PX: float = 568.0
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
	assert_almost_eq(camera.period(), 425.0, 15.0, "about seven minutes round")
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
	assert_gt(-start.basis.z.z, 0.8, "the catwalk walk looks aft, at the noses")
	assert_almost_eq(down.origin.y, HangarCamera.CATWALK.y, 1e-3, "the walk keeps to the catwalk")
	assert_gt(down.origin.z, last.z, "until past the last fighter")
	assert_lt(floor_start.origin.x, 0.0, "the floor walk is on the side opposite the catwalk")
	assert_almost_eq(floor_start.origin.y - DECK_Y, 1.8, 0.05, "six feet up")
	assert_lt(-floor_start.basis.z.z, -0.8, "and looks fore, at the tails")
	assert_lt(up.origin.z, -80.0, "it walks to the fore end")


func test_the_camera_holds_catwalk_height_until_past_the_last_fighter() -> void:
	var camera: HangarCamera = _camera()
	var last: Vector3 = camera.hang[-1]
	var t: float = camera.leg_start(HangarCamera.Leg.PAN_DOWN)
	while camera.leg_at(t) == HangarCamera.Leg.PAN_DOWN:
		var at: Vector3 = camera.pose(t).origin
		if at.y < HangarCamera.CATWALK.y - 0.5:
			assert_gt(at.z, last.z + FURY_TAIL_M - 0.5, "it starts down only past the last fighter's tail (%.1f s: %s)" % [t, at])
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


func test_the_walk_back_keeps_to_the_metal_between_the_bay_doors_and_the_wall() -> void:
	var camera: HangarCamera = _camera()
	var t: float = camera.leg_start(HangarCamera.Leg.PAN_DOWN)
	while t < camera.period():
		var at: Vector3 = camera.pose(t).origin
		if camera.leg_at(t) == HangarCamera.Leg.FLOOR:
			assert_almost_eq(at.y - DECK_Y, 1.8, 0.05, "six feet above the floor at %.1f s" % t)
			assert_between(at.x, -WALL_CLUTTER_X + 0.5, -DOOR_HALF.x - 0.5, "between the stripes and the wall at %.1f s" % t)
		if at.y < 6.0:  # off the catwalk
			for k: int in range(0, camera.hang.size(), 2):
				var over: bool = absf(at.x) < DOOR_HALF.x and absf(at.z - camera.hang[k].z) < DOOR_HALF.y
				assert_false(over, "never over a door or its stripes (%.1f s: %s)" % [t, at])
		t += 0.25


func test_the_walks_look_in_at_the_row() -> void:
	var camera: HangarCamera = _camera()
	for leg: HangarCamera.Leg in [HangarCamera.Leg.CATWALK, HangarCamera.Leg.FLOOR]:
		var pose: Transform3D = camera.pose(camera.leg_start(leg) + 60.0)
		var look: Vector3 = -pose.basis.z
		assert_lt(look.x * signf(pose.origin.x), -0.45, "%s: well in from the wall it walks along" % HangarCamera.LEG_NAMES[leg])


func test_a_starfury_near_by_is_always_in_the_frame() -> void:
	var camera: HangarCamera = _camera()
	for width: float in WINDOW_WIDTHS:
		var worst: Dictionary = {}
		var t: float = 0.0
		while t < camera.period():
			var leg: String = HangarCamera.LEG_NAMES[camera.leg_at(t)]
			var share: float = 0.0
			for hang: Vector3 in camera.hang:
				if hang.distance_to(camera.pose(t).origin) < NEAR_M:
					share = maxf(share, _in_frame(camera.pose(t), hang, MENU_END_PX / width).x)
			worst[leg] = minf(float(worst.get(leg, 1.0)), share)
			t += 0.5
		gut.p("%d px wide, the least of a near fighter in the frame's clear part, by leg: %s" % [width, worst])
		for leg: String in worst:
			var least: float = SHARE_CLOSE_UNDER if leg == "pan down" else SHARE_IN_FRAME
			assert_gt(float(worst[leg]), least, "%s, %d px: a Starfury clear of the menu" % [leg, width])


func test_the_nearest_starfury_is_never_behind_the_menu() -> void:
	var camera: HangarCamera = _camera()
	for width: float in WINDOW_WIDTHS:
		var behind_s: float = 0.0
		var where: PackedStringArray = []
		var t: float = 0.0
		while t < camera.period():
			var pose: Transform3D = camera.pose(t)
			var left: float = _in_frame(pose, _nearest(pose.origin, camera.hang), 0.0).y
			if left < MENU_END_PX / width:
				behind_s += 0.25
				where.append("%.1f s: %.2f" % [t, left])
			t += 0.25
		assert_eq(behind_s, 0.0, "%d px wide: the nearest fighter reaches into the menu's column at %s" % [width, ", ".join(where.slice(0, 8))])


func test_the_camera_keeps_the_last_starfury_in_view_while_it_sinks_beside_it() -> void:
	var camera: HangarCamera = _camera()
	var last: Vector3 = camera.hang[-1]
	var least: float = 1.0
	var t: float = camera.leg_start(HangarCamera.Leg.PAN_DOWN)
	while camera.pose(t).origin.x > -HangarCamera.CATWALK.x + 4.0:  # until it has crossed the hall
		least = minf(least, _in_frame(camera.pose(t), last, MENU_END_PX / 1280.0).x)
		t += 0.25
	gut.p("the least of the last fighter in the clear part, sinking and crossing: %.2f" % least)
	assert_gt(least, SHARE_CLOSE_UNDER, "the camera turns with the last fighter")


static func _speed(camera: HangarCamera, t: float) -> float:
	return camera.pose(t + STEP_S).origin.distance_to(camera.pose(t).origin) / STEP_S


# How fast the view turns, deg/s: the angle the view's direction sweeps over `h` (the camera never rolls).
static func _turn_rate(camera: HangarCamera, t: float, h: float = STEP_S) -> float:
	var a: Vector3 = -camera.pose(t).basis.z
	var b: Vector3 = -camera.pose(t + h).basis.z
	return rad_to_deg(2.0 * asin(clampf(0.5 * a.distance_to(b), 0.0, 1.0))) / h


# The hang point of the fighter whose parts are nearest `at`.
static func _nearest(at: Vector3, hangs: Array[Vector3]) -> Vector3:
	var found: Vector3 = hangs[0]
	for hang: Vector3 in hangs:
		if _box_distance(at, hang) < _box_distance(at, found):
			found = hang
	return found


# How the fighter at `hang` lies in the frame, sampled on a grid through each of its parts: the share of it right of `from` (0 the
# frame's left edge, 1 its right), and the leftmost share of the window it reaches (1 when out of the frame).
func _in_frame(pose: Transform3D, hang: Vector3, from: float) -> Vector2:
	var inverse: Transform3D = pose.affine_inverse()
	var half_h: float = tan(deg_to_rad(FOV_DEG) * 0.5)
	var clear: int = 0
	var leftmost: float = 1.0
	for part: AABB in FURY_PARTS:
		for i: int in 27:
			var at := Vector3(i % 3, floori(i / 3.0) % 3, floori(i / 9.0)) * 0.5
			var p: Vector3 = inverse * (hang + part.position + part.size * at)
			if p.z > -0.3:
				continue
			var nx: float = p.x / -p.z / (half_h * ASPECT)
			if absf(nx) <= 1.0 and absf(p.y / -p.z / half_h) <= 1.0:
				leftmost = minf(leftmost, 0.5 + 0.5 * nx)
				clear += 1 if 0.5 + 0.5 * nx >= from else 0
	return Vector2(clear / (27.0 * FURY_PARTS.size()), leftmost)


static func _box_distance(at: Vector3, hang: Vector3) -> float:
	var nearest: float = INF
	for part: AABB in FURY_PARTS:
		var lo: Vector3 = hang + part.position
		nearest = minf(nearest, (at.clamp(lo, lo + part.size) - at).length())
	return nearest
