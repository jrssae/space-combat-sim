extends GutTest
## The station's heavy cannon (M7-T43, Q163, Q164: S3-H on the ramp): it wears the deployable heavy turret, fires from its trunnion
## (so its own bay never stops a low shot) in bursts of three 0.35 s apart, a new burst 9.25 s after the last began, 300 a shot,
## a large green pulse with a large green flash at the muzzle. Its place comes from the grid's layout; its barrels rest on the
## zenith (Q166), so each fight here first waits out their lowering at 5 degrees a second. M7-T51: the pulse leaves
## the drawn muzzle at any yoke angle, drawn no bigger than the muzzle at the chase view's bolt size, and strikes with a flash
## that can be seen.

const RAIDER: StringName = &"raider_fighter"
const HEAVY: String = "S3-H"
const WEAPON: WeaponSpec = preload("res://assets/weapons/grid_heavy_turret.tres")
const LIGHT: WeaponSpec = preload("res://assets/weapons/grid_small_turret.tres")

var scene: TurretScene
var station: Station
var shot_times: Array[float] = []
var _saved_scale: float = 1.0


# A full-run file: runs with GUT_FULL=1 (`scripts/run_tests.sh --full`, CI's nightly and manual runs), skipped in the gate.
@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return FullTests.skip_reason()


func before_each() -> void:
	_saved_scale = Projectile.visual_scale


func after_each() -> void:
	Projectile.visual_scale = _saved_scale
	if scene != null:
		await scene.free_scene(get_tree())
	scene = null
	station = null
	shot_times.clear()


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


# A point `range_m` from the cannon's trunnion at its azimuth `az_deg` (from its rest direction, up the ramp, toward port as the
# core counts it) and `el_deg` above its base, in the World frame.
func _from_heavy(range_m: float, az_deg: float, el_deg: float) -> Vector3:
	var entry: Dictionary = station.hardpoints.mount(HEAVY)
	var basis: Basis = station.grid.mount(HEAVY).transform.basis.orthonormalized()
	var trunnion: Vector3 = (entry["position"] as Vector3) + basis.y * station.grid.mount(HEAVY).trunnion_m.y
	var a: float = deg_to_rad(az_deg)
	var e: float = deg_to_rad(el_deg)
	return station.to_world(trunnion + basis * Vector3(-sin(a) * cos(e), sin(e), -cos(a) * cos(e)) * range_m, entry["body"])


# How long the cannon takes to lower its barrels from their rest on the zenith (Q166) to `el_deg` over its base, in ticks.
func _lowering_ticks(el_deg: float) -> int:
	var rest_deg: float = station.grid.mount(HEAVY).rest_elevation_deg
	return ceili(maxf(rest_deg - el_deg, 0.0) / WEAPON.turret_elevation_deg_s * 60.0)


# The cannon alone: every other mount knocked out, its shots timed in sim time.
func _heavy_alone(target_at: Vector3) -> TurretMount:
	var raider: Combatant = scene.ship(RAIDER, Factions.RAIDERS, "TARGET", target_at)
	raider.damageable.invulnerable = true
	scene.attach()
	TurretMount.rebind_all()
	var heavy: TurretMount = station.grid.mount(HEAVY)
	for m: TurretMount in station.grid.mounts:
		m.knocked_out = m != heavy
	heavy.shot_fired.connect(func(_at: Vector3) -> void: shot_times.append(SimClock.now()))
	station.grid.set_free(Factions.RAIDERS, true)
	return heavy


# The muzzle the cannon's last shot left, as drawn, in the World frame.
func _drawn_muzzle(heavy: TurretMount) -> Vector3:
	var barrel: int = maxi(heavy.last_barrel, 0)
	return heavy.rig.barrel_holder(barrel).global_transform * heavy.rig.barrel_muzzle(barrel)


func test_the_heavy_cannon_wears_its_turret_on_a_raised_trunnion() -> void:
	if not await _start():
		return
	scene.attach()
	TurretMount.rebind_all()
	await _ticks(2)
	var heavy: Array[TurretMount] = station.grid.of_kind(StationGrid.Kind.HEAVY)
	assert_eq(heavy.size(), 1, "Q164's one heavy cannon")
	for m: TurretMount in heavy:
		assert_eq(m.mount_name, HEAVY)
		assert_not_null(m.rig, "%s wears its rig" % m.mount_name)
		if m.rig == null:
			continue
		assert_eq(m.rig.asset_id, "grid_heavy_turret", "%s wears the heavy turret" % m.mount_name)
		assert_eq(m.weapon, WEAPON, "and fires its gun")
		assert_gt(m.trunnion_m.y, 5.0, "%s's trunnion stands well over its bay" % m.mount_name)
		var state: Dictionary = scene.state(m)
		assert_almost_eq(float(state["lift_m"]), m.trunnion_m.y, 1e-6, "the core starts its line and shots at the trunnion")
		assert_eq(int(state["burst_shots"]), 3, "the core fires it in threes")


