extends GutTest
## The grid's aim where the turret rows call it (M7-T14, council round 3): the heavy cannon on its raised trunnion hits a crossing
## fighter at 2 km and rests pointing at the zenith from its leaning base (Q166), an interceptor shows the line of the pulse it
## fires, and that pulse starts at the tip of the barrel as drawn, at 30 m as at long range (M8-T10). The kernels have their own
## tests; these fail when `step_turrets` or `step_interceptors` hands them the wrong frame or stores the wrong angles.

const RAIDER: StringName = &"raider_fighter"
## A pulse leaves within its spread (0.22 degrees) of the line the interceptor shows.
const SHOWN_TOLERANCE_DEG: float = 0.3
## A pulse starts this close to the drawn barrel's tip, m (M8-T10: "a few centimetres"; it was about 1.3 m at 30 m).
const TIP_TOLERANCE_M: float = 0.03

var scene: TurretScene
var station: Station


func after_each() -> void:
	if scene != null:
		await scene.free_scene(get_tree())
	scene = null
	station = null


# A scene with the station still at the origin; false (pending) without the asset.
func _start() -> bool:
	await get_tree().process_frame
	await get_tree().physics_frame
	scene = TurretScene.build(self, &"threaded", 1)
	station = Station.new()
	station.name = "Station"
	if not station.build():
		station.free()
		station = null
		pending("the babylon5_station_ref asset is not generated")
		return false
	scene.world.spawn(station, scene.world.to_universe(Vector3.ZERO))
	station.set_spinning(false)
	return true


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


# Every mount but `keep` knocked out, so only it fires.
func _alone(keep: TurretMount) -> void:
	for m: TurretMount in station.grid.mounts:
		m.knocked_out = m != keep


func test_a_lifted_heavy_cannon_hits_a_crossing_fighter_at_2_km() -> void:
	if not await _start():
		return
	# Aft from S3-H's trunnion, inside its 180-degree arc, 2 km out and 26 degrees up (6 over its base, which leans back 20 with
	# the ramp), crossing at 40 m/s: aimed from its base instead of the trunnion, every shot passes metres over a hull 1.5 m tall.
	var entry: Dictionary = station.hardpoints.mount("S3-H")
	var body: String = entry["body"]
	var heavy: TurretMount = station.grid.mount("S3-H")
	var trunnion: Vector3 = (entry["position"] as Vector3) + (entry["up"] as Vector3).normalized() * heavy.trunnion_m.y
	var local: Vector3 = trunnion + Vector3(-300.0, 2000.0 * tan(deg_to_rad(26.0)), 2000.0)
	var at: Vector3 = station.to_world(local, body)
	var velocity: Vector3 = station.to_world(local + Vector3(40.0, 0.0, 0.0), body) - at
	var raider: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "TARGET", at)
	raider.damageable.invulnerable = true
	raider.ship.linear_velocity = velocity
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	_alone(heavy)
	station.grid.set_free(Factions.RAIDERS, true)
	await _ticks(60 * 30)
	var shots: int = int(scene.state(heavy)["shots"])
	var hits: int = scene.hits_on(raider)
	var drift: float = (raider.ship.linear_velocity - velocity).length()
	var up_deg: float = rad_to_deg(asin((raider.ship.global_position - station.to_world(trunnion, body)).normalized().y))
	gut.p("S3-H: %d shots, %d hits; the target's speed drifted %.2f m/s, %.1f degrees up" % [shots, hits, drift, up_deg])
	assert_lt(drift, 1.0, "the target kept crossing at its speed")
	assert_between(up_deg, 10.0, 30.0, "10 to 30 degrees up")
	assert_gte(shots, 6, "two bursts and more")
	# Led from its trunnion 6 of 9 shots land; led from the recess floor 1 does (the spread's luck).
	assert_gte(hits * 2, shots, "half the cannon's shots and more meet the fighter it led from its trunnion")


