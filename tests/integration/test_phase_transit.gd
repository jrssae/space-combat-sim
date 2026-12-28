extends GutTest
## A Shadow ship comes and goes by fading (`PhaseTransit`), in the real main scene on the generated battlecrab: beaten, it gets away
## first, then holds its fire, ripples and is gone, with no jump point; from half faded on nothing hits it. An order taken back in
## time keeps it. It arrives the same way backwards, and healed it comes back to its allies' fight so.

const CRAB: StringName = &"shadow_battlecrab"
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
	Settings.set_value(&"tier_radius_m", 30000.0)
	CapitalHangar.stocked_on_spawn = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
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


func _spawn(type: StringName, faction: StringName, at: Vector3, brain: bool) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, "%s %s" % [type, faction], rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		var nose: Basis = main.ship.global_basis
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + nose * at), nose)
		if not brain:
			cap.set_course(-nose.z, rest)
	return cap


# A hostile that cannot die, at `at` in the player's frame.
func _enemy(at: Vector3, shoots: bool) -> CapitalShip:
	var cap: CapitalShip = _spawn(&"ea_hyperion", Factions.EARTH_ALLIANCE, at, shoots)
	if cap != null:
		cap.damageable.hull.max_hp = 1.0e9
		cap.damageable.hull.hp = 1.0e9
		CapitalGuns.of(main.world).hold(cap, not shoots)
		CapitalBeams.of(main.world).hold(cap, not shoots)
	return cap


func _transit() -> PhaseTransit:
	return PhaseTransit.of(main.world)


func _core() -> Object:
	return SimCore.for_tree(get_tree()).core


func _burning(cap: CapitalShip) -> bool:
	var beams: CapitalBeams = CapitalBeams.of(main.world)
	for k: int in beams.beams_of(cap):
		if int(beams.state(k)["phase"]) == CapitalBeams.PHASE_FIRING:
			return true
	return false


func test_a_beaten_one_gets_away_first_and_then_fades_with_no_jump_point() -> void:
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -6000.0), true)
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -10000.0), true)
	if cap == null or enemy == null:
		return
	enemy.set_course(-enemy.global_basis.z, main.world.rest_velocity())  # it stands and fires: one that hunts the crab is faster
	var left_by: Array[StringName] = []
	CapitalBrains.of(main.world).withdrew.connect(func(_ship: CapitalShip, via: StringName) -> void: left_by.append(via))
	await _fly(4.0)
	cap.damageable.hull.hp = 0.25 * cap.damageable.hull.max_hp
	_core().note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	var away_at: Array[float] = []  # how fast it moved away as the fade began
	var hurt_covered: Array[float] = [0.0]
	var last: Dictionary = {"hp": INF, "covered": false}
	var fired: Array[bool] = [false]
	var stages: Array[int] = []
	var points: Array[int] = [0]  # its own: the enemy may flee by one
	await _fly(60.0, func() -> bool:
		var transit: PhaseTransit = _transit()
		points[0] = maxi(points[0], get_tree().get_nodes_in_group(JumpVortex.GROUP).filter(
				func(n: Node) -> bool: return (n as JumpVortex).is_active() and (n as JumpVortex).opener == cap).size())
		var stage: int = transit.stage_of(cap) if transit != null else -1
		if stage >= 0 and (stages.is_empty() or stages.back() != stage):
			stages.append(stage)
			if stage == PhaseTransit.Stage.OUT:
				away_at.append((cap.linear_velocity - enemy.linear_velocity).dot(enemy.global_position.direction_to(cap.global_position)))
		if stage == PhaseTransit.Stage.OUT:
			fired[0] = fired[0] or _burning(cap)
		var covered: bool = transit != null and transit.is_covered(cap)
		if covered and last["covered"]:
			hurt_covered[0] += float(last["hp"]) - cap.damageable.hull.hp
		last["hp"] = cap.damageable.hull.hp
		last["covered"] = covered
		return not left_by.is_empty())
	assert_eq(stages, [PhaseTransit.Stage.RETREAT, PhaseTransit.Stage.OUT] as Array[int], "it gets away, then it fades")
	assert_eq(left_by, [CapitalWithdraw.VIA_FADE] as Array[StringName], "gone, and a mission is told")
	if away_at.is_empty() or left_by.is_empty():
		return
	assert_gt(away_at[0], 9.0, "already moving away as it begins to fade")
	assert_false(fired[0], "it holds its fire from the first ripple")
	assert_eq(hurt_covered[0], 0.0, "nothing hits it once it is half gone")
	assert_false(cap.visible)
	assert_eq(points[0], 0, "no jump point")
	assert_eq(_transit().left, 1)


