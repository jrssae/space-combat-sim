extends GutTest
## The Warlock-class destroyer (1 992 m) in the real main scene, on its generated assets: it spawns from its catalog entry with the
## approved gun plan on the model's 36 turrets, its two bow cannons and its two torpedo pods, carries twelve Starfuries, flies on its
## six plume engines at 7 m/s2 and opens its own jump point.

const WARLOCK: StringName = &"ea_warlock"
const AHEAD_MPS2: float = 7.0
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
	Settings.set_value(&"tier_radius_m", 30000.0)  # the ship here a real body
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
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


# The Warlock `ahead_m` along the player's nose, its bow along the player's, holding still.
func _spawn(ahead_m: float) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(WARLOCK, Factions.EARTH_ALLIANCE, "EAS Warlock", rest)
	assert_not_null(cap, "the Warlock is generated (scripts/gen_assets.sh)")
	if cap == null:
		return null
	var nose: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - nose.z * ahead_m), nose)
	cap.set_course(-nose.z, rest)
	return cap


func test_it_spawns_from_its_catalog_entry_with_the_gun_plan_on_the_models_turrets() -> void:
	var cap: CapitalShip = _spawn(6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_eq(cap.faction, Factions.EARTH_ALLIANCE)
	assert_eq(cap.capital_class, &"dreadnought")
	assert_eq(cap.spec.hull_max, float(CapitalData.hull_entry(String(WARLOCK))["hull"]), "the loadout's hull points")
	assert_eq(cap.damageable.hull.max_hp, cap.spec.hull_max)
	assert_eq(cap.spec.propulsion, CapitalPropulsion.REACTION)
	assert_eq(CapitalPropulsion.main_count(cap.layout), 8, "six engines, the two on the middle line listed on both sides")
	assert_eq(cap.damage.sections.size(), 11, "its eleven sections take damage")
	assert_eq([cap.linear_damp_mode, cap.linear_damp, cap.angular_damp], [RigidBody3D.DAMP_MODE_REPLACE, 0.0, 0.0], "no damping")
	assert_true(cap.can_open_jump_point(), "it opens its own points")
	assert_true(cap.surfaces_held())
	var count: Dictionary = {}
	for m: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), WARLOCK):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
	assert_eq(count, {"ea_railgun": 6, "ea_plasma_medium": 6, "ea_particle_cannon_light": 12, "ea_torpedo": 2},
			"twelve big turrets, twelve small cannons and a torpedo pod a side")
	assert_eq(BeamMounts.of_hardpoints(cap.hardpoints(), WARLOCK).size(), 2, "the two drums over the launch bay")
	assert_eq(CapitalGunMounts.interceptors_of(cap.hardpoints(), WARLOCK).size(), 12, "twelve interceptor turrets")
	assert_true(MineLayers.of_hardpoints(cap.hardpoints(), WARLOCK).is_empty(), "no mines")
	assert_eq(cap.hangar.stock_from_loadout(), 14, "twelve Starfuries and two shuttles")
	var turning: int = 0
	var floors: int = 0
	for entry: Dictionary in cap.hardpoints().get("weapons", []):
		if not CapitalGunArcs.has_arc(entry):
			continue
		var arc: Dictionary = CapitalGunArcs.of_entry(entry)["arc"]
		var faces: Array = entry["forward"]
		turning += 1
		assert_almost_eq((arc["rest"] as Vector3).dot(Vector3(faces[0], faces[1], faces[2])), 1.0, 1e-4, "%s rests as the model has it" % entry["name"])
		var low: PackedFloat64Array = arc["floor_deg"]
		floors += 1 if not low.is_empty() else 0
		assert_lte(low.size() / 2, 12, "%s: no more floor points than a mount holds" % entry["name"])
	assert_eq(turning, 36, "every turret turns through its own arc")
	assert_gt(floors, 12, "and most of them have hull beside them their barrels stay over")


func test_it_pushes_ahead_at_seven_meters_a_second_squared() -> void:
	var cap: CapitalShip = _spawn(6000.0)
	if cap == null:
		return
	var rest: Vector3 = main.world.rest_velocity()
	var bow: Vector3 = -cap.global_basis.z
	cap.linear_velocity = rest
	cap.set_course(bow, rest + bow * 600.0)
	var at: Array[Vector2] = []
	var t0: float = SimClock.now()
	await _fly(25.0, func() -> bool:
		at.append(Vector2(SimClock.now() - t0, (cap.linear_velocity - rest).dot(bow)))
		return false)
	var a: Vector2 = at.filter(func(s: Vector2) -> bool: return s.x <= 5.0).back()  # the engines spun up
	var push: float = (at.back().y - a.y) / (at.back().x - a.x)
	assert_almost_eq(push, AHEAD_MPS2, 0.05 * AHEAD_MPS2, "%.2f m/s2 ahead" % push)
	assert_true(CapitalFlight.of(main.world).flown.has(cap), "the native step flew it")


func test_a_shot_of_its_bow_cannons_glows_where_it_strikes_and_lights_the_hulls() -> void:
	var cap: CapitalShip = _spawn(2000.0)
	var enemy: CapitalShip = CapitalShip.create(&"ea_nova", Factions.RAIDERS, "Target", main.world.rest_velocity())
	if cap == null or enemy == null:
		return
	var nose: Basis = main.ship.global_basis
	main.world.spawn(enemy, main.world.to_universe(main.ship.global_position - nose.z * 6000.0), nose.rotated(nose.y, 0.5 * PI))
	enemy.set_course(-enemy.global_basis.z, main.world.rest_velocity())
	enemy.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(enemy, true)
	var draw: BeamDraw = BeamDraw.of(main.world)
	var shown: Array[Vector3i] = [Vector3i.ZERO]  # the most of a frame: tubes, strikes, lights
	await _fly(30.0, func() -> bool:
		shown[0] = shown[0].max(Vector3i(draw.pulsed_shown, draw.strikes_shown, draw._lights.lit))
		return shown[0].y >= 2)
	assert_eq(shown[0], Vector3i(4, 2, 4), "two beams, each with its glow on the target and a light at both its ends")
