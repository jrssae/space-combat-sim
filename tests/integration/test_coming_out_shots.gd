extends GutTest
## Every camera take of a ship coming out of a jump vortex follows how it moves: out at 300 m/s, then slower and slower in normal space.
## The whole hull stays between the letterbox's bars from its leaving the mouth until it has slowed down, for the longest hulls and a
## fighter, at a ship's own point and at a gate.

const HULLS: Array[StringName] = [&"ea_hyperion", &"ea_omega", &"ea_nova", &"narn_gquan", &"centauri_vorchan_ii"]
const DT: float = 1.0 / 30.0
## The share of the picture's half height between the letterbox's bars.
const CLEAR_HEIGHT: float = 1.0 - 2.0 * Letterbox.BAR_FRACTION
const ASPECT: float = 16.0 / 9.0

var world: WorldFrame


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)


func _hull(type: StringName) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
	world.spawn(cap, world.to_universe(Vector3.ZERO), Basis.IDENTITY)
	return cap


# How far the hull's box, `half` about `ship`, reaches toward the edges of the picture `pose` takes (1: it touches one; INF: behind the
# camera). What is still `down` in the funnel (+Z) does not count where the camera stands outside it.
func _reach(pose: CinematicShot.Pose, ship: Transform3D, half: Vector3, down: bool) -> float:
	var most: float = 0.0
	var tall: float = tan(deg_to_rad(pose.fov) * 0.5)
	for k: int in 8:
		var corner: Vector3 = ship * (half * Vector3(1.0 if k & 1 else -1.0, 1.0 if k & 2 else -1.0, 1.0 if k & 4 else -1.0))
		corner.z = corner.z if down else minf(corner.z, 0.0)
		var seen: Vector3 = pose.transform.affine_inverse() * corner
		if seen.z >= -1.0:
			return INF
		most = maxf(most, maxf(absf(seen.x / seen.z) / (tall * ASPECT), absf(seen.y / seen.z) / (tall * CLEAR_HEIGHT)))
	return most


func _pose_of(shot: CinematicShot, t: float, ship: Transform3D, slowed: Transform3D) -> CinematicShot.Pose:
	return shot.pose_at(t, func(actor: String) -> Variant: return {"ship": ship, "player": ship, "slowed": slowed}.get(actor, Transform3D.IDENTITY),
			func(_o: PackedFloat64Array) -> Vector3: return Vector3.ZERO)


# The takes of an own point's way out as `OwnJumpShots.update` cuts them, the ship out of the ring `ring_s` after they began.
func _film_own_point(type: StringName, fit: VortexFit, half: Vector3, ring_s: float, lit: float) -> void:
	var length_m: float = 2.0 * half.z
	var clear_m: float = fit.depth_m + half.z
	var clear_s: float = ring_s + clear_m / JumpPassageRules.EXIT_MPS
	var slowed := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -half.z - JumpPassageRules.slow_m()))
	var film: OwnJumpShots.Film = OwnJumpShots.Film.OPENING
	var shot: CinematicShot = OwnJumpShots.shot(&"open", OwnJumpShots.WAY_OUT, fit.mouth_radius_m, length_m)
	var began: float = 0.0
	var cut_at: float = 0.0
	var angle: int = 0
	var before: CinematicShot.Pose = null
	var worst: float = 0.0
	var sunny: bool = false  # the slowing down begins on the ship's lit side
	var label: String = "%s, ring at %.1f s" % [type, ring_s]
	var t: float = 0.0
	while t < clear_s + JumpPassageRules.SLOW_S:
		var ship := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, fit.depth_m - JumpPassageRules.way_m(maxf(t - ring_s, 0.0), clear_m)))
		if t >= ring_s:
			var left_s: float = maxf(clear_s - t, 0.0) - OwnJumpShots.LEAD_S
			var next: Dictionary = OwnJumpShots.next_out(film, left_s, t - cut_at)
			if not next.is_empty():
				var first: int = 1 - shot.take_index(t - began) % 2
				film = next["film"]
				if film == OwnJumpShots.Film.FUNNEL:
					shot = OwnJumpShots.funnel_shot(first, left_s, fit.mouth_radius_m, length_m, lit)
				else:
					shot = OwnJumpShots.slowing_shot(Vector2(-signf(before.transform.origin.x), lit), left_s + OwnJumpShots.LEAD_S,
							fit.mouth_radius_m, Vector2(2.0 * maxf(half.x, half.y), length_m), JumpPassageRules.slow_m())
					sunny = -signf(before.transform.origin.x) == lit
				began = t
				angle = -1
		assert_true(shot.loop or t - began < shot.duration_s, "%s: a take ends before the passage" % label)
		var pose: CinematicShot.Pose = _pose_of(shot, t - began, ship, slowed)
		if shot.angle_index(t - began) != angle:
			angle = shot.angle_index(t - began)
			if before != null:
				assert_between(t - cut_at, CinematicShot.MIN_TAKE_S - DT, CinematicShot.MAX_TAKE_S, "%s: a take's length" % label)
				assert_true(CutAngle.is_new(before.transform, pose.transform, pose.look_at), "%s: a new angle at %.1f s (%s)" % [label, t - clear_s,
						CutAngle.describe(before.transform, pose.transform, pose.look_at)])
			cut_at = t
		if film == OwnJumpShots.Film.SLOWING:
			worst = maxf(worst, _reach(pose, ship, half, false))
		before = pose
		t += DT
	assert_eq(film, OwnJumpShots.Film.SLOWING, label)
	if clear_s - ring_s > 5.0:
		assert_true(sunny, "%s: a long hull is seen in the sun as it slows down" % label)
	assert_gte(t - cut_at, CinematicShot.MIN_TAKE_S, "%s: the last take had its second" % label)
	assert_between(worst, 0.2, 1.0, "%s: the whole hull in the picture, and no speck" % label)
	gut.p("%s, half %s: reaches %.2f of the way to the edge" % [label, half, worst])


