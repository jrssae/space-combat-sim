extends TestSteps
## The player's own carrier in free flight: its hangar is stocked, its fighters fly as wings on the player's orders only, attack
## what the player has selected, come home badly hurt without being told, and are never the player's own wing.

const SPEED_UP: float = 8.0
const Order = CarrierWing.Order

var main: Main = null
var cap: CapitalShip = null
var wings: CarrierWings = null


func before_each() -> void:
	get_tree().paused = false


func _start(type: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.player_ship = type
	add_child_autofree(main)
	await _ticks(3)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	cap = (main.ship as FlownCapital).capital
	wings = cap.hangar.wings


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


func _bandit(at: Vector3) -> Combatant:
	var pool: ShipPool = ShipPool.for_tree(get_tree())
	pool.prepare(&"raider_fighter", 2)
	var where: UniversePos = main.world.to_universe(cap.global_transform * at)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "idle"}, where, 3)
	var c: Combatant = pool.acquire("Bandit", where, Basis.IDENTITY, cap.linear_velocity, made["brain"] as PilotBrain, &"raider_fighter")
	c.damageable.invulnerable = true
	return c


func _out_and_formed() -> bool:
	var formed: Vector2i = wings.formed_up()
	return formed.y > 0 and formed.x == formed.y and not cap.hangar.is_launching()


func test_it_launches_and_recalls_nothing_by_itself() -> void:
	await _start(&"ea_nova")
	assert_eq(cap.hangar.fighters_aboard(), 24, "its fighters aboard")
	_bandit(Vector3(3000.0, 0.0, 0.0))
	await _fly(6.0)
	assert_gt(cap.hangar.threat_fighters, 0, "its brain counts the hostile")
	assert_eq(cap.hangar.sent + cap.hangar.queued_count(), 0, "and it launches nothing by itself")
	assert_eq(wings.state(0), {"callsign": "Delta", "order": &"", "target": "", "waiting": false, "left": 12, "aboard": 12,
			"launching": 0, "out": 0, "lost": 0, "resting": 0, "ready": 12, "blocked": false, "recalled": Vector2i.ZERO, "stuck": ""})
	assert_eq(_console("hangar order 1 launch").lines[0], "PLAYER launches 12 fighters")
	await _fly(60.0, func() -> bool: return not cap.hangar.is_launching())
	assert_eq(wings.state(0)["order"], &"defend", "launched with no order, it defends the ship")
	assert_eq(int(wings.state(0)["out"]), 12)
	assert_eq(int(wings.state(1)["aboard"]), 12, "the other stays aboard")
	assert_null(main.wings.player_wing(), "they are no wing of the player's")
	for c: Combatant in main.ships.alive():
		if c.faction == Factions.RAIDERS:
			main.ships.release(c)
	await _fly(45.0)
	assert_eq(cap.hangar.returning_count() + cap.hangar.recoveries, 0, "a quiet spell calls nobody home")


func test_attack_follows_the_players_selection_and_defends_without_one() -> void:
	await _start(&"ea_hyperion")
	assert_string_contains(_console("hangar order delta attack").lines[0], "NO TARGET, DEFENDING THE SHIP")
	await _fly(30.0, func() -> bool: return not cap.hangar.is_launching())
	assert_eq(int(wings.state(0)["out"]), 6, "the order launched it")
	var a: Combatant = _bandit(Vector3(4000.0, 0.0, 0.0))
	var b: Combatant = _bandit(Vector3(-4000.0, 0.0, 0.0))
	await _ticks(20)
	for foe: Combatant in [a, b]:
		main.ship.targeting.select_id(foe.targetable.get_instance_id())
		await _fly(0.5)
		for c: Combatant in wings.list[0].flying():
			var ctx: AiContext = (c.driver.brain as AiPilot).context
			assert_eq([ctx.order, ctx.leader_target_id], [AiContext.Order.ATTACK_MY_TARGET, foe.targetable.get_instance_id()])
	main.ship.targeting.system.clear()
	await _fly(0.5)
	assert_true(wings.list[0].on_the_ship(), "nothing selected: it defends the ship")


