extends GutTest
## The Narn defense platform (100 m over its crescent) in the real main scene, on its generated assets: its gun house turns onto a warship on
## any side with two heavy lasers while the hull stays as it lies, and leans only for one high or low; its missiles leave backward, swing
## round, and speed up; each round fired is gone from its model and none comes back; it takes warships first; the crescent goes round by itself.

const PLATFORM: StringName = &"narn_defense_platform"
const LASER: String = "narn_heavy_laser"
const MISSILE: String = "narn_tactical_missile"
const ROCKET: String = "narn_rocket"
const TARGET: StringName = &"ea_omega"  # big enough to outlast the whole round
const SCENARIO: String = "res://data/scenarios/narn_defense.json"
const FAR_M: float = 60000.0  # off the player and Babylon 5
const SPEED_UP: float = 4.0

var main: Main
var _rate: int = 60
var _scale: float = 1.0
var _steps: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate = Engine.physics_ticks_per_second
	_scale = Engine.time_scale
	_steps = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_pace(1.0)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _pace(speed_up: float) -> void:
	Engine.physics_ticks_per_second = _rate if speed_up == 1.0 else roundi(60.0 * speed_up)
	Engine.time_scale = _scale if speed_up == 1.0 else speed_up
	Engine.max_physics_steps_per_frame = maxi(_steps, roundi(speed_up))


func _fly(seconds: float, done: Callable = Callable()) -> void:
	_pace(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_pace(1.0)


func _platform() -> CapitalShip:
	var made: CapitalShip = CapitalShip.create(PLATFORM, &"narn", "PLATFORM", main.world.rest_velocity())
	assert_not_null(made, "%s is generated (scripts/gen_assets.sh)" % PLATFORM)
	if made != null:
		made.tier_exempt = true  # a real body, this far from the player
		main.world.spawn(made, main.world.to_universe(Vector3(0.0, FAR_M, 0.0)))
	return made


# A raider ship at `at` in the platform's frame that holds still and fires at nothing.
func _visitor(platform: CapitalShip, at: Vector3, type: StringName = TARGET) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.RAIDERS, "VISITOR", main.world.rest_velocity())
	cap.tier_exempt = true
	main.world.spawn(cap, main.world.to_universe(platform.to_global(at)))
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold_interceptors(cap, true)
	return cap


# A raider fighter that drifts at `mps` along the platform's x axis from `at` in its frame.
func _fighter(platform: CapitalShip, at: Vector3, mps: float) -> Combatant:
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/raider_delta_v.tres") as ShipSpec, main.world, main.projectiles, {
			ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_DISPLAY_NAME: "Runner"})
	main.world.spawn(c.ship, main.world.to_universe(platform.to_global(at)))
	c.ship.linear_velocity = main.world.rest_velocity() + platform.global_basis.x * mps
	c.damageable.hull.max_hp = 1.0e5
	c.damageable.hull.hp = 1.0e5
	return c


# The model on its mount: the gun house, or the crescent on it.
func _model(platform: CapitalShip, crest: bool) -> CapitalGunPair:
	for pair: CapitalGunPair in platform.gun_pairs:
		if (pair is CapitalGunCrest) == crest:
			return pair
	return null


# The index of the gun rows' mount for `weapon` on `platform`; -1 for none.
func _mount(platform: CapitalShip, weapon: String) -> int:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	for k: int in guns.mounts_of(platform):
		if str(guns.mount_entry(k)["weapon"]) == weapon:
			return k
	return -1


# Where the rounds of `weapon` in flight are (World), by the instance each is drawn in.
func _flying(weapon: String) -> PackedVector3Array:
	var out := PackedVector3Array()
	var rows: PackedFloat32Array = SimCore.for_tree(get_tree()).core.bolt_transforms(BoltMesh.look_for(WeaponSpec.of_weapon(StringName(weapon))),
			1.0, 1.0, Basis.IDENTITY, 0, 0.0)
	for k: int in rows.size() / 12:
		out.append(Vector3(rows[12 * k + 3], rows[12 * k + 7], rows[12 * k + 11]))
	return out


