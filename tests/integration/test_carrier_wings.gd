extends TestSteps
## A carrier's fighters fly as wings that take orders, in the real main scene: on a Nova, an Omega and a Hyperion under a held
## helm, a wing forms up beside the hull, turns with it, is ordered about and comes home, and none of them touches the ship or
## another. The player's own carrier is `test_flown_carrier_wings.gd`'s.

const SPEED_UP: float = 8.0
const HULLS: Array[StringName] = [&"ea_nova", &"ea_omega", &"ea_hyperion"]
## How far apart they stand, and above the player.
const APART_M: float = 9000.0
const UP_M: float = 5000.0
const Order = CarrierWing.Order

var main: Main
var rams: PackedStringArray = []


func before_each() -> void:
	get_tree().paused = false
	rams = []
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	RamResolver.current().ram_resolved.connect(func(info: HitInfo) -> void: rams.append("%s <- %s, %.1f m/s" % [
			HitResolver.name_of(info.target_id), HitResolver.name_of(info.shooter_id), info.relative_speed_mps]))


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


# A carrier of `type`, its helm and guns held, launching by hand.
func _carrier(type: StringName, at: Vector3) -> CapitalHangar:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type).to_upper(), rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + at), Basis.IDENTITY)
	cap.set_course(Vector3.ZERO, rest)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	cap.hangar.auto = false
	cap.hangar.prepare_pool()
	return cap.hangar


func _carriers() -> Array[CapitalHangar]:
	var out: Array[CapitalHangar] = []
	for k: int in HULLS.size():
		out.append(_carrier(HULLS[k], Vector3(APART_M * float(k - 1), UP_M, 0.0)))
	return out


func _all_formed(h: CapitalHangar) -> bool:
	var formed: Vector2i = h.wings.formed_up()
	return formed.y > 0 and formed.x == formed.y and not h.is_launching()


# A hostile that sits still at `at` from `h`'s ship.
func _bandit(h: CapitalHangar, at: Vector3, idle: bool = true) -> Combatant:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	pool.prepare(&"raider_fighter", 1)
	var where: UniversePos = main.world.to_universe(h.ship.global_transform * at)
	var how: Dictionary = {"type": "idle"} if idle else {"type": "ai", "profile": "raider"}
	var made: Dictionary = BrainFactory.from_behaviour(how, where, 3)
	return pool.acquire("Bandit", where, Basis.IDENTITY, main.world.rest_velocity(), made["brain"] as PilotBrain, &"raider_fighter")


func _behaviours(w: CarrierWing) -> Array:
	return w.flying().map(func(c: Combatant) -> String: return str(c.driver.brain.describe().get("behaviour", "")))


func test_every_wing_forms_up_beside_its_hull_and_turns_with_it() -> void:
	var hangars: Array[CapitalHangar] = _carriers()
	for h: CapitalHangar in hangars:
		assert_true(bool(h.wings.give(-1, Order.FORM_UP)["ok"]) == false, "nobody out: nothing to form up")
		for k: int in mini(h.wing_count(), 2):
			assert_gt(h.launch_wing(k), 0)
			assert_true(bool(h.wings.give(k, Order.FORM_UP)["ok"]))
	await _fly(150.0, func() -> bool: return hangars.all(_all_formed))
	for h: CapitalHangar in hangars:
		var formed: Vector2i = h.wings.formed_up()
		assert_eq(formed.x, formed.y, "%s: every fighter in its place" % h.ship.type_id)
		assert_eq(formed.y, h.sent)
	# The ships get under way and turn: the wings go with them.
	for h: CapitalHangar in hangars:
		h.ship.set_course(h.ship.global_basis * Vector3(0.6, 0.0, -1.0).normalized(), main.world.rest_velocity() + h.ship.global_basis * Vector3(30.0, 0.0, -50.0))
	await _fly(60.0)
	for h: CapitalHangar in hangars:
		var formed: Vector2i = h.wings.formed_up(250.0)
		assert_eq(formed.x, formed.y, "%s: still beside it under way" % h.ship.type_id)
	assert_eq(rams, PackedStringArray(), "nobody touched the hull or a wingmate")


func test_orders_given_over_and_over_never_make_them_meet() -> void:
	var hangars: Array[CapitalHangar] = _carriers()
	for h: CapitalHangar in hangars:
		h.launch_wing(0)
	await _fly(12.0)
	var turns: Array[Order] = [Order.FORM_UP, Order.RECALL, Order.DEFEND, Order.RECALL, Order.AT_WILL, Order.RECALL, Order.FORM_UP]
	for k: int in turns.size():
		for h: CapitalHangar in hangars:
			h.wings.give(-1, turns[k])
			if k == 2 and h.wing_count() > 1:
				h.launch_wing(1)
		await _fly(9.0 + 4.0 * float(k % 3))
	for h: CapitalHangar in hangars:
		h.wings.give(-1, Order.RECALL)
	await _fly(330.0, func() -> bool: return hangars.all(func(h: CapitalHangar) -> bool: return h.out_count() == 0 and not h.is_launching()))
	assert_eq(rams, PackedStringArray(), "no fighter met another or its ship")
	for h: CapitalHangar in hangars:
		assert_eq(h.recoveries, h.sent, "%s: every one came home" % h.ship.type_id)
		assert_eq(h.wings.state(0)["order"], &"", "aboard, under no order")


