extends GutTest
## The gate jump's last takes, as the ship comes to its cruise, film its sunlit side: at the real gate with the sun from anywhere (as good
## as a gate facing any way), for a fighter and long hulls. The sun is never in the picture, no arm of the gate stands before the ship, the
## whole hull stays between the letterbox's bars and the cut lands on a new angle.

const HULLS: Array[StringName] = [&"starfury", &"ea_hyperion", &"ea_omega", &"centauri_vorchan_ii"]
const SUNS: int = 40
const DT: float = 1.0 / 20.0
const CLEAR_HEIGHT: float = 1.0 - 2.0 * Letterbox.BAR_FRACTION
const ASPECT: float = 16.0 / 9.0
## The sun's disc and its glare, degrees off its middle.
const SUN_DEG: float = 3.0
## Of what a take shows of the hull at least this much is in the sun, over the time it plays.
const LEAST_LIT: float = 0.5
## With the sun this close to dead ahead or astern, degrees, every flank is in shadow: then the lit end is to be seen, at least this much.
const END_ON_DEG: float = 10.0
const LEAST_LIT_END_ON: float = 0.35

var main: Main
var gate: Jumpgate


func after_each() -> void:
	if main != null and is_instance_valid(main):
		main.gates.jump_gate = null
	ContactScan.invalidate()


func _start() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.raider_pool_size = 0
	main.ally_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	for i: int in 3:
		await get_tree().physics_frame
	gate = main.gates.gate()
	main.gates.jump_gate = gate


# Half the hull's box and how many times a fighter's the takes' offsets are for it, as `JumpgateCamera.fit_shots` has them.
func _hull(type: StringName) -> Array:
	if type == &"starfury":
		return [Vector3(7.7, 4.05, 4.9), 1.0]
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
	main.world.spawn(cap, main.world.to_universe(gate.global_position + Vector3(0.0, 90000.0, 0.0)), Basis.IDENTITY)
	var half: Vector3 = cap.half_extents()
	var out: Array = [half, maxf(Damageable.of(cap).bounding_radius, half.length())
			/ GateShotPool.CAPITAL_SHOT_RADIUS_M]
	cap.queue_free()
	await get_tree().physics_frame
	return out


# How much of the hull's box a camera at `eye` sees is in the sun: the lit faces' share of the picture of it.
func _lit_share(ship: Transform3D, half: Vector3, eye: Vector3, to_sun: Vector3) -> float:
	var seen: float = 0.0
	var lit: float = 0.0
	for axis: int in 3:
		for side: float in [1.0, -1.0]:
			var normal: Vector3 = ship.basis[axis].normalized() * side
			var middle: Vector3 = ship.origin + normal * half[axis]
			var area: float = half[(axis + 1) % 3] * half[(axis + 2) % 3] * maxf(normal.dot(middle.direction_to(eye)), 0.0)
			seen += area
			lit += area if normal.dot(to_sun) > 0.0 else 0.0
	return lit / maxf(seen, 1e-6)


# How far the hull's box reaches toward the edges of the picture (1: it touches one, INF: behind the camera), and whether an arm of the gate
# or anything else solid stands before one of its corners.
func _picture(pose: CinematicShot.Pose, ship: Transform3D, half: Vector3) -> Vector2:
	var most: float = 0.0
	var hidden: float = 0.0
	var tall: float = tan(deg_to_rad(pose.fov) * 0.5)
	var space: PhysicsDirectSpaceState3D = main.world.get_world_3d().direct_space_state
	for k: int in 8:
		var corner: Vector3 = ship * (half * Vector3(1.0 if k & 1 else -1.0, 1.0 if k & 2 else -1.0, 1.0 if k & 4 else -1.0))
		var seen: Vector3 = pose.transform.affine_inverse() * corner
		if seen.z >= -1.0:
			return Vector2(INF, 0.0)
		most = maxf(most, maxf(absf(seen.x / seen.z) / (tall * ASPECT), absf(seen.y / seen.z) / (tall * CLEAR_HEIGHT)))
		if GateShotClearance.view_blocked(space, pose.transform.origin, corner, main.ship):
			hidden = 1.0
	return Vector2(most, hidden)