# How many of the rounds its model holds are shown.
func _shown(platform: CapitalShip, cut: String) -> int:
	var count: int = 0
	for part: MeshInstance3D in _model(platform, false).visual_pivot.find_children("%s*" % cut, "MeshInstance3D", true, false):
		count += int(part.visible)
	return count


func _put(visitor: CapitalShip, platform: CapitalShip, way: Vector3) -> void:
	visitor.global_position = main.world.universe_to_local(platform.post.place) + platform.post.lies * way
	visitor.linear_velocity = main.world.rest_velocity()
	visitor.reset_physics_interpolation()
	SimCore.touch_moved(visitor)


func test_it_spawns_on_its_post_with_all_its_weapons_on_one_gun_house() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	assert_not_null(platform.post)
	assert_eq([platform.faction, platform.capital_class], [&"narn", &"platform"])
	assert_eq(platform.spec.hull_max, 12000.0)
	assert_eq(platform.damage.sections.size(), 3)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	assert_eq(guns.mounts_of(platform).size(), 2, "two launchers, and the housing is no weapon")
	assert_eq(CapitalBeams.of(main.world).beams_of(platform).size(), 2)
	assert_eq(guns.tubes.rounds(platform), PackedInt32Array([16, 10]))
	assert_eq([_shown(platform, "Missile"), _shown(platform, "Rocket")], [16, 10])
	assert_almost_eq(WeaponSpec.of_weapon(&"narn_tactical_missile").damage, 2.0 * 150.0 * 0.71, 0.5, "twice a Hyperion torpedo at the target")
	assert_false(FreeFlightShips.has(PLATFORM), "nobody flies it")


func test_the_crescent_goes_round_by_itself() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var crest: CapitalGunPair = _model(platform, true)
	var from: float = crest.angle
	var t0: float = SimClock.now()
	await _fly(4.0)
	assert_almost_eq(rad_to_deg(angle_difference(from, crest.angle)), 3.0 * (SimClock.now() - t0), 0.3)
	assert_almost_eq(platform.global_basis.get_rotation_quaternion().angle_to(platform.post.lies.get_rotation_quaternion()), 0.0, 0.001)
	assert_lt(platform.post.off_m(), 0.5, "and pushes nothing")


func test_its_lasers_turn_onto_a_warship_on_every_side_and_the_hull_leans_only_for_one_high_or_low() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var visitor: CapitalShip = _visitor(platform, Vector3(0.0, 0.0, -3000.0))
	CapitalGuns.of(main.world).tubes.put(platform, PackedInt32Array([0, 0]))
	var ends: Array = []
	for way: Vector3 in [Vector3(0.0, 0.0, -3000.0), Vector3(-2800.0, 100.0, 900.0), Vector3(300.0, 2600.0, -900.0), Vector3(-200.0, -2900.0, 300.0)]:
		_put(visitor, platform, way)
		await _fly(1.0)
		var before: float = visitor.damage.hull_fraction()
		var t0: float = SimClock.now()
		await _fly(60.0, func() -> bool: return visitor.damage.hull_fraction() < before - 0.005)
		var leans: float = rad_to_deg(platform.global_basis.y.angle_to(platform.post.lies.y))
		ends.append([way, SimClock.now() - t0, leans])
		assert_lt(visitor.damage.hull_fraction(), before - 0.005, "at %s" % way)
		if absf(way.y) < 200.0:
			assert_lt(leans, 1.0, "level: only the gun house turns")
		else:
			assert_gt(leans, 40.0, "high or low: the hull leans")
	assert_eq(platform.damage.hull_fraction(), 1.0, "its own hull is untouched")
	assert_lt(platform.post.off_m(), 1.0, "and it stayed where it was")
	gut.p("way, s to hit, lean deg: %s" % [ends])