func test_its_captain_knows_no_other_retreat() -> void:
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -6000.0), true)
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -10000.0), false)
	if cap == null or enemy == null:
		return
	var brains: CapitalBrains = CapitalBrains.of(main.world)
	await _fly(4.0)
	assert_true(StringName(brains.brain_state(cap)["state"]) in [&"approach", &"engage"], "it fights")
	var most: float = cap.damageable.hull.max_hp
	var hurt: Callable = func(share: float) -> void:
		cap.damage.hull_hp = share * cap.damage.hull_max
		cap.damageable.hull.hp = share * most
		_core().note_hull(cap.get_instance_id(), cap.damageable.hull.hp, most)
	# Lost within seconds at this rate, from 45 % down to just above the 30 % at which it withdraws.
	for k: int in 13:
		hurt.call(0.45 - 0.01 * k)
		await _fly(0.5)
	assert_lt((brains.retreat._clocks[cap] as SinkingClock).left_s(), 60.0, "any other captain gives up now")
	assert_false(brains.retreat.has_broken_off(cap), "this one fights on")
	assert_ne(brains.brain_state(cap)["state"], &"withdraw")
	hurt.call(0.25)
	await _fly(3.0)
	assert_eq(brains.exits.get(CapitalWithdraw.VIA_FADE, 0), 1, "at 30 % it goes the one way it has")
	assert_false(brains.retreat.has_broken_off(cap) or brains.refused.has(cap), "it asks nothing of a point it does not open")


func test_nothing_finds_it_from_half_faded_on() -> void:
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -4000.0), false)
	if cap == null:
		return
	await wait_physics_frames(3)
	var layer: int = cap.collision_layer
	assert_gt(layer, 0)
	var gone: Array[CapitalShip] = []
	var transit: PhaseTransit = PhaseTransit.attach(main.world)
	transit.leave(cap, func(ship: CapitalShip) -> void: gone.append(ship))
	var wrong: Array[String] = []
	await _fly(10.0, func() -> bool:
		if transit.stage_of(cap) < 0:
			return true
		var phase: float = transit.phase_of(cap)
		if transit.is_covered(cap) != (phase < 0.5) or (cap.collision_layer == 0) != (phase < 0.5):
			wrong.append("phase %.2f, layer %d" % [phase, cap.collision_layer])
		return false)
	assert_eq(wrong, [] as Array[String], "covered below half, open above")
	assert_eq(gone, [cap] as Array[CapitalShip], "with no hostile near it fades at once")


func test_an_order_taken_back_in_time_keeps_it() -> void:
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -6000.0), true)
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -10000.0), false)
	if cap == null or enemy == null:
		return
	assert_true(CapitalOrderSet.of_ship(cap).has(&"jump"), "its captain takes the order")
	await _fly(1.0)
	var id: int = cap.get_instance_id()
	_core().capital_set_orders(id, 0, 0, false, true)
	await _fly(1.0)
	assert_eq(_transit().stage_of(cap), PhaseTransit.Stage.RETREAT)
	_core().capital_set_orders(id, 0, 0, false, false)
	await _fly(30.0)
	assert_eq(_transit().stage_of(cap), -1, "it stays")
	assert_true(cap.visible)
	assert_eq(_transit().phase_of(cap), 1.0)
	_core().capital_set_orders(id, 0, 0, false, true)
	await _fly(40.0, func() -> bool: return not cap.visible)
	assert_false(cap.visible, "ordered again it goes")