func test_a_hurt_fighter_comes_home_and_rests_and_the_order_answers_say_so() -> void:
	await _start(&"ea_hyperion")
	assert_eq(wings.give(0, Order.FORM_UP), {"ok": false, "line": "DELTA: ABOARD"})
	assert_eq(wings.give(0, Order.RECALL), {"ok": false, "line": "DELTA: ABOARD"})
	assert_eq(wings.give(3, Order.DEFEND), {"ok": false, "line": "NO SUCH WING"})
	assert_eq(wings.give(0, Order.DEFEND), {"ok": true, "line": "DELTA: DEFENDING THE SHIP"})
	await _fly(60.0, _out_and_formed)
	var hurt: Combatant = wings.list[0].flying()[2]
	hurt.damageable.hull.apply(hurt.damageable.hull.max_hp * 0.9)
	await _fly(90.0, func() -> bool: return cap.hangar.recoveries == 1)
	assert_eq(cap.hangar.recoveries, 1, "home by itself")
	assert_eq(int(wings.state(0)["resting"]), 1)
	wings.give(0, Order.AT_WILL)
	await _fly(4.0)
	assert_eq(int(wings.state(0)["out"]), 5, "it rests while its wing is out")
	wings.give(0, Order.RECALL)
	await _fly(150.0, func() -> bool: return cap.hangar.out_count() == 0)
	assert_eq(cap.hangar.recoveries, 6)
	assert_eq(wings.state(0), {"callsign": "Delta", "order": &"", "target": "", "waiting": false, "left": 6, "aboard": 6,
			"launching": 0, "out": 0, "lost": 0, "resting": 0, "ready": 6, "blocked": false, "recalled": Vector2i(5, 5), "stuck": ""})
	assert_eq(wings.launch(0), 6, "whole again, all six go")


func test_a_lost_wing_takes_no_orders_and_a_respawn_brings_it_back() -> void:
	await _start(&"ea_hyperion")
	wings.launch()
	await _fly(30.0, func() -> bool: return not cap.hangar.is_launching())
	for c: Combatant in wings.list[0].flying():
		c.damageable.kill(HitInfo.CAUSE_CONSOLE)
	await _fly(1.0)
	assert_eq([wings.state(0)["left"], wings.state(0)["lost"]], [0, 6])
	assert_eq(wings.give(0, Order.DEFEND), {"ok": false, "line": "DELTA: LOST"})
	main.combatant.damageable.kill(HitInfo.CAUSE_CONSOLE)
	await _fly(30.0, func() -> bool: return main.player_alive)
	assert_true(main.player_alive)
	assert_eq(wings.state(0)["left"], 6, "the hangar is full again")


func test_a_change_of_ship_takes_the_fighters_along() -> void:
	await _start(&"ea_omega")
	wings.launch(0)
	wings.launch(2)
	await _fly(20.0, func() -> bool: return cap.hangar.out_count() >= 8)
	assert_gt(cap.hangar.out_count(), 7)
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(5)
	var left: Array = main.ships.alive().filter(func(c: Combatant) -> bool: return c != main.combatant and c.faction == main.combatant.faction)
	assert_eq(left.size(), 0, "none is left flying about")
	assert_push_error_count(0)


func test_the_pilots_light_switch_reaches_the_hull_and_its_craft() -> void:
	await _start(&"ea_hyperion")
	assert_true(cap.lights.on, "lit at the start")
	main.ship.running_lights = false
	assert_false(cap.lights.on, "the seat's switch is the hull's")
	assert_gt(cap.hangar.launch_wing(), 0)
	await _fly(60.0, func() -> bool: return not cap.hangar.craft_out().is_empty())
	var out: Array[Dictionary] = cap.hangar.craft_out()
	assert_false(out.is_empty(), "a fighter is out")
	for entry: Dictionary in out:
		assert_false((entry["ship"] as Ship).running_lights, "launched dark from a dark ship")
	main.ship.running_lights = true
	assert_true(cap.lights.on)
	for entry: Dictionary in out:
		assert_true((entry["ship"] as Ship).running_lights, "lit with it")