func test_the_ramp_heavy_cannon_rests_pointing_at_the_zenith() -> void:
	# Q166: S3-H's base leans 20 degrees with the ramp, and its barrels rest on the station's zenith, as it comes out and
	# again after it stowed with the grid switched off.
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	var heavy: TurretMount = station.grid.mount("S3-H")
	var entry: Dictionary = station.hardpoints.mount("S3-H")
	assert_almost_eq(rad_to_deg((entry["up"] as Vector3).angle_to(Vector3.UP)), 20.0, 1.0, "its base leans with the ramp")
	await _ticks(30)
	assert_lt(_off_zenith_deg(heavy, entry), 0.5, "at rest it points at the zenith, not %.1f degrees off" % _off_zenith_deg(heavy, entry))
	station.grid.set_on(false)
	await _ticks(60 * 15)
	assert_eq(station.grid.deployed_count(), 0, "stowed with the grid off")
	station.grid.set_on(true)
	await _ticks(60 * 15)
	assert_eq(station.grid.deployed_count(), station.grid.mounts.size(), "out again")
	assert_lt(_off_zenith_deg(heavy, entry), 0.5, "out again, it rests on the zenith, not %.1f degrees off" % _off_zenith_deg(heavy, entry))


# How far the barrels of `heavy` point from the station's zenith as the core holds them, degrees.
func _off_zenith_deg(heavy: TurretMount, entry: Dictionary) -> float:
	heavy.turn_to(float(scene.state(heavy)["azimuth"]), float(scene.state(heavy)["elevation"]))
	var barrel: Vector3 = -heavy.rig.barrel_holder(0).global_transform.basis.z.normalized()
	var pivot: Vector3 = entry["position"]
	var zenith: Vector3 = (station.to_world(pivot + Vector3.UP, entry["body"]) - station.to_world(pivot, entry["body"])).normalized()
	return rad_to_deg(barrel.angle_to(zenith))


func test_an_interceptor_shows_the_line_of_the_pulse_it_fires() -> void:
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(2)
	var ic: TurretMount = station.grid.mount("S1-I")
	_alone(ic)
	var entry: Dictionary = station.hardpoints.mount("S1-I")
	var body: String = entry["body"]
	var base: Vector3 = entry["position"]
	var up: Vector3 = (entry["up"] as Vector3).normalized()
	var across: Vector3 = up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	var fired: Array = []
	var checked: Array[float] = []
	var parallax: Array[float] = []
	ic.shot_fired.connect(func(from: Vector3) -> void:
		var s: Dictionary = scene.state(ic)
		ic.turn_to(float(s["azimuth"]), float(s["elevation"]))
		fired.append([from, -ic.pitch.global_basis.z.normalized(), ic.pitch.global_position]))
	ic.intercepted.connect(func(point: Vector3, _color: Color) -> void:
		var last: Array = fired.back()
		var flown: Vector3 = (point - (last[0] as Vector3)).normalized()
		checked.append(rad_to_deg((last[1] as Vector3).angle_to(flown)))
		parallax.append(rad_to_deg((point - (last[2] as Vector3)).normalized().angle_to(flown))))
	# Bolts at the interceptor's base from 45 degrees up on four sides, one at a time, met a few hundred metres out: close enough
	# that the line from the trunnion and the line from the barrel that fires differ by far more than the pulse's spread.
	for k: int in 4:
		var side: Vector3 = across.rotated(up, k * PI / 2.0)
		var toward: Vector3 = (up + side).normalized()
		var start: Vector3 = station.to_world(base + toward * 260.0, body)
		var velocity: Vector3 = station.to_world(base - toward * 350.0, body) - station.to_world(base, body)
		_bolt(start, velocity)
		await _ticks(90)
	gut.p("S1-I: shown vs flown %s deg; trunnion line vs flown %s deg" % [checked, parallax])
	assert_gte(checked.size(), 2, "the interceptor met the bolts")
	for k: int in checked.size():
		assert_lt(checked[k], SHOWN_TOLERANCE_DEG, "the barrels lie along the pulse that met")
		assert_gt(parallax[k], 2.0 * SHOWN_TOLERANCE_DEG, "close enough that the trunnion's line would not")


