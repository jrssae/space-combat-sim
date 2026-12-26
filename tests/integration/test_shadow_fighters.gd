extends GutTest
## A battlecrab's fighters (`SkinBays`, `PhaseFighters`) in the real main scene: they leave through its skin for an enemy and come home
## the same way; when it fades it calls them up first, the near ones fade with it and are aboard, and it neither waits for ever nor
## dies waiting; those without a ship fight on and fade away by themselves.

const CRAB: StringName = &"shadow_battlecrab"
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


# A crab with its twelve fighters aboard.
func _crab(type: StringName = CRAB, brain: bool = false) -> CapitalShip:
	var cap: CapitalShip = _spawn(type, SHADOWS, Vector3.ZERO, brain)
	if cap != null:
		assert_eq(cap.hangar.stock_from_loadout(), 12)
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


# Sends all twelve out, wave after wave, and waits until they fly free.
func _launch(cap: CapitalShip) -> Array[Combatant]:
	cap.hangar.auto = false
	assert_eq([cap.hangar.launch_wing(), cap.hangar.launch_wing(), cap.hangar.launch_wing()], [6, 6, 0])
	await _fly(90.0, func() -> bool: return cap.hangar.out_count() == 12 and not cap.hangar.is_launching())
	var out: Array[Combatant] = []
	for entry: Dictionary in cap.hangar.craft_out():
		out.append(entry["combatant"])
	assert_eq(out.size(), 12, "all twelve are out")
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
	for type: StringName in [CRAB, &"shadow_battlecrab_2000"] as Array[StringName]:
		var cap: CapitalShip = _crab(type)
		var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
		if cap == null or enemy == null:
			return
		CapitalBeams.of(main.world).hold(cap, true)
		var let_go: Array[float] = []
		var t0: float = SimClock.now()
		cap.hangar.launched.connect(func(craft: Ship) -> void: let_go.append((cap.global_transform.affine_inverse() * craft.global_position).y))
		await _fly(90.0, func() -> bool: return cap.hangar.out_count() == 12 and not cap.hangar.is_launching())
		assert_eq([cap.hangar.out_count(), let_go.size(), cap.hangar.wings_out], [12, 12, 2], "%s: its brain saw the enemy and its hangar sent them in two waves" % type)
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


# Calls the twelve home: none shares its way in with another, all aboard before a jump would stop waiting, and none is touched.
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
	assert_eq([cap.hangar.out_count(), int(cap.hangar.stock.get(FIGHTER, 0))], [0, 12], "%s: all aboard again" % what)
	assert_eq([least[0], cap.damageable.hull.fraction()], [1.0, 1.0], "%s: nobody touched anything" % what)
	assert_eq(most[0], 1, "%s: a way in is one craft's alone" % what)
	assert_lt(took_s, float(cap.hangar.options["wait_s"]), "%s: in the time a carrier waits" % what)


func test_called_home_at_any_moment_no_two_meet(after_s: float = use_parameters([1.5, 10.0])) -> void:
	var cap: CapitalShip = _crab(&"shadow_battlecrab_2000")
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
	if cap == null or enemy == null:
		return
	CapitalBeams.of(main.world).hold(cap, true)
	var crew: Array[Combatant] = await _launch(cap)
	await _fly(after_s)
	enemy.leave_play()
	await _comes_home(cap, crew, "%.1f s after the last was out" % after_s)


func test_beaten_it_calls_them_up_and_those_near_fade_with_it() -> void:
	var cap: CapitalShip = _crab()
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0))
	if cap == null or enemy == null:
		return
	var crew: Array[Combatant] = await _launch(cap)
	for c: Combatant in crew:
		c.damageable.invulnerable = true
	await _fly(5.0)
	cap.release_helm()
	_beaten(cap, 0.25)
	var t0: float = SimClock.now()
	var seen: Dictionary = {"formed": false, "with": 0, "differ": 0.0, "covered": 0, "fired": false}
	await _fly(130.0, func() -> bool:
		var leave: CarrierLeave = brains.leave_of(cap)
		seen["formed"] = seen["formed"] or (leave != null and leave.stage == CarrierLeave.Stage.FORMING)
		var transit: PhaseTransit = _transit()
		if transit.stage_of(cap) == PhaseTransit.Stage.OUT:
			var along: Array[Ship] = transit.fighters._along(cap)
			seen["with"] = maxi(seen["with"], along.size())
			for craft: Ship in along:
				seen["fired"] = seen["fired"] or craft.get_combat_command().fire
				seen["differ"] = maxf(seen["differ"], absf(_drawn_phase(craft) - transit.phase_of(cap)))
				if transit.is_covered(cap):
					seen["covered"] += 1 if craft.inside_station and craft.collision_layer == 0 else -1000
		return not cap.visible)
	gut.p("gone %.0f s after it was beaten, %d with it, went: %s" % [SimClock.now() - t0, seen["with"], seen["formed"]])
	assert_true(seen["formed"], "its fighters are called up first")
	assert_false(cap.visible, "gone")
	assert_gte(int(seen["with"]), 10, "they are beside it by then")
	assert_eq(seen["differ"], 0.0, "they fade in step with it")
	assert_gt(int(seen["covered"]), 0, "and nothing can hit them once it is covered")
	assert_false(seen["fired"], "they hold their fire")
	assert_eq(int(cap.hangar.stock[FIGHTER]), seen["with"], "aboard")
	assert_eq(_in_play(crew), 12 - int(seen["with"]), "and in their pool")
	for c: Combatant in crew:
		if not c.ship.is_visible_in_tree():
			assert_eq([c.ship.collision_layer > 0, c.ship.inside_station], [true, false], "whole for its next flight")
	assert_eq(brains.craft_followed, seen["with"])


func test_about_to_be_lost_it_does_not_wait_for_them() -> void:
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
	var last: Array[float] = [t0]
	var why: Array[StringName] = [&""]
	await _fly(60.0, func() -> bool:
		if SimClock.now() - last[0] >= 0.5:
			_beaten(cap, cap.damageable.hull.fraction() - 0.006 * (SimClock.now() - last[0]))  # 48 s to live
			last[0] = SimClock.now()
		if brains.leave_of(cap) != null and brains.leave_of(cap).reason != &"":
			why[0] = brains.leave_of(cap).reason
		return not cap.visible)
	assert_eq(why[0], CarrierLeave.SINKING)
	assert_false(cap.visible, "gone")
	assert_false(JumpCapability.is_destroyed(cap), "alive, %.0f s after it was beaten with %.2f of its hull" % [SimClock.now() - t0, cap.damageable.hull.fraction()])
	assert_eq(_in_play(crew), 12, "without them")
	assert_eq(_transit().fighters.alone().size(), 12)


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
	assert_eq(fighters.alone().size(), 12, "their ship is destroyed")
	await _fly(25.0)
	assert_eq(_in_play(crew), 12, "an enemy is near: they fight on")
	enemy.leave_play()
	var phases: Dictionary = {}
	await _fly(30.0, func() -> bool:
		if crew[0].ship.is_visible_in_tree():
			phases[snappedf(_drawn_phase(crew[0].ship), 0.1)] = true
		return _in_play(crew) == 0)
	assert_eq([_in_play(crew), fighters.alone().size(), fighters.went_alone], [0, 0, 12], "then they are gone")
	assert_gt(phases.size(), 5, "by fading")
	assert_eq(lost[0], 0, "not lost")
	assert_eq(crew.filter(func(c: Combatant) -> bool: return pool.alive().has(c)).size(), 0, "back in their pool")
