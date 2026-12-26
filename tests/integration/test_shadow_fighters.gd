extends GutTest
## A battlecrab's fighters (`SkinBays`) in the real main scene: they leave through its skin for an enemy and come home the same way.

const CRAB: StringName = &"shadow_battlecrab"
const FIGHTER: StringName = &"shadow_fighter"
const SHADOWS: StringName = &"shadows"
const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _steps_backup: int = 8
var _tier_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_steps_backup = Engine.max_physics_steps_per_frame
	_tier_backup = Settings.get_value(&"tier_radius_m")
	Settings.set_value(&"tier_radius_m", 60000.0)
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
	Engine.time_scale = 1.0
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


# Far from the station, which is hostile to the Shadows, at `at` from there.
func _spawn(type: StringName, faction: StringName, at: Vector3, brain: bool) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(-60000.0, 0.0, 0.0) + at), Basis.IDENTITY)
		if not brain:
			cap.set_course(Vector3.FORWARD, rest)
	return cap


# A crab with its six fighters aboard.
func _crab(type: StringName = CRAB, brain: bool = false) -> CapitalShip:
	var cap: CapitalShip = _spawn(type, SHADOWS, Vector3.ZERO, brain)
	if cap != null:
		assert_eq(cap.hangar.stock_from_loadout(), 6)
		cap.hangar.prepare_pool()
	return cap


# A hostile that holds its fire and cannot die.
func _enemy(at: Vector3) -> CapitalShip:
	var cap: CapitalShip = _spawn(&"ea_hyperion", Factions.EARTH_ALLIANCE, at, false)
	if cap != null:
		cap.damageable.invulnerable = true
		CapitalGuns.of(main.world).hold(cap, true)
		CapitalBeams.of(main.world).hold(cap, true)
	return cap


func test_they_leave_through_its_skin_for_an_enemy_and_come_home_unhurt() -> void:
	for type: StringName in [CRAB, &"shadow_battlecrab_2000"] as Array[StringName]:
		var cap: CapitalShip = _crab(type)
		var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
		if cap == null or enemy == null:
			return
		CapitalBeams.of(main.world).hold(cap, true)
		var let_go: Array[float] = []
		cap.hangar.launched.connect(func(craft: Ship) -> void: let_go.append((cap.global_transform.affine_inverse() * craft.global_position).y))
		await _fly(60.0, func() -> bool: return cap.hangar.out_count() == 6 and not cap.hangar.is_launching())
		assert_eq([cap.hangar.out_count(), let_go.size()], [6, 6], "%s: its brain saw the enemy and its hangar sent them" % type)
		var skin_y: float = cap.hangar.cradles.positions[0].y - cap.hangar.cradles.run_in_m[0]
		for y: float in let_go:
			assert_lt(y, skin_y - 23.0, "let go with its tail out of the skin")
		assert_eq(cap.damageable.hull.fraction(), 1.0)
		var crew: Array[Combatant] = []
		for entry: Dictionary in cap.hangar.craft_out():
			crew.append(entry["combatant"])
			assert_eq((entry["combatant"] as Combatant).faction, SHADOWS)
		cap.hangar.auto = false
		enemy.leave_play()
		cap.hangar.recall_all()
		var least: Array[float] = [1.0]
		var t0: float = SimClock.now()
		await _fly(200.0, func() -> bool:
			for c: Combatant in crew:
				least[0] = minf(least[0], c.damageable.hull.fraction())
			return cap.hangar.out_count() == 0)
		gut.p("%s: home after %.0f s" % [type, SimClock.now() - t0])
		assert_eq([cap.hangar.out_count(), int(cap.hangar.stock[FIGHTER])], [0, 6], "all aboard again")
		assert_eq([least[0], cap.damageable.hull.fraction()], [1.0, 1.0], "nobody touched anything")
		cap.leave_play()
