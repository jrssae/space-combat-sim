extends TestSteps
## A carrier's fighters keep near their ship, in the real main scene: at will a wing chases within 4 km of the hull and comes
## back, one sent at a target flies up to 10 km and waits beside the ship for one farther off, nobody turns to and fro at the
## edge, a lost carrier sets no limit, and a strike carrier's fighters keep the same one. Forming up for a jump is
## `test_carrier_leave.gd`'s.

const SPEED_UP: float = 8.0
const UP_M: float = 5000.0
## What a fighter at speed needs to turn round past the limit, m.
const TURN_M: float = 900.0
const Order = CarrierWing.Order

var main: Main
var _tier_m: Variant = null


func before_each() -> void:
	_tier_m = Settings.get_value(&"tier_radius_m")
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	DebugConsole.flags.invulnerable = true
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)


func after_each() -> void:
	Settings.set_value(&"tier_radius_m", _tier_m)
	DebugConsole.flags.invulnerable = false


# Flies at `SPEED_UP` for `seconds` of the sim's time, or until `done`.
func _fly(seconds: float, done: Callable = Callable()) -> void:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]


# A carrier of `type`, its helm and guns held.
func _carrier(type: StringName) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type).to_upper(), rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(0.0, UP_M, 0.0)), Basis.IDENTITY)
	cap.set_course(Vector3.ZERO, rest)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	return cap


# The Hyperion's wing out.
func _wing_out() -> CapitalHangar:
	var h: CapitalHangar = _carrier(&"ea_hyperion").hangar
	h.auto = false
	h.prepare_pool()
	h.launch_wing(0)
	await _fly(30.0, func() -> bool: return not h.is_launching())
	return h


# A hostile no shot kills, `off_m` off the side of `cap`'s hull, drifting away at `away_mps`.
func _bandit(cap: CapitalShip, off_m: float, away_mps: float = 0.0) -> Combatant:
	main.ships.prepare(ShipPool.DEFAULT_TYPE, 1)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle", "hold": false}, null, 3)
	var where: UniversePos = main.world.to_universe(_off(cap, off_m))
	var c: Combatant = main.ships.acquire("Bandit", where, Basis.IDENTITY,
			main.world.rest_velocity() + cap.global_basis.x * away_mps, made["brain"] as PilotBrain, ShipPool.DEFAULT_TYPE)
	c.damageable.invulnerable = true
	return c


func _off(cap: CapitalShip, off_m: float) -> Vector3:
	return cap.global_transform * Vector3(cap.half_extents().x + off_m, 0.0, 0.0)


func _count(h: CapitalHangar, behaviour: String) -> int:
	return h.wings.list[0].flying().filter(func(c: Combatant) -> bool:
		return str(c.driver.brain.describe().get("behaviour", "")) == behaviour).size()


func test_at_will_a_wing_chases_to_the_limit_comes_back_to_its_place_and_goes_again() -> void:
	var h: CapitalHangar = await _wing_out()
	var foe: Combatant = _bandit(h.ship, 2500.0, 60.0)
	var farthest: Array[float] = [0.0]
	var watched: Callable = func(done: Callable) -> bool:
		farthest[0] = maxf(farthest[0], h.wings.farthest_m())
		return bool(done.call())
	await _fly(10.0, watched.bind(func() -> bool: return _count(h, "attack") >= 4))
	assert_gt(_count(h, "attack"), 3, "a hostile 2.5 km off is attacked")
	await _fly(120.0, watched.bind(func() -> bool: return h.wings.formed_up().x == 6))
	assert_gt(h.wings.from_hull(foe.ship.global_position), 4000.0, "it went past the limit")
	assert_eq(h.wings.formed_up(), Vector2i(6, 6), "and they are back in their places beside the ship")
	assert_lt(farthest[0], 4000.0 + TURN_M, "nobody followed it")
	foe.ship.global_position = _off(h.ship, 2500.0)
	foe.ship.linear_velocity = main.world.rest_velocity()
	await _fly(20.0, func() -> bool: return _count(h, "attack") >= 4)
	assert_gt(_count(h, "attack"), 3, "near again it is attacked again")


func test_nobody_turns_to_and_fro_over_a_hostile_at_the_edge() -> void:
	var h: CapitalHangar = await _wing_out()
	var foe: Combatant = _bandit(h.ship, 2500.0)
	await _fly(12.0, func() -> bool: return _count(h, "attack") >= 4)
	var turns: Array[int] = [0]
	var was: Dictionary = {}
	for off_m: float in [3990.0, 4010.0, 3990.0, 4010.0, 3990.0]:
		foe.ship.global_position = _off(h.ship, off_m)
		foe.ship.linear_velocity = main.world.rest_velocity()
		await _fly(8.0, func() -> bool:
			for c: Combatant in h.wings.list[0].flying():
				var now: String = str(c.driver.brain.describe().get("behaviour", ""))
				turns[0] += 1 if now == "attack" and was.get(c, "attack") != "attack" else 0
				was[c] = now
			return false)
	assert_eq(turns[0], 0, "let go once, it is not gone for again until it comes a margin nearer")
	assert_eq(_count(h, "attack"), 0)


