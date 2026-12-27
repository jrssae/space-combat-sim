extends GutTest
## A battlecrab's fighters (`SkinBays`, `PhaseFighters`) in the real main scene: they leave through its skin for an enemy and come home
## the same way; it waits for none of them when it goes: the near ones fade with it and are aboard, those without a ship fight on and
## fade away by themselves; and one it lost grows again and follows the others.

const CRAB: StringName = &"shadow_battlecrab"
const BIG: StringName = &"shadow_battlecrab_2000"
const COUNTS: Dictionary[StringName, int] = {CRAB: 6, &"shadow_battlecrab_1500": 12, BIG: 18}
const FIGHTER: StringName = &"shadow_fighter"
const SHADOWS: StringName = &"shadows"
const SPEED_UP: float = 4.0

var main: Main
var brains: CapitalBrains
var pool: ShipPool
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
	brains = CapitalBrains.of(main.world)
	pool = ShipPool.for_tree(get_tree())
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


# A crab with its fighters aboard.
func _crab(type: StringName = CRAB, brain: bool = false) -> CapitalShip:
	var cap: CapitalShip = _spawn(type, SHADOWS, Vector3.ZERO, brain)
	if cap != null:
		assert_eq(cap.hangar.stock_from_loadout(), COUNTS[type])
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


# Sends them all out, wave after wave, and waits until they fly free.
func _launch(cap: CapitalShip) -> Array[Combatant]:
	cap.hangar.auto = false
	var all: int = COUNTS[cap.type_id]
	for k: int in all / 6:
		assert_eq(cap.hangar.launch_wing(), 6)
	assert_eq(cap.hangar.launch_wing(), 0)
	await _fly(90.0, func() -> bool: return cap.hangar.out_count() == all and not cap.hangar.is_launching())
	var out: Array[Combatant] = []
	for entry: Dictionary in cap.hangar.craft_out():
		out.append(entry["combatant"])
	assert_eq(out.size(), all, "all are out")
	return out


func _in_play(crew: Array[Combatant]) -> int:
	return crew.filter(func(c: Combatant) -> bool: return c.ship.is_visible_in_tree()).size()


# How far here `craft`'s hull is drawn; -1 when it wears no Shadow skin.
func _drawn_phase(craft: Ship) -> float:
	for node: Node in craft.find_children("*", "MeshInstance3D", true, false):
		var shown := node as MeshInstance3D
		if shown.mesh == null or shown.mesh.get_surface_count() == 0:
			continue
		var skin := shown.mesh.surface_get_material(0) as ShaderMaterial
		if skin != null and skin.shader == ShadowSkinMaterial.SHADER:
			var phase: Variant = shown.get_instance_shader_parameter(ShadowSkinMaterial.PHASE)
			return float(phase) if phase != null else 1.0
	return -1.0


func _transit() -> PhaseTransit:
	return PhaseTransit.attach(main.world)


func _beaten(cap: CapitalShip, share: float) -> void:
	cap.damageable.hull.hp = share * cap.damageable.hull.max_hp
	cap.damage.hull_hp = share * cap.damage.hull_max
	SimCore.for_tree(get_tree()).core.note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)


func test_they_leave_through_its_skin_for_an_enemy_and_come_home_unhurt() -> void:
	for type: StringName in [CRAB, BIG] as Array[StringName]:
		var cap: CapitalShip = _crab(type)
		var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
		if cap == null or enemy == null:
			return
		CapitalBeams.of(main.world).hold(cap, true)
		var let_go: Array[float] = []
		var t0: float = SimClock.now()
		cap.hangar.launched.connect(func(craft: Ship) -> void: let_go.append((cap.global_transform.affine_inverse() * craft.global_position).y))
		await _fly(90.0, func() -> bool: return cap.hangar.out_count() == COUNTS[type] and not cap.hangar.is_launching())
		assert_eq([cap.hangar.out_count(), let_go.size(), cap.hangar.wings_out], [COUNTS[type], COUNTS[type], COUNTS[type] / 6], "%s: its brain saw the enemy and its hangar sent them wave by wave" % type)
		gut.p("%s: all out after %.0f s" % [type, SimClock.now() - t0])
		var skin_y: float = cap.hangar.cradles.positions[0].y - cap.hangar.cradles.run_in_m[0]
		for y: float in let_go:
			assert_lt(y, skin_y - 23.0, "let go with its tail out of the skin")
		assert_eq(cap.damageable.hull.fraction(), 1.0)
		var crew: Array[Combatant] = []
		for entry: Dictionary in cap.hangar.craft_out():
			crew.append(entry["combatant"])
			assert_eq((entry["combatant"] as Combatant).faction, SHADOWS)
		enemy.leave_play()
		await _comes_home(cap, crew, str(type))
		cap.leave_play()