# The way out filmed once, seed `jump`, the sun toward `to_sun`; what is wrong with the takes of the slowing down goes in `bad`. Returns the
# lit share of the hull in the darkest of them, over the time it plays.
func _film(label: String, half: Vector3, scale: float, to_sun: Vector3, jump: int, bad: PackedStringArray) -> float:
	var ctx: Dictionary = main.gates._arrival_context()
	var frame: Transform3D = gate.vortex.true_frame()
	var placed: Transform3D = ctx["arrival_pose"]
	var ring: Vector3 = frame * Vector3(0.0, 0.0, gate.vortex.fit.depth_m)
	var slowed: Transform3D = frame * Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -half.z - JumpPassageRules.slow_m()))
	ctx.merge({"clear_m": gate.vortex.fit.depth_m + half.z, "slowed_pose": slowed, "half_m": half, "to_sun": to_sun, "seed_extra": jump}, true)
	var director := GateShotDirector.new()
	director.pool.player_scale = scale
	var ends: float = float(ctx["clear_m"]) / JumpPassageRules.EXIT_MPS + JumpPassageRules.SLOW_S
	var now: Array = [0.0, null, 0.0]  # since the ring, the take on screen and when it began
	var poses: Callable = func(actor: String) -> Variant:
		if actor == String(ctx["gate_actor"]):
			return gate.global_transform
		if actor == GateShotPool.SLOWED_ACTOR:
			return slowed
		return Transform3D(placed.basis, ring - frame.basis.z.normalized() * JumpPassageRules.way_m(now[0], ctx["clear_m"]))
	director.actor_pose = poses
	director.camera_now = func() -> Variant:
		return (now[1] as CinematicShot).pose_at(float(now[0]) - float(now[2]), poses, Callable()).transform if now[1] != null else null
	var wrong: Dictionary = {}
	var play: Callable = func(shot: CinematicShot) -> void:
		var before: Variant = director.camera_now.call()
		var id: String = director.last_id()
		if before != null and director.pool.when(GateShotPool.ARRIVAL_OUT, id) == GateShotPool.SLOWS:
			var pose: CinematicShot.Pose = shot.pose_at(0.0, poses, Callable())
			if not CutAngle.is_new(before, pose.transform, (poses.call("player") as Transform3D).origin):
				wrong["%s: no new angle" % id] = true
		now[1] = shot
		now[2] = now[0]
	director.begin_arrival(ctx, play)
	for i: int in roundi(GateShotDirector.OPEN_S / DT):
		director.tick(DT, play)
	var shares: Dictionary = {}  # by when the take began: its lit shares
	while now[0] < ends:
		director.on_placed(play, ends)
		var id: String = director.last_id()
		if director.pool.when(GateShotPool.ARRIVAL_OUT, id) == GateShotPool.SLOWS:
			var pose: CinematicShot.Pose = (now[1] as CinematicShot).pose_at(float(now[0]) - float(now[2]), poses, Callable())
			var ship: Transform3D = poses.call("player")
			var picture: Vector2 = _picture(pose, ship, half)
			var view: Vector3 = pose.transform.affine_inverse().basis * to_sun
			var tall: float = tan(deg_to_rad(pose.fov * 0.5 + SUN_DEG))
			if picture.x > 1.0:
				wrong["%s: the hull cut off" % id] = true
			if picture.y > 0.0:
				wrong["%s: something before the hull" % id] = true
			if view.z < 0.0 and absf(view.y / view.z) < tall and absf(view.x / view.z) < tall * ASPECT:
				wrong["%s: the sun in the lens" % id] = true
			var of_take: Array = shares.get_or_add(now[2], [])
			of_take.append(_lit_share(ship, half, pose.transform.origin, to_sun))
		now[0] = float(now[0]) + DT
		director.tick(DT, play)
	if director.pool.when(GateShotPool.ARRIVAL_OUT, director.last_id()) != GateShotPool.SLOWS:
		wrong["no take of the slowing down"] = true
	var least: float = 1.0
	for of_take: Array in shares.values():
		least = minf(least, of_take.reduce(func(sum: float, share: float) -> float: return sum + share, 0.0) / of_take.size())
	var off_way: float = rad_to_deg(acos(clampf(absf(to_sun.normalized().dot(frame.basis.z.normalized())), 0.0, 1.0)))
	if least < (LEAST_LIT_END_ON if off_way < END_ON_DEG else LEAST_LIT):
		wrong["%s: %.2f of what is seen in the sun" % [director.last_id(), least]] = true
	for what: String in wrong:
		bad.append("%s, sun %s, %s" % [label, (frame.basis.inverse() * to_sun).snapped(Vector3.ONE * 0.01), what])
	return least


func test_the_last_take_films_the_sunlit_side_wherever_the_sun_stands() -> void:
	await _start()
	var turn: float = PI * (3.0 - sqrt(5.0))
	for type: StringName in HULLS:
		var hull: Array = await _hull(type)
		var bad := PackedStringArray()
		var least: float = 1.0
		for i: int in SUNS:  # evenly all round
			var y: float = 1.0 - 2.0 * (i + 0.5) / SUNS
			var to_sun := Vector3(cos(turn * i) * sqrt(1.0 - y * y), y, sin(turn * i) * sqrt(1.0 - y * y))
			least = minf(least, _film(String(type), hull[0], hull[1], to_sun, i, bad))
		assert_eq(bad.size(), 0, "%s: %d faults, such as %s" % [type, bad.size(), "; ".join(bad.slice(0, 6))])
		gut.p("%s: at least %.2f of the hull in the picture is sunlit" % [type, least])


func test_a_bright_bow_does_not_make_up_for_a_long_dark_flank() -> void:
	var half := Vector3(136.0, 310.0, 857.0)
	var to_sun := Vector3(-0.35, 0.0, -0.94)  # ahead, a little to the left
	var dark: float = GateShotSun.lit(to_sun, Vector3(24.0, 9.0, -88.0), half)
	assert_gt(GateShotSun.lit(to_sun, Vector3(-88.0, 16.0, -26.0), half), dark / GateShotSun.NEAR_BEST, "the lit flank wins")
	assert_eq(GateShotSun.lit(to_sun, Vector3(50.0, 0.0, 80.0), half), 0.0, "all in shadow")


func test_the_gate_in_play_gives_the_takes_the_sun_and_the_hull() -> void:
	await _start()
	var ctx: Dictionary = main.gates._arrival_context()
	assert_almost_eq(ctx["to_sun"] as Vector3, main.gates.camera.services.space_environment.key_star.global_basis.z, Vector3.ONE * 0.001)
	assert_gt((ctx["half_m"] as Vector3).length(), 5.0)
	var bad := PackedStringArray()
	var ahead: Vector3 = gate.vortex.true_frame().basis.orthonormalized() * Vector3(-0.348, 0.0, -0.9375)  # as at a real gate: ahead, to the left
	for type: StringName in HULLS:
		var hull: Array = await _hull(type)
		for jump: int in 6:
			for to_sun: Vector3 in [ctx["to_sun"], ahead]:
				_film(String(type), hull[0], hull[1], to_sun, jump, bad)
	assert_eq(bad, PackedStringArray(), "every hull at this gate and its real sun")