func test_a_heavy_cannon_fires_bursts_of_three_then_waits_out_its_cycle() -> void:
	if not await _start():
		return
	var heavy: TurretMount = _heavy_alone(_from_heavy(1500.0, 0.0, 20.0))
	await _ticks(_lowering_ticks(20.0) + 60 * 18)
	assert_gte(shot_times.size(), 4, "a burst and the next one began: %s" % [shot_times])
	if shot_times.size() < 4:
		return
	assert_almost_eq(shot_times[1] - shot_times[0], WEAPON.burst_spacing_s, 0.02, "the burst's shots 0.35 s apart")
	assert_almost_eq(shot_times[2] - shot_times[1], WEAPON.burst_spacing_s, 0.02)
	assert_almost_eq(shot_times[3] - shot_times[0], WEAPON.shot_interval_s, 0.02, "the next burst 9.25 s after the first began")
	assert_eq(int(scene.state(heavy)["shots"]), shot_times.size())
	assert_eq(int(station.grid.readouts()[1]), shot_times.size(), "counted as heavy shots")


func test_its_pulse_takes_two_interceptor_pulses() -> void:
	if not await _start():
		return
	_heavy_alone(_from_heavy(1500.0, 0.0, 20.0))
	for i: int in _lowering_ticks(20.0) + 60 * 12:
		await get_tree().physics_frame
		if not shot_times.is_empty():
			break
	# The core numbers its bolts downward from -1, and this is the only gun that fires.
	var takes: int = 0
	for id: int in range(1, 20):
		takes = maxi(takes, scene.sim.bolt_hits(-id))
	assert_eq(takes, 2, "a heavy bolt")


func test_a_cycle_is_three_shots_of_300_every_9_25_s() -> void:
	# Q157 kept the bursts and their damage; Q163 cut the wait after a burst by a quarter (a 9.25 s cycle).
	assert_eq(WEAPON.burst_shots, 3)
	assert_almost_eq(WEAPON.burst_spacing_s, 0.35, 1e-6)
	assert_almost_eq(WEAPON.shot_interval_s, 9.25, 1e-6)
	assert_almost_eq(WEAPON.damage, 300.0, 1e-6)


func test_the_pulse_is_large_green_and_elongated() -> void:
	assert_gt(WEAPON.bolt_length_m, 4.0 * LIGHT.bolt_length_m, "far longer than a twin turret's")
	assert_gt(WEAPON.bolt_radius_m, 8.0 * LIGHT.bolt_radius_m, "and far thicker")
	assert_gt(WEAPON.bolt_length_m, 10.0 * WEAPON.bolt_radius_m, "elongated")
	var glow: Color = (WEAPON.bolt_material as StandardMaterial3D).emission
	assert_gt(glow.g, 2.0 * maxf(glow.r, glow.b), "a green bolt")
	assert_gt(WEAPON.bolt_color.g, 2.0 * maxf(WEAPON.bolt_color.r, WEAPON.bolt_color.b), "green sparks where it lands")
	assert_ne(BoltMesh.look_for(WEAPON), BoltMesh.look_for(LIGHT), "drawn as its own look")
	var tint: Color = StationGrid.FLASH_TINT[StationGrid.Kind.HEAVY]
	assert_gt(tint.g, 2.0 * maxf(tint.r, tint.b), "a green muzzle flash")
	assert_gte(StationGrid.FLASH_SIZE[StationGrid.Kind.HEAVY], 5.0, "as big as its muzzle")


func test_its_bay_does_not_stop_a_low_shot_and_the_flash_is_at_the_muzzle() -> void:
	if not await _start():
		return
	# Five degrees over the ramp, up it: from the bay's floor the bay's own rim would be in the way.
	var heavy: TurretMount = _heavy_alone(_from_heavy(2500.0, 0.0, 5.0))
	var blocked_before: int = int(station.grid.readouts()[4])
	await _ticks(_lowering_ticks(5.0) + 60 * 8)
	assert_gt(shot_times.size(), 0, "S3-H fires low over its bay")
	assert_eq(int(station.grid.readouts()[4]), blocked_before, "and the hull never stopped a shot")
	var pool := WorldFrame.of(station).get_node_or_null(NodePath(MuzzleFlashPool.NODE_NAME)) as MuzzleFlashPool
	assert_not_null(pool, "its shots flash")
	if pool != null:
		assert_gt(pool.started, 0)
	assert_not_null(heavy.rig.barrel_holder(0), "at the muzzle of the head that fired")