func test_the_whole_hull_stays_in_the_picture_out_of_its_own_point() -> void:
	for type: StringName in HULLS:
		var cap: CapitalShip = _hull(type)
		for ring_s: float in [3.0, 3.9, 4.4, 5.3, 6.1]:
			for lit: float in [1.0, -1.0]:
				_film_own_point(type, OwnJumpCourse.fit_of(cap), cap.half_extents(), ring_s, lit)
		cap.queue_free()


func test_the_whole_hull_stays_in_the_picture_out_of_a_gate() -> void:
	var gate_fit: VortexFit = VortexFit.for_gate(JSON.parse_string(FileAccess.get_file_as_string("res://assets/generated/jumpgate/hardpoints.json")))
	var cases: Array[Array] = [["starfury", Vector3(7.7, 4.05, 4.9), 1.0]]
	for type: StringName in HULLS:
		var cap: CapitalShip = _hull(type)
		cases.append([type, cap.half_extents(), maxf(Damageable.of(cap).bounding_radius, cap.half_extents().length()) / GateShotPool.CAPITAL_SHOT_RADIUS_M])
		cap.queue_free()
	for case: Array in cases:
		var half: Vector3 = case[1]
		var pool: GateShotPool = GateShotPool.load_file()
		pool.player_scale = case[2]
		var clear_m: float = gate_fit.depth_m + half.z
		var clear_s: float = clear_m / JumpPassageRules.EXIT_MPS
		var slowed := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -half.z - JumpPassageRules.slow_m()))
		for id: String in pool.ids(GateShotPool.ARRIVAL_OUT):
			var shot: CinematicShot = CinematicShot.from_dict(&"t", {"keys": pool.keys(GateShotPool.ARRIVAL_OUT, id, "gate")})["shot"]
			var slows: bool = pool.when(GateShotPool.ARRIVAL_OUT, id) == GateShotPool.SLOWS
			var worst := Vector2(INF, 0.0)
			var from: float = GateShotPool.SLOWS_AFTER_S if slows else -1.0
			while from < JumpPassageRules.SLOW_S - GateShotPool.MIN_HOLD_S:
				for k: int in roundi(GateShotPool.TAKE_MAX_S / DT):
					var since: float = minf(clear_s + from + k * DT, clear_s + JumpPassageRules.SLOW_S)
					var ship := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, gate_fit.depth_m - JumpPassageRules.way_m(since, clear_m)))
					var reach: float = _reach(_pose_of(shot, k * DT, ship, slowed), ship, half, not slows)
					worst = Vector2(minf(worst.x, reach), maxf(worst.y, reach))
				from += 0.5
			assert_lte(worst.y, 1.0, "%s, %s: the whole hull in the picture" % [case[0], id])
			gut.p("gate %-20s %-13s reaches %.2f to %.2f of the way to the edge" % [case[0], id, worst.x, worst.y])


func test_a_gates_last_take_stands_where_the_ship_slows_down() -> void:
	var pool: GateShotPool = GateShotPool.load_file()
	assert_eq(GateShotPool.way_out_slice(0.0, 9.0), GateShotPool.BEFORE)
	assert_eq(GateShotPool.way_out_slice(2.0, 6.0), GateShotPool.AFTER)
	assert_eq(GateShotPool.way_out_slice(6.0, 2.2), GateShotPool.SLOWS)
	var rng := RandomNumberGenerator.new()
	var any: Callable = func(_s: StringName, _id: String) -> bool: return true
	for k: int in 30:
		rng.seed = k
		var used := PackedStringArray(["arm_side"])
		var ride: String = pool.next(rng, GateShotPool.ARRIVAL_OUT, used, "arm_side", "", any, GateShotPool.AFTER)
		assert_ne(pool.when(GateShotPool.ARRIVAL_OUT, ride), GateShotPool.SLOWS, "not while it is still fast")
		used.append(ride)
		var last: String = pool.next(rng, GateShotPool.ARRIVAL_OUT, used, ride, "", any, GateShotPool.SLOWS)
		assert_eq(pool.when(GateShotPool.ARRIVAL_OUT, last), GateShotPool.SLOWS)