func test_an_interceptors_pulse_starts_at_the_drawn_barrel_tip_at_30_m_and_at_long_range() -> void:
	# M8-T10 (roadmap M7-2): the muzzle was placed from the trunnion lead's angles while the barrels are drawn along the pulse,
	# so within about 30 m a pulse started about 1.3 m beside the barrel it left.
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await scene.grid_up(station)  # a hostile near brings the grid up (Q172)
	await _ticks(2)
	var ic: TurretMount = station.grid.mount("S1-I")
	_alone(ic)
	var entry: Dictionary = station.hardpoints.mount("S1-I")
	var body: String = entry["body"]
	var base: Vector3 = entry["position"]
	var up: Vector3 = (entry["up"] as Vector3).normalized()
	var across: Vector3 = up.cross(Vector3.RIGHT if absf(up.x) < 0.9 else Vector3.FORWARD).normalized()
	var trunnion: Vector3 = station.to_world(base + up * ic.trunnion_m.y, body)
	var target: Array[Projectile] = [null]
	# Each shot: how far its target was from the trunnion, and how far the pulse started from the drawn tip of its barrel.
	var ranges: Array[float] = []
	var gaps: Array[float] = []
	var barrels: Dictionary[int, bool] = {}
	ic.shot_fired.connect(func(from: Vector3) -> void:
		var s: Dictionary = scene.state(ic)
		ic.turn_to(float(s["azimuth"]), float(s["elevation"]))  # the model as the next frame shows it
		var tip: Vector3 = ic.rig.barrel_holder(ic.last_barrel).global_transform * ic.rig.barrel_muzzle(ic.last_barrel)
		ranges.append(target[0].global_position.distance_to(trunnion) if is_instance_valid(target[0]) else -1.0)
		gaps.append(from.distance_to(tip))
		barrels[ic.last_barrel] = true)
	# A slow bolt from 30 m and a fast one from 1.2 km, falling on the interceptor's base from 45 degrees up on four sides and from
	# right overhead (where no turn brings a barrel beside the axis onto the target, and the mount holds its azimuth).
	for far: bool in [false, true]:
		for k: int in 5:
			var toward: Vector3 = (up + across.rotated(up, k * PI / 2.0)).normalized() if k < 4 else up
			var from_m: float = 1200.0 if far else 30.0
			var start: Vector3 = station.to_world(base + up * ic.trunnion_m.y + toward * from_m, body)
			var velocity: Vector3 = (station.to_world(base, body) - start).normalized() * (350.0 if far else 40.0)
			target[0] = _bolt(start, velocity)
			await _ticks(45)
	var near_shots: int = 0
	var far_shots: int = 0
	var worst_near: float = 0.0
	var worst_far: float = 0.0
	for i: int in gaps.size():
		if ranges[i] >= 0.0 and ranges[i] <= 31.0:
			near_shots += 1
			worst_near = maxf(worst_near, gaps[i])
		elif ranges[i] >= 900.0:
			far_shots += 1
			worst_far = maxf(worst_far, gaps[i])
		assert_lt(gaps[i], TIP_TOLERANCE_M, "a pulse at a target %.0f m off starts at its barrel's drawn tip" % ranges[i])
	gut.p("S1-I: %d pulses within 31 m start at most %.4f m from the drawn tip, %d past 900 m at most %.4f m" % [
			near_shots, worst_near, far_shots, worst_far])
	assert_gte(near_shots, 5, "a pulse at each of the five close bolts")
	assert_gte(far_shots, 5, "and at each of the five far ones")
	assert_eq(barrels.size(), ic.rig.muzzles.size(), "every barrel fired")


func _bolt(at: Vector3, velocity: Vector3) -> Projectile:
	var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	scene.bolts.add_child(bolt)
	var weapon := WeaponSpec.new()
	weapon.damage = 6.0
	weapon.lifetime_s = 8.0
	bolt.configure(weapon)
	bolt.shooter_id = 1
	bolt.faction = Factions.RAIDERS
	bolt.launch(at, velocity, SimClock.now())
	return bolt