func test_it_arrives_untouchable_and_fires_once_whole() -> void:
	var enemy: CapitalShip = _enemy(Vector3(0.0, 0.0, -9000.0), true)
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -5000.0), true)
	if cap == null or enemy == null:
		return
	var transit: PhaseTransit = PhaseTransit.attach(main.world)
	transit.arrive(cap)
	assert_true(transit.is_covered(cap), "covered from its first tick")
	assert_almost_eq(transit.phase_of(cap), 0.15, 1e-6)
	var early: Array[bool] = [false]
	await _fly(5.0, func() -> bool:
		if transit.stage_of(cap) >= 0:
			early[0] = early[0] or _burning(cap) or (transit.phase_of(cap) < 0.5 and cap.damageable.hull.hp < cap.damageable.hull.max_hp)
		return transit.stage_of(cap) < 0)
	assert_eq([transit.stage_of(cap), transit.arrived, cap.collision_layer > 0], [-1, 1, true], "here")
	assert_false(early[0], "it neither fires nor is hit before")
	var fires: Array[bool] = [false]
	await _fly(20.0, func() -> bool:
		fires[0] = fires[0] or _burning(cap)
		return fires[0])
	assert_true(fires[0], "whole, it fights")


func test_told_to_leave_as_it_still_fades_in_it_fades_out_after() -> void:
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -5000.0), true)
	if cap == null:
		return
	await _fly(1.0)
	PhaseTransit.attach(main.world).arrive(cap)
	_core().capital_set_orders(cap.get_instance_id(), 0, 0, false, true)
	await _fly(1.5)
	assert_eq([_transit().stage_of(cap), CapitalBrains.of(main.world).withdrawing_via(cap)], [PhaseTransit.Stage.IN, CapitalWithdraw.VIA_FADE])
	await _fly(40.0, func() -> bool: return not cap.visible)
	assert_false(cap.visible, "gone")


func test_beaten_and_healed_it_fades_back_in_behind_the_ally_that_fights() -> void:
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -4000.0), true)
	if cap == null:
		return
	var recovery: CapitalRecovery = CapitalRecovery.of(main.world)
	recovery.join(cap, {"rate": 0.05, "quiet_s": 1.0, "limit_share": 0.3})
	await _fly(1.0)
	cap.damage.hull_hp = 0.25 * cap.damage.hull_max
	cap.damageable.hull.hp = cap.damage.hull_hp
	_core().note_hull(cap.get_instance_id(), cap.damageable.hull.hp, cap.damageable.hull.max_hp)
	for name: String in cap.damage.sections:  # wounds for the healing to close
		var s: CapitalSection = cap.damage.sections[name]
		if not s.is_subsystem():
			s.hp = 0.3 * s.max_hp
			s.state = CapitalSection.State.DAMAGED
	await _fly(20.0, func() -> bool: return not cap.visible)
	assert_false(cap.visible, "beaten it is gone")
	assert_eq(recovery.comeback.away(), [cap] as Array[CapitalShip])
	# Far from Babylon 5, which is hostile to them and leaves no room beside it.
	var ally: CapitalShip = _spawn(CRAB, &"shadows", Vector3(-25000.0, 0.0, -4000.0), false)
	var enemy: CapitalShip = _enemy(Vector3(-25000.0, 0.0, -12000.0), false)
	if ally == null or enemy == null:
		return
	await _fly(30.0, func() -> bool: return cap.visible)
	assert_true(cap.visible, "healed above half it is back (%.2f)" % cap.damageable.hull.fraction())
	assert_eq(_transit().stage_of(cap), PhaseTransit.Stage.IN, "by fading in")
	assert_null(main.world.get_node_or_null(^"CapitalComebackPoints"), "with no jump point")
	assert_gt(cap.global_position.distance_to(enemy.global_position), 8000.0, "behind its ally")
	await _fly(6.0)
	assert_eq([_transit().stage_of(cap), cap.collision_layer > 0], [-1, true], "whole again")
	assert_false(bool(CapitalBrains.of(main.world).brain_state(cap)["leaving"]), "and in the fight")
	assert_false(cap.hangar.jumping, "and its hangar may launch")


func test_the_console_fades_the_ship_in_focus() -> void:
	var cap: CapitalShip = _spawn(CRAB, &"shadows", Vector3(0.0, 0.0, -4000.0), false)
	var other: CapitalShip = _enemy(Vector3(0.0, 0.0, -40000.0), false)
	if cap == null or other == null:
		return
	assert_true(DebugConsole.registry.execute("capital focus %s" % other.name)[0].ok)
	assert_false(DebugConsole.registry.execute("capital fade out")[0].ok, "only a ship that fades")
	assert_true(DebugConsole.registry.execute("capital focus %s" % cap.name)[0].ok)
	assert_true(DebugConsole.registry.execute("capital fade out")[0].ok)
	await _fly(6.0, func() -> bool: return not cap.visible)
	assert_false(cap.visible)