# Calls them all home: none shares its way in with another, and none is touched.
func _comes_home(cap: CapitalShip, crew: Array[Combatant], what: String) -> void:
	cap.hangar.auto = false
	var least: Array[float] = [1.0]
	var most: Array[int] = [0]
	var t0: float = SimClock.now()
	await _fly(200.0, func() -> bool:
		if not cap.hangar.recalling:
			cap.hangar.recall_all()  # its brain still counted the enemy that has just gone
		for c: Combatant in crew:
			least[0] = minf(least[0], c.damageable.hull.fraction())
		for entry: Dictionary in cap.hangar.held_entries():
			if bool(entry["returning"]) and bool(entry["flying"]):
				most[0] = maxi(most[0], cap.hangar.flying_at(int(entry["cradle"])))
		return cap.hangar.out_count() == 0)
	var took_s: float = SimClock.now() - t0
	gut.p("%s: home after %.0f s" % [what, took_s])
	assert_eq([cap.hangar.out_count(), int(cap.hangar.stock.get(FIGHTER, 0))], [0, COUNTS[cap.type_id]], "%s: all aboard again" % what)
	assert_eq([least[0], cap.damageable.hull.fraction()], [1.0, 1.0], "%s: nobody touched anything" % what)
	assert_eq(most[0], 1, "%s: a way in is one craft's alone" % what)
	assert_lt(took_s, 150.0, what)


func test_called_home_at_any_moment_no_two_meet(after_s: float = use_parameters([1.5, 10.0])) -> void:
	var cap: CapitalShip = _crab(BIG)
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
	if cap == null or enemy == null:
		return
	CapitalBeams.of(main.world).hold(cap, true)
	var crew: Array[Combatant] = await _launch(cap)
	await _fly(after_s)
	enemy.leave_play()
	await _comes_home(cap, crew, "%.1f s after the last was out" % after_s)


func test_it_goes_at_once_with_those_near_it_whatever_they_are_at(called_home: bool = use_parameters([false, true])) -> void:
	var cap: CapitalShip = _crab(BIG)
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -30000.0))  # too far off to get away from first
	if cap == null or enemy == null:
		return
	var crew: Array[Combatant] = await _launch(cap)
	for c: Combatant in crew:
		c.damageable.invulnerable = true
	for k: int in 5:
		crew[k].ship.reset_to(Transform3D(Basis.IDENTITY, cap.global_position + Vector3(1000.0 * k, 0.0, 9000.0)))
	if called_home:
		cap.hangar.recall_all()
		await _fly(60.0, func() -> bool: return cap.hangar.held_entries().any(func(e: Dictionary) -> bool: return not bool(e["flying"])))
		assert_gt(cap.hangar.held_entries().size(), 0, "one is at its skin")
	var aboard: int = int(cap.hangar.stock.get(FIGHTER, 0))
	cap.release_helm()
	_beaten(cap, 0.25)
	var t0: float = SimClock.now()
	var seen: Dictionary = {"formed": 0, "with": 0, "differ": 0.0, "covered": 0, "fired": false}
	await _fly(20.0, func() -> bool:
		var transit: PhaseTransit = _transit()
		if transit.stage_of(cap) == PhaseTransit.Stage.RETREAT:
			for c: Combatant in crew:
				var pilot: AiPilot = WingBriefing.pilot_of(c)
				seen["formed"] += 1 if pilot != null and pilot.context.order == AiContext.Order.FORM_ON_ME else 0
		elif transit.stage_of(cap) == PhaseTransit.Stage.OUT:
			var along: Array[Ship] = transit.fighters._along(cap)
			seen["with"] = maxi(seen["with"], along.size())
			for craft: Ship in along:
				seen["fired"] = seen["fired"] or craft.get_combat_command().fire
				seen["differ"] = maxf(seen["differ"], absf(_drawn_phase(craft) - transit.phase_of(cap)))
				if transit.is_covered(cap):
					seen["covered"] += 1 if craft.inside_station and craft.collision_layer == 0 else -1000
		return not cap.visible)
	var took_s: float = SimClock.now() - t0
	var left: int = _in_play(crew)
	gut.p("gone %.1f s after it was beaten, %d with it, %d aboard before, %d left" % [took_s, seen["with"], aboard, left])
	assert_false(cap.visible, "gone")
	assert_lt(took_s, 7.0, "it waited for nobody")
	assert_eq(seen["formed"], 0, "nobody was told to form up")
	assert_gt(int(seen["with"]), 0)
	assert_eq(seen["differ"], 0.0, "those near fade in step with it")
	assert_gt(int(seen["covered"]), 0, "and nothing can hit them once it is covered")
	assert_false(seen["fired"], "they hold their fire")
	assert_eq(int(cap.hangar.stock[FIGHTER]), aboard + int(seen["with"]), "aboard")
	assert_eq(left, COUNTS[BIG] - aboard - int(seen["with"]), "the others stay")
	assert_eq(_transit().fighters.alone().size(), left, "on their own")
	assert_eq([brains.craft_left, cap.hangar.left_behind], [0, 0], "nobody is counted as left behind")
	assert_eq(crew.filter(func(c: Combatant) -> bool: return JumpCapability.is_destroyed(c.ship)).size(), 0)
	await _fly(30.0, func() -> bool: return _in_play(crew) == 0)
	assert_eq([_in_play(crew), _transit().fighters.went_alone], [0, left], "with no enemy near they fade too")


