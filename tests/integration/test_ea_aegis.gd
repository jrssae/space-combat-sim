extends GutTest
## The Aegis defense platform (400 m) in the real main scene, on its generated asset: it spawns on its post with the Warlock's weapons and no
## crew; it opens fire on every side by itself, its pods turning round their studs until their tubes look at the target; a push does not move it
## for long; with its three heat exchangers gone its reactor blows a minute later, which the target display counts down; the console starts that
## too; the sandbox scenario has it.

const PLATFORM: StringName = &"ea_aegis"
const WARLOCK: StringName = &"ea_warlock"
const TARGET: StringName = &"ea_omega"  # big enough to outlast the whole round
const SCENARIO: String = "res://data/scenarios/ea_aegis_post.json"
const EXCHANGERS: Array[String] = ["exchanger_1", "exchanger_2", "exchanger_3"]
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
	var made: CapitalShip = CapitalShip.create(PLATFORM, Factions.EARTH_ALLIANCE, "AEGIS", main.world.rest_velocity())
	assert_not_null(made, "%s is generated (scripts/gen_assets.sh)" % PLATFORM)
	if made != null:
		made.tier_exempt = true  # a real body, this far from the player
		main.world.spawn(made, main.world.to_universe(Vector3(0.0, FAR_M, 0.0)))
	return made


# A raider ship at `at` in the platform's frame that holds still and fires at nothing.
func _visitor(platform: CapitalShip, at: Vector3, type: StringName = TARGET) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.RAIDERS, "VISITOR", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(platform.to_global(at)))
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold_interceptors(cap, true)
	return cap


func _guns_of(platform: CapitalShip, kind: String) -> Array[Dictionary]:
	var guns: CapitalGuns = CapitalGuns.of(main.world)
	var out: Array[Dictionary] = []
	for index: int in guns.mounts_of(platform):
		if str(guns.mount_entry(index)["kind"]) == kind:
			out.append(guns.state(index))
	return out


# Puts `visitor` at rest, `way` off the platform's post.
func _put(platform: CapitalShip, visitor: CapitalShip, way: Vector3) -> void:
	visitor.global_position = main.world.universe_to_local(platform.post.place) + platform.post.lies * way
	visitor.linear_velocity = main.world.rest_velocity()
	visitor.reset_physics_interpolation()
	SimCore.touch_moved(visitor)


func _lose(platform: CapitalShip, sections: Array) -> void:
	for name: String in sections:
		platform.damage.hit_part(name, 1.0e6)


func test_it_spawns_on_its_post_with_the_warlocks_weapons_and_no_crew() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	assert_not_null(platform.post)
	assert_eq([platform.faction, platform.spec.hull_max, platform.damage.sections.size()], [Factions.EARTH_ALLIANCE, 10000.0, 10])
	assert_almost_eq(2.0 * platform.half_extents().x, 348.0, 3.0, "400 m through the tips of its three heat exchangers is 348 m wide")
	var count: Dictionary = {}
	for raw: Dictionary in platform.hardpoints()["weapons"]:
		var weapon: String = str(raw["weapon"])
		count[weapon] = int(count.get(weapon, 0)) + 1
		var spec: WeaponSpec = load("res://assets/weapons/%s.tres" % weapon)
		assert_eq(BeamMounts.damage_scale(PLATFORM, spec), BeamMounts.damage_scale(WARLOCK, spec), "%s does the Warlock's damage" % weapon)
	assert_eq(count, {"ea_particle_cannon_heavy": 1, "ea_plasma_medium": 3, "ea_torpedo": 2})
	assert_eq(CapitalGuns.of(main.world).tubes.of(platform).x, 4, "tubes")
	assert_eq(CapitalGuns.of(main.world).tubes.rounds(platform), PackedInt32Array([40]), "rounds")
	assert_eq((platform.hardpoints().get("bays", []) as Array).size(), 0)
	assert_eq(platform.gun_pairs.size(), 10, "three turrets and two pods, each with its housing")
	for pair: CapitalGunPair in platform.gun_pairs:
		if pair.mount.begins_with("torpedoes"):
			for part: MeshInstance3D in pair.visual_pivot.find_children("*", "MeshInstance3D", true, false):
				assert_gt(part.visibility_range_end, 50000.0, "a pod is a part of its outline far away too")
	assert_false(FreeFlightShips.has(PLATFORM), "nobody flies it")


func test_it_opens_fire_on_every_side_and_never_touches_itself() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var visitor: CapitalShip = _visitor(platform, Vector3(0.0, 0.0, -3000.0))
	visitor.damageable.invulnerable = false
	for way: Vector3 in [Vector3(0.0, 0.0, -3000.0), Vector3(2900.0, -300.0, 500.0), Vector3(100.0, 0.0, 3000.0), Vector3(-200.0, -3000.0, 0.0)]:
		_put(platform, visitor, way)
		await _fly(1.0)
		var before: float = visitor.damage.hull_hp
		await _fly(40.0, func() -> bool: return visitor.damage.hull_hp < before - 600.0)
		assert_lt(visitor.damage.hull_hp, before - 600.0, "the big gun and the rest reach it at %s" % way)
	assert_eq(platform.damage.hull_fraction(), 1.0, "its own hull is untouched")
	assert_lt(platform.post.off_m(), 1.0, "and it stayed where it was")