func test_a_target_out_of_reach_is_waited_for_beside_the_ship() -> void:
	var h: CapitalHangar = await _wing_out()
	var foe: Combatant = _bandit(h.ship, 12000.0)
	assert_eq(h.wings.give(0, Order.ATTACK, foe.targetable.get_instance_id())["line"], "DELTA: WAITING FOR BANDIT TO COME IN REACH")
	await _fly(60.0, func() -> bool: return h.wings.formed_up().x == 6)
	assert_eq(h.wings.formed_up(), Vector2i(6, 6), "in their places")
	var state: Dictionary = h.wings.state(0)
	assert_eq([state["order"], state["target"], state["waiting"]], [&"attack", "Bandit", true], "the order stands")
	main.ships.release(foe)
	foe = _bandit(h.ship, 11500.0, -200.0)
	h.wings.give(0, Order.ATTACK, foe.targetable.get_instance_id())
	await _fly(30.0, func() -> bool: return not bool(h.wings.state(0)["waiting"]))
	assert_almost_eq(h.wings.from_hull(TierDirector.flying_position(foe.ship)), 9500.0, 250.0, "it comes in reach a margin inside the limit")
	await _fly(1.0)
	assert_eq(_count(h, "attack"), 6, "and they go")
	main.ships.release(foe)
	Settings.set_value(&"tier_radius_m", 40000.0)  # flown in full, so that its body can be steered
	foe = _bandit(h.ship, 8500.0)
	h.wings.give(0, Order.ATTACK, foe.targetable.get_instance_id())
	await _fly(60.0, func() -> bool: return h.wings.farthest_m() > 6500.0)
	assert_gt(h.wings.farthest_m(), 6500.0, "farther than a wing at will")
	foe.ship.linear_velocity = main.world.rest_velocity() + h.ship.global_basis.x * 400.0
	await _fly(20.0, func() -> bool: return bool(h.wings.state(0)["waiting"]))
	assert_true(bool(h.wings.state(0)["waiting"]), "gone again")
	await _fly(1.0)
	assert_eq(_count(h, "attack"), 0)
	await _fly(90.0, func() -> bool: return h.wings.formed_up().x == 6)
	assert_eq(h.wings.formed_up(), Vector2i(6, 6), "back beside the ship")


func test_a_lost_carrier_and_a_hull_without_a_limit_hold_nobody_back() -> void:
	var h: CapitalHangar = await _wing_out()
	_bandit(h.ship, 4500.0)
	await _fly(5.0)
	assert_eq(_count(h, "attack"), 0, "4.5 km off it is left alone")
	h.options["wing_reach_m"] = 0.0
	h.wings.give(0, Order.AT_WILL)
	await _fly(15.0, func() -> bool: return _count(h, "attack") > 3)
	assert_gt(_count(h, "attack"), 3, "without a limit it is attacked")
	h.options["wing_reach_m"] = 4000.0
	h.wings.give(0, Order.AT_WILL)
	await _fly(2.0)
	assert_eq(_count(h, "attack"), 0)
	var pilots: Array[Combatant] = h.wings.list[0].flying()
	var fighting: Callable = func() -> int: return pilots.filter(func(c: Combatant) -> bool:
		return c.driver.brain != null and str(c.driver.brain.describe().get("behaviour", "")) == "attack").size()
	h.ship.damageable.kill(HitInfo.CAUSE_CONSOLE)
	await _fly(15.0, func() -> bool: return int(fighting.call()) > 1)
	assert_gt(int(fighting.call()), 1, "their ship lost, they fight where they like")


func test_a_strike_carriers_fighters_wait_beside_it_for_a_hostile_out_of_reach() -> void:
	var cap: CapitalShip = _carrier(&"raider_strike_carrier")
	var complement: CarrierComplement = CarrierComplement.of(cap)
	var foe: Combatant = _bandit(cap, 7000.0)
	await _fly(60.0, func() -> bool: return complement.launched_now > 0 and complement.out_count() == complement.launched_now)
	var out: Array[Combatant] = complement.craft_out()
	assert_gt(out.size(), 5, "launched at a hostile 7 km off")
	var far_m: Callable = func() -> float:
		var most: float = 0.0
		for c: Combatant in out:
			most = maxf(most, c.ship.global_position.distance_to(cap.global_position) - cap.half_extents().z)
		return most
	await _fly(40.0)
	assert_lt(float(far_m.call()), 1500.0, "they wait beside the ship")
	foe.ship.global_position = _off(cap, 3000.0)
	foe.ship.linear_velocity = main.world.rest_velocity()
	await _fly(20.0, func() -> bool: return float(far_m.call()) > 1800.0)
	assert_gt(float(far_m.call()), 1800.0, "in reach it is gone for")