func test_the_deck_still_stops_a_shot_aimed_down_through_it() -> void:
	if not await _start():
		return
	# Up the ramp and below its plane: inside the cannon's reach of aim, but the ramp is in the way.
	var heavy: TurretMount = _heavy_alone(_from_heavy(1500.0, 0.0, -8.0))
	await _ticks(_lowering_ticks(0.0) + 60 * 6)
	assert_eq(shot_times.size(), 0, "no shot leaves through the deck")
	assert_eq(int(scene.state(heavy)["shots"]), 0)


func test_its_pulse_leaves_the_drawn_muzzle_at_every_yoke_angle() -> void:
	# M7-T51: the maintainer saw the big guns' pulses start outside the gun. At several yoke angles the shot starts at the
	# drawn muzzle, flies down the drawn barrel, and at the chase view's bolt size (the maintainer's 4.5) is drawn no wider
	# than the muzzle and no longer than the chase view's longest pulse, and no part of it reaches back through the gun.
	if not await _start():
		return
	var heavy: TurretMount = _heavy_alone(_from_heavy(1500.0, 0.0, 10.0))
	var raider: Combatant = scene.ships[0]
	var look: int = BoltMesh.look_for(WEAPON)
	var muzzle_radius: float = heavy.rig.muzzle_radius_m
	Projectile.visual_scale = 4.5
	var checked: int = 0
	for angles: Vector2 in [Vector2(0.0, 10.0), Vector2(55.0, 30.0), Vector2(-35.0, 50.0)]:
		raider.ship.reset_to(Transform3D(Basis.IDENTITY, _from_heavy(1500.0, angles.x, angles.y)))
		var before: int = shot_times.size()
		var starts: Array[Vector3] = []  # a lambda cannot assign the caller's local
		heavy.shot_fired.connect(func(at: Vector3) -> void: starts.append(at), CONNECT_ONE_SHOT)
		for i: int in 60 * 25:
			await get_tree().physics_frame
			if shot_times.size() > before:
				break
		assert_gt(shot_times.size(), before, "S3-H fires at azimuth %s, elevation %s" % [angles.x, angles.y])
		if starts.is_empty():
			continue
		var born: Vector3 = starts[0]
		heavy.turn_to(float(scene.state(heavy)["azimuth"]), float(scene.state(heavy)["elevation"]))  # as the next frame shows it
		var drawn_muzzle: Vector3 = _drawn_muzzle(heavy)
		var barrel: Vector3 = -heavy.rig.barrel_holder(maxi(heavy.last_barrel, 0)).global_transform.basis.z.normalized()
		assert_lt(born.distance_to(drawn_muzzle), 0.25, "born at the drawn muzzle (az %s, el %s)" % [angles.x, angles.y])
		scene.sim._bolt_mesh.update()
		var drawn: Array = _drawn_near(scene.sim._bolt_mesh.drawn_buffer(look), born)
		assert_false(drawn.is_empty(), "the pulse is drawn at the muzzle")
		if drawn.is_empty():
			continue
		var basis: Basis = drawn[1]
		var size: float = basis.get_scale().x
		assert_lt(rad_to_deg((basis * scene.sim._bolt_mesh.flight_axis()).angle_to(barrel)), 0.3, "it flies down the drawn barrel")
		assert_lte(WEAPON.bolt_radius_m * size, muzzle_radius, "drawn no wider than the muzzle, not %.1f m" % [
				2.0 * WEAPON.bolt_radius_m * size])
		assert_almost_eq(WEAPON.bolt_length_m * size, BoltMesh.MAX_ENLARGED_LENGTH_M, 1e-3,
				"and enlarged only up to the chase view's longest pulse, not %.0f m" % [WEAPON.bolt_length_m * size])
		# M7-T52 fix round: the drawn teardrop, not just its numbers, stays in front of the muzzle while it leaves.
		var behind: float = await _deepest_behind_muzzle(look, drawn[2], born, barrel, 3)
		assert_lte(behind, 0.25, "no part of the drawn pulse behind the muzzle in its first frames, not %.1f m (az %s, el %s)" % [
				behind, angles.x, angles.y])
		checked += 1
	assert_eq(checked, 3, "every yoke angle checked")


