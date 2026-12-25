extends GutTest
## The Shadow scout in the real main scene, on its generated asset: it spawns from its catalog entry with its one gun alone and shows no
## light and no thrust; its bolts pour from the head at what lies ahead of it and at nothing astern, never into its own hull; it leaves by
## fading; and when it dies nothing of it is left.

const SCOUT: StringName = &"shadow_scout"
const SHADOWS: StringName = &"shadows"
const BOLT: String = "shadow_scout_bolt"
const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 30000.0)  # every ship here a real body
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 2
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_normal_speed()
	CapitalHangar.stocked_on_spawn = true
	Settings.set_value(&"tier_radius_m", _tier_backup)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()


# A capital at `at` in the player's frame, its bow along the player's, holding still there.
func _spawn(type: StringName, faction: StringName, at: Vector3) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, String(type), rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		var nose: Basis = main.ship.global_basis
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + nose * at), nose)
		cap.set_course(-nose.z, rest)
	return cap


# A silent hostile capital that cannot die, `at` in the player's frame.
func _target(at: Vector3) -> CapitalShip:
	var cap: CapitalShip = _spawn(&"ea_hyperion", Factions.EARTH_ALLIANCE, at)
	if cap != null:
		cap.damageable.hull.max_hp = 1.0e9
		cap.damageable.hull.hp = 1.0e9
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalGuns.of(main.world).hold_interceptors(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	return cap


func test_it_spawns_with_its_one_gun_alone_and_shows_no_light() -> void:
	var cap: CapitalShip = _spawn(SCOUT, SHADOWS, Vector3(0.0, 0.0, -3000.0))
	if cap == null:
		return
	await wait_physics_frames(3)
	var entry: Dictionary = CapitalData.hull_entry(String(SCOUT))
	assert_eq([cap.spec.hull_max, cap.damageable.hull.max_hp], [float(entry["hull"]), float(entry["hull"])])
	assert_eq(cap.damage.sections.size(), 6)
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	var guns: Array[Dictionary] = CapitalGunMounts.of_hardpoints(cap.hardpoints(), SCOUT)
	assert_eq(guns.map(func(m: Dictionary) -> Array: return [m["name"], m["weapon"], m["half_deg"], m["on_axis"]]), [["bolt_head", BOLT, 30.0, false]])
	assert_true(BeamMounts.of_hardpoints(cap.hardpoints(), SCOUT).is_empty(), "no beam")
	assert_true(CapitalPropulsion.is_engineless(cap.hardpoints()), "it is its own drive")
	assert_false(CapitalData.healing_rule(SCOUT).is_empty(), "it heals")
	assert_false(CapitalData.uses_gates(SCOUT))
	assert_false(cap.can_open_jump_point())
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity() - cap.global_basis.z * 200.0)
	await _fly(4.0)
	assert_gt((cap.linear_velocity - main.world.rest_velocity()).dot(-cap.global_basis.z), 50.0, "it goes ahead")
	assert_eq(cap.find_children("*", "Light3D", true, false).size(), 0, "no lamp, under thrust either")
	assert_eq(cap.find_children("*", "GPUParticles3D", true, false).size(), 0, "no exhaust")
	assert_null(CapitalPlumes.of(cap))


func test_its_bolts_strike_what_is_ahead_however_it_lies() -> void:
	var cap: CapitalShip = _spawn(SCOUT, SHADOWS, Vector3(0.0, 0.0, -3000.0))
	if cap == null:
		return
	var shots: Array[int] = [0]
	CapitalGuns.of(main.world).shot_fired.connect(func(_at: Vector3, weapon: String, _id: int) -> void: shots[0] += 1 if weapon == BOLT else 0)
	for at: Vector3 in [Vector3(0.0, 0.0, -2500.0), Vector3(900.0, 0.0, -2500.0)]:  # dead ahead, then about 20 degrees off its bow
		var enemy: CapitalShip = _target(Vector3(0.0, 0.0, -3000.0) + at)
		if enemy == null:
			return
		enemy.global_basis = enemy.global_basis.rotated(enemy.global_basis.y.normalized(), PI / 2.0)  # its flank to the scout
		SimCore.touch_moved(enemy)
		enemy.set_course(-enemy.global_basis.z, main.world.rest_velocity())
		var hull: HullHealth = enemy.damageable.hull
		shots[0] = 0
		await _fly(8.0)
		assert_gt(shots[0], 50, "a stream of bolts at %s" % at)
		assert_lt(hull.hp, hull.max_hp, "and they strike it")
		enemy.queue_free()
		await _fly(1.0)
	assert_eq(cap.damageable.hull.hp, cap.damageable.hull.max_hp, "none strikes itself")


func test_a_computer_pilots_gun_reaches_no_further_than_30_degrees() -> void:
	var cap: CapitalShip = _spawn(SCOUT, SHADOWS, Vector3(0.0, 0.0, -3000.0))
	if cap == null:
		return
	var shots: Array[int] = [0]
	CapitalGuns.of(main.world).shot_fired.connect(func(_at: Vector3, weapon: String, _id: int) -> void: shots[0] += 1 if weapon == BOLT else 0)
	for off: float in [180.0, 36.0, -36.0, 25.0]:
		var way: Vector3 = Vector3.FORWARD.rotated(Vector3.UP, deg_to_rad(off))
		var enemy: CapitalShip = _target(Vector3(0.0, 0.0, -3080.0) + 2000.0 * way)
		cap.set_course(-main.ship.global_basis.z, main.world.rest_velocity())
		shots[0] = 0
		await _fly(4.0)
		if absf(off) > 30.0:
			assert_eq(shots[0], 0, "%d degrees off its bow" % off)
			assert_eq(enemy.damageable.hull.hp, enemy.damageable.hull.max_hp)
		else:
			assert_gt(shots[0], 20, "%d degrees off its bow" % off)
		enemy.queue_free()
		await _fly(0.5)


func test_it_blows_up_whole_and_leaves_no_pieces() -> void:
	var cap: CapitalShip = _spawn(SCOUT, SHADOWS, Vector3(0.0, 0.0, -6000.0))
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.scuttle(), "disabled, it blows up instead of drifting")
	await wait_physics_frames(3)
	assert_true(cap.damageable.hull.destroyed)
	var wrecks: CapitalWrecks = CapitalWrecks.of(main.world)
	assert_eq(wrecks.playing().size(), 1)
	if wrecks.playing().is_empty():
		return
	await _fly(wrecks.playing()[0].plan.span_s() + 1.5)
	assert_eq([wrecks.chunk_count(), wrecks.playing().size()], [0, 0])