func test_its_missiles_leave_backward_swing_round_and_speed_up() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	CapitalBeams.of(main.world).hold(platform, true)
	guns.tubes.put(platform, PackedInt32Array([16, 0]))
	guns.reset_stats()
	var visitor: CapitalShip = _visitor(platform, Vector3(0.0, 0.0, -3500.0))
	for t: int in 1200:
		if guns.missiles_in_flight() > 0:
			break
		await wait_physics_frames(1)
	var toward: Vector3 = platform.global_position.direction_to(visitor.global_position)
	await wait_physics_frames(3)
	var speeds: Array[float] = []
	var ways: Array[float] = []
	for k: int in 4:
		var at: Vector3 = _flying(MISSILE)[0]
		var t0: float = SimClock.now()
		await wait_physics_frames(6)
		var v: Vector3 = (_flying(MISSILE)[0] - at) / (SimClock.now() - t0) - main.world.rest_velocity()
		speeds.append(v.length())
		ways.append(v.normalized().dot(toward))
		await wait_physics_frames(110)
	gut.p("speeds %s, toward the target %s" % [speeds, ways])
	assert_lt(ways[0], -0.8, "it leaves away from its target")
	assert_gt(ways[3], 0.9, "and comes round to it")
	assert_between(speeds[0], 45.0, 65.0, "slow at first")
	assert_gt(speeds[3], 220.0, "then fast")
	var before: float = visitor.damage.hull_fraction()
	await _fly(30.0, func() -> bool: return visitor.damage.hull_fraction() < before)
	assert_lt(visitor.damage.hull_fraction(), before, "and hits")
	assert_eq(platform.damage.hull_fraction(), 1.0)


func test_every_round_fired_is_gone_for_good() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	CapitalBeams.of(main.world).hold(platform, true)
	guns.reset_stats()
	_visitor(platform, Vector3(1000.0, 0.0, -1800.0)).damageable.invulnerable = true
	await _fly(20.0, func() -> bool: return guns.missiles_launched >= 6)
	var left: PackedInt32Array = guns.tubes.rounds(platform)
	assert_lt(left[0], 16)
	assert_lt(left[1], 10)
	assert_eq([_shown(platform, "Missile"), _shown(platform, "Rocket")], [left[0], left[1]])
	await _fly(60.0, func() -> bool: return guns.missiles_launched >= 26)
	await _fly(20.0)
	assert_eq(guns.missiles_launched, 26, "all it has, and no more")
	assert_eq([_shown(platform, "Missile"), _shown(platform, "Rocket")], [0, 0])


func test_it_takes_a_fighter_only_while_no_warship_is_in_reach() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var runner: Combatant = _fighter(platform, Vector3(-300.0, 100.0, -1500.0), 20.0)
	await _fly(25.0, func() -> bool: return runner.damageable.hull.hp < 1.0e5)
	assert_lt(runner.damageable.hull.hp, 1.0e5, "it shoots at the fighter")
	assert_eq(guns.tubes.rounds(platform)[1], 10, "with no rocket, which could not follow it")
	var visitor: CapitalShip = _visitor(platform, Vector3(0.0, 0.0, 2800.0))
	await _fly(25.0, func() -> bool: return visitor.damage.hull_fraction() < 1.0)
	assert_lt(visitor.damage.hull_fraction(), 1.0, "it turns to the warship")
	await _fly(3.0)
	var target: int = int(guns.state(_mount(platform, MISSILE)).get("target_id", 0))
	assert_true(target == 0 or target == visitor.get_instance_id(), "and leaves the fighter")


func test_its_sandbox_loads() -> void:
	var read: Dictionary = ScenarioLoader.load(SCENARIO)
	assert_true(read["ok"], str(read.get("error", "")))
	assert_eq((read["platforms"] as Array).size(), 1)
	assert_eq((read["capitals"] as Array).size(), 2)