func test_attack_flies_to_the_target_and_defends_the_ship_once_it_is_gone() -> void:
	var h: CapitalHangar = _carrier(&"ea_hyperion", Vector3(0.0, UP_M, 0.0))
	h.launch_wing(0)
	await _fly(25.0, func() -> bool: return not h.is_launching())
	var foe: Combatant = _bandit(h, Vector3(9000.0, 0.0, 0.0))
	foe.damageable.invulnerable = true
	var answer: Dictionary = h.wings.give(0, Order.ATTACK, foe.targetable.get_instance_id())
	assert_eq(answer["line"], "DELTA: ATTACKING BANDIT")
	await _fly(5.0)
	var w: CarrierWing = h.wings.list[0]
	var lead: Ship = w.wing.leader.ship
	assert_eq(_behaviours(w)[0], "attack", "beyond its sensors, it flies at what it was sent at")
	await _fly(60.0, func() -> bool: return lead.global_position.distance_to(foe.ship.global_position) < 2000.0)
	assert_lt(lead.global_position.distance_to(foe.ship.global_position), 2000.0)
	main.ships.release(foe)
	await _fly(1.0)
	assert_eq(h.wings.state(0)["target"], "")
	assert_true(w.on_the_ship(), "no target: back to the ship")
	await _fly(90.0, _all_formed.bind(h))
	assert_true(_all_formed(h), "in their places beside it")
	assert_eq(rams, PackedStringArray())


func test_defend_meets_what_comes_near_the_hull_and_chases_no_further() -> void:
	var h: CapitalHangar = _carrier(&"ea_hyperion", Vector3(0.0, UP_M, 0.0))
	h.launch_wing(0)
	h.wings.give(0, Order.DEFEND)
	await _fly(60.0, _all_formed.bind(h))
	var half: Vector3 = h.ship.half_extents()
	var far: Combatant = _bandit(h, Vector3(0.0, 0.0, -half.z - 2600.0))
	await _fly(4.0)
	assert_false(_behaviours(h.wings.list[0]).has("attack"), "2.6 km off the bow it is left alone")
	main.ships.release(far)
	var near: Combatant = _bandit(h, Vector3(0.0, 0.0, -half.z - 1700.0))
	await _fly(4.0)
	assert_true(_behaviours(h.wings.list[0]).has("attack"), "1.7 km off the bow it is met, though 2.2 km from the center")
	await _fly(60.0, func() -> bool: return not near.damageable.is_active())
	assert_false(near.damageable.is_active(), "and shot down")


func test_a_lost_lead_is_replaced_and_a_hurt_fighter_leaves_for_home() -> void:
	var h: CapitalHangar = _carrier(&"ea_omega", Vector3(0.0, UP_M, 0.0))
	h.auto = true
	h.launch_wing(0)
	h.wings.give(0, Order.FORM_UP)
	await _fly(70.0, _all_formed.bind(h))
	var w: CarrierWing = h.wings.list[0]
	var second: Combatant = w.wing.members()[0]
	w.wing.leader.damageable.kill(HitInfo.CAUSE_CONSOLE)
	await _fly(1.0)
	assert_eq(w.wing.leader, second, "the lowest slot leads")
	assert_eq(w.flying().size(), 7)
	assert_eq(int(h.wings.state(0)["lost"]), 1)
	var hurt: Combatant = w.flying()[3]
	hurt.damageable.hull.apply(hurt.damageable.hull.max_hp * 0.9)
	await _fly(1.0)
	assert_false(w.flying().has(hurt), "badly hurt, it leaves the formation")
	assert_true(h.is_handling(hurt.ship), "and flies home")
	await _fly(90.0, func() -> bool: return h.recoveries == 1)
	assert_eq(h.recoveries, 1)
	assert_eq(w.crew.size(), 6, "the others stay out")
	await _fly(30.0, _all_formed.bind(h))
	assert_true(_all_formed(h), "closed up in formation")
	assert_eq(rams, PackedStringArray())


func test_an_ai_carriers_wing_fights_at_will_until_told_and_is_never_the_players() -> void:
	var h: CapitalHangar = _carrier(&"ea_hyperion", Vector3(0.0, UP_M, 0.0))
	var mine: Wing = main.wings.player_wing()
	var roster: int = main.wings.hud_roster().size()
	h.launch_wing(0)
	await _fly(25.0, func() -> bool: return not h.is_launching())
	assert_eq(h.wings.state(0)["order"], &"will")
	assert_eq(main.wings.player_wing(), mine)
	assert_eq(main.wings.hud_roster().size(), roster, "none of them on the player's roster")
	main.wings.give_order(AiContext.Order.FORM_ON_ME)
	await _ticks(3)
	for c: Combatant in h.wings.list[0].flying():
		assert_eq((c.driver.brain as AiPilot).context.order, AiContext.Order.ENGAGE_AT_WILL, "the player's keys are not theirs")
	h.ship.damageable.kill(HitInfo.CAUSE_CONSOLE)
	h.wings.list[0].order = Order.FORM_UP
	await _fly(1.0)
	for c: Combatant in h.wings.list[0].flying():
		assert_eq((c.driver.brain as AiPilot).context.order, AiContext.Order.ENGAGE_AT_WILL, "a dead ship leads nobody")