func test_its_pods_turn_round_to_a_target_behind_and_fire_once_laid() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	platform.set_physics_process(false)
	_visitor(platform, Vector3(0.0, -400.0, 4000.0))
	var turned: Array[float] = [0.0]
	var early: Array[bool] = [false]
	var before: int = CapitalGuns.of(main.world).missiles_in_flight()
	await _fly(20.0, func() -> bool:
		for pod: Dictionary in _guns_of(platform, "missile"):
			turned[0] = maxf(turned[0], absf(float(pod["azimuth"])))
		if CapitalGuns.of(main.world).missiles_in_flight() > before:
			early[0] = turned[0] < deg_to_rad(20.0)
			return true
		return false)
	assert_gt(CapitalGuns.of(main.world).missiles_in_flight(), before, "a torpedo is on its way")
	assert_gt(turned[0], deg_to_rad(20.0), "the pods turned on their studs")
	assert_false(early[0], "and nothing left before they had")


func test_a_push_and_a_spin_do_not_move_it_for_long() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var lies: Basis = platform.global_basis
	platform.linear_velocity += Vector3(6.0, 3.0, -4.0)
	platform.angular_velocity += Vector3(0.05, 0.1, 0.0)
	var worst: Array[float] = [0.0]
	await _fly(6.0, func() -> bool:
		worst[0] = maxf(worst[0], platform.post.off_m())
		return false)
	assert_gt(worst[0], 5.0, "it was pushed off")
	await _fly(150.0, func() -> bool: return platform.post.off_m() < 1.0 and platform.linear_velocity.distance_to(main.world.rest_velocity()) < 0.1)
	assert_lt(platform.post.off_m(), 1.0, "and comes back")
	await _fly(20.0, func() -> bool: return platform.global_basis.get_rotation_quaternion().angle_to(lies.get_rotation_quaternion()) < deg_to_rad(2.0))
	assert_lt(platform.global_basis.get_rotation_quaternion().angle_to(lies.get_rotation_quaternion()), deg_to_rad(2.0), "lying as it lay")


func test_a_minute_after_its_last_heat_exchanger_it_blows() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var heat: CapitalOverheat = CapitalOverheat.of(platform)
	_lose(platform, EXCHANGERS.slice(0, 2))
	await wait_physics_frames(2)
	assert_eq([heat.working(), heat.is_running(), platform.targetable.to_target_info().warning], [1, false, ""], "one still cools it")
	_lose(platform, EXCHANGERS.slice(2))
	await wait_physics_frames(2)
	assert_true(heat.is_running())
	assert_false(platform.damage.is_disabled or platform.damage.is_destroyed, "it still fights")
	assert_eq(platform.targetable.to_target_info().warning, "OVERHEATING 60 S")
	await _fly(58.0)
	assert_false(platform.damage.is_destroyed, "not yet")
	assert_between(heat.left_s(), 0.5, 2.5)
	assert_gt(heat.heat(), 0.95)
	await _fly(4.0, func() -> bool: return not is_instance_valid(platform) or platform.damage.is_destroyed)
	assert_true(not is_instance_valid(platform) or platform.damage.is_destroyed, "its reactor blew")


func test_a_repair_cools_it_and_a_wreck_never_starts() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	var heat: CapitalOverheat = CapitalOverheat.of(platform)
	_lose(platform, EXCHANGERS)
	assert_true(heat.is_running())
	platform.damageable.restore()
	assert_false(heat.is_running(), "repaired, it runs cool")
	assert_eq(heat.working(), 3)
	platform.damage.hit_part("collar", 1.0e6)  # its command center: a hulk
	assert_true(platform.is_hulk())
	_lose(platform, EXCHANGERS)
	assert_false(heat.is_running(), "a dead reactor needs no cooling")
	assert_false(heat.start())


func test_the_console_starts_the_countdown() -> void:
	var platform: CapitalShip = _platform()
	if platform == null:
		return
	await wait_physics_frames(3)
	for result: ConsoleResult in DebugConsole.registry.execute("platform overheat aegis"):
		assert_true(result.ok, result.error)
	assert_true(CapitalOverheat.of(platform).is_running())
	assert_almost_eq(CapitalOverheat.of(platform).left_s(), 60.0, 0.1)
	for result: ConsoleResult in DebugConsole.registry.execute("platform overheat aegis"):
		assert_false(result.ok, "it does already")


func test_the_sandbox_has_its_platform() -> void:
	var read: Dictionary = ScenarioLoader.load(SCENARIO)
	assert_true(read["ok"], str(read.get("error", "")))
	assert_eq(str((read["platforms"] as Array)[0]["entry"]["type"]), String(PLATFORM))
	assert_eq((read["capitals"] as Array).size(), 1)