func test_a_heavy_pulse_strikes_with_a_flash_that_can_be_seen() -> void:
	# M7-T51: a hit flashed 1.6 m for 0.08 s whatever struck, lost against a 40 m pulse or a capital's hull.
	if not await _start():
		return
	_heavy_alone(_from_heavy(1500.0, 0.0, 10.0))
	var raider: Combatant = scene.ships[0]
	var biggest: float = 0.0
	for i: int in _lowering_ticks(10.0) + 60 * 12:
		await get_tree().physics_frame
		for child: Node in raider.ship.get_children():
			var flash := child as ImpactFlash
			if flash != null and flash.is_playing():
				biggest = maxf(biggest, flash.scale.x)
		if biggest > 0.0 and scene.hits_on(raider) > 0:
			break
	assert_gt(scene.hits_on(raider), 0, "S3-H strikes the still raider")
	assert_gte(biggest, 0.6 * ImpactFlash.FLASH_SIZE_M * 5.0, "a heavy hit flashes at least five times the usual size")
	assert_eq(ImpactFlash.size_for(LIGHT.damage), 1.0, "a twin turret's hit keeps the usual flash")
	assert_eq(ImpactFlash.size_for(25.0), 1.0, "and a beam's")


func test_the_chase_view_still_enlarges_small_bolts() -> void:
	var interceptor: WeaponSpec = load("res://assets/weapons/grid_interceptor_turret.tres") as WeaponSpec
	assert_almost_eq(BoltMesh.drawn_scale(BoltMesh.look_for(LIGHT), 4.5), 4.5, 1e-6, "a twin turret's pulse by the whole setting")
	var longest: float = BoltMesh.MAX_ENLARGED_LENGTH_M
	assert_almost_eq(BoltMesh.drawn_scale(BoltMesh.look_for(interceptor), 10.0), longest / interceptor.bolt_length_m, 1e-6,
			"an interceptor pulse at the most up to the longest drawn pulse")
	assert_almost_eq(BoltMesh.drawn_scale(BoltMesh.look_for(WEAPON), 4.5), longest / WEAPON.bolt_length_m, 1e-6,
			"the heavy pulse only up to the longest drawn pulse, not 4.5 times")
	assert_almost_eq(BoltMesh.drawn_scale(BoltMesh.look_for(LIGHT), 1.0), 1.0, 1e-6, "the cockpit view draws true size")


# The drawn instance in `buffer` nearest `at`: `[origin, basis, slot]`, or empty when none is within a tick's flight (40 m).
func _drawn_near(buffer: PackedFloat32Array, at: Vector3) -> Array:
	var best: Array = []
	var best_d: float = 40.0
	for b: int in range(0, buffer.size() - 11, 12):
		var origin := Vector3(buffer[b + 3], buffer[b + 7], buffer[b + 11])
		var basis := Basis(Vector3(buffer[b], buffer[b + 4], buffer[b + 8]), Vector3(buffer[b + 1], buffer[b + 5], buffer[b + 9]),
				Vector3(buffer[b + 2], buffer[b + 6], buffer[b + 10]))
		if basis.x.is_zero_approx() or origin.distance_to(at) >= best_d:
			continue
		best_d = origin.distance_to(at)
		@warning_ignore("integer_division")
		best = [origin, basis, b / 12]
	return best


# How far the drawn pulse in `slot` of `look` reaches behind the muzzle plane (`born`, facing `barrel`) over its first `frames`
# frames: its instance transform times its mesh's bounds.
func _deepest_behind_muzzle(look: int, slot: int, born: Vector3, barrel: Vector3, frames: int) -> float:
	var box: AABB = Projectile.bolt_mesh(WEAPON.bolt_length_m, WEAPON.bolt_radius_m, WEAPON.bolt_material).get_aabb()
	var deepest: float = -INF
	for frame: int in frames:
		if frame > 0:
			await get_tree().physics_frame
			scene.sim._bolt_mesh.update()
		var buffer: PackedFloat32Array = scene.sim._bolt_mesh.drawn_buffer(look)
		var b: int = slot * 12
		var drawn := Transform3D(Basis(Vector3(buffer[b], buffer[b + 4], buffer[b + 8]),
				Vector3(buffer[b + 1], buffer[b + 5], buffer[b + 9]), Vector3(buffer[b + 2], buffer[b + 6], buffer[b + 10])),
				Vector3(buffer[b + 3], buffer[b + 7], buffer[b + 11]))
		for corner: int in 8:
			deepest = maxf(deepest, -((drawn * box.get_endpoint(corner)) - born).dot(barrel))
	return deepest