func test_with_an_enemy_near_it_gets_away_first_and_calls_nobody() -> void:
	var cap: CapitalShip = _crab()
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
	if cap == null or enemy == null:
		return
	var crew: Array[Combatant] = await _launch(cap)
	for c: Combatant in crew:  # far off, and nobody comes back in time
		c.damageable.invulnerable = true
		c.ship.reset_to(Transform3D(Basis.IDENTITY, cap.global_position + Vector3(0.0, 0.0, -30000.0)))
	cap.release_helm()
	_beaten(cap, 0.29)
	var t0: float = SimClock.now()
	await _fly(60.0, func() -> bool: return not cap.visible)
	gut.p("gone %.1f s after it was beaten" % (SimClock.now() - t0))
	assert_false(cap.visible, "gone")
	assert_lt(SimClock.now() - t0, 22.0, "once it moves away, not only when its time to get away is over")
	assert_eq([_in_play(crew), _transit().fighters.alone().size(), brains.craft_left], [6, 6, 0], "without them")


func test_one_it_lost_grows_again_and_follows_the_others_into_the_fight() -> void:
	var cap: CapitalShip = _crab()
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
	if cap == null or enemy == null:
		return
	CapitalBeams.of(main.world).hold(cap, true)
	assert_eq(cap.hangar.options["regrow_s"], 300.0)
	cap.hangar.options["regrow_s"] = 30.0
	await _fly(90.0, func() -> bool: return cap.hangar.out_count() == 6 and not cap.hangar.is_launching())
	(cap.hangar.craft_out()[0]["combatant"] as Combatant).damageable.kill(HitInfo.CAUSE_CONSOLE)
	await _fly(29.0)
	assert_eq([cap.hangar.out_count(), cap.hangar.fighters_aboard(), cap.hangar.growth.grown], [5, 0, 0], "not before its time")
	await _fly(6.0, func() -> bool: return cap.hangar.out_count() == 6)
	assert_eq([cap.hangar.out_count(), cap.hangar.growth.grown, cap.hangar.wings.list[0].crew.size()], [6, 1, 6], "out with the others at once")
	await _fly(31.0)
	assert_eq(cap.hangar.growth.grown, 1, "none is missing now")


func test_without_a_ship_they_fight_on_and_then_fade_away() -> void:
	var cap: CapitalShip = _crab()
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -6000.0))
	if cap == null or enemy == null:
		return
	var crew: Array[Combatant] = await _launch(cap)
	for c: Combatant in crew:
		c.damageable.invulnerable = true
	var lost: Array[int] = [0]
	for c: Combatant in crew:
		c.damageable.destroyed.connect(func(_info: HitInfo) -> void: lost[0] += 1)
	cap.damageable.kill()
	await _fly(1.0)
	var fighters: PhaseFighters = _transit().fighters
	assert_eq(fighters.alone().size(), 6, "their ship is destroyed")
	await _fly(25.0)
	assert_eq(_in_play(crew), 6, "an enemy is near: they fight on")
	enemy.leave_play()
	var phases: Dictionary = {}
	await _fly(30.0, func() -> bool:
		if crew[0].ship.is_visible_in_tree():
			phases[snappedf(_drawn_phase(crew[0].ship), 0.1)] = true
		return _in_play(crew) == 0)
	assert_eq([_in_play(crew), fighters.alone().size(), fighters.went_alone], [0, 0, 6], "then they are gone")
	assert_gt(phases.size(), 5, "by fading")
	assert_eq(lost[0], 0, "not lost")
	assert_eq(crew.filter(func(c: Combatant) -> bool: return pool.alive().has(c)).size(), 0, "back in their pool")


func test_one_shot_down_while_it_fades_is_whole_in_its_next_life(ship_dies: bool = use_parameters([false, true])) -> void:
	var cap: CapitalShip = _crab()
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -30000.0))
	if cap == null or enemy == null:
		return
	var crew: Array[Combatant] = await _launch(cap)
	for k: int in crew.size():
		crew[k].ship.reset_to(Transform3D(Basis.IDENTITY, cap.global_position + Vector3(1000.0 * k, 0.0, 4000.0)))
	cap.release_helm()
	_beaten(cap, 0.25)
	var transit: PhaseTransit = _transit()
	await _fly(20.0, func() -> bool: return transit.stage_of(cap) == PhaseTransit.Stage.OUT and transit.phase_of(cap) < 0.85)
	var shot: Combatant = crew[0]
	assert_true(transit.fighters._along(cap).has(shot.ship), "it fades with its ship")
	assert_between(_drawn_phase(shot.ship), 0.5, 0.95)
	shot.damageable.kill()
	if ship_dies:
		cap.damageable.kill()
	await _fly(20.0, func() -> bool: return transit.fighters._with.is_empty())
	assert_eq(_drawn_phase(shot.ship), 1.0, "nothing of the fade is left on it")
	assert_false(transit.fighters._faded.has(shot.ship))
	assert_eq([shot.ship.inside_station, shot.driver.in_passage], [false, false])
	assert_ne(shot.ship.collision_layer, 0)
