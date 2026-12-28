extends TestSteps
## The exiles' warship the player flies, on the real main scene: its lower ships stay joined until the pilot separates them from the comms
## menu, then take a wing's orders and join again on the menu's word; the pilot keeps the upper one, and on a jump the others go through its
## point and come out with it.

const SPEED_UP: float = 6.0
const Order = CarrierWing.Order
const Stage = OwnJumpPoint.Stage

var main: Main = null
var cap: CapitalShip = null
var joined: JoinedPieces = null


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.ally_pool_size = 0
	main.player_ship = &"varn_exile"
	add_child_autofree(main)
	await wait_physics_frames(3)
	DebugConsole.flags.invulnerable = true
	main.ship.reset_to(Transform3D(main.ship.global_basis, main.ship.global_position + main.ship.global_basis.z * 30000.0))
	await wait_physics_frames(3)
	cap = (main.ship as FlownCapital).capital
	joined = WarshipRacks.of(cap) as JoinedPieces


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


func _fly(seconds: float, done: Callable) -> bool:
	var before: Array = [Engine.physics_ticks_per_second, Engine.time_scale, Engine.max_physics_steps_per_frame]
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = roundi(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not bool(done.call()):
		await get_tree().physics_frame
	Engine.physics_ticks_per_second = before[0]
	Engine.time_scale = before[1]
	Engine.max_physics_steps_per_frame = before[2]
	return bool(done.call())


func _entry() -> Dictionary:
	return WingPage.entry(cap, WingPage.states(cap), "")


func _labels(page: Dictionary) -> Array:
	return (page["entries"] as Array).map(func(e: Dictionary) -> String: return e["label"])


func _separate(order: Order) -> void:
	assert_true(main.own_ship.order_wings(cap, order, WingPage.ALL), main.own_ship.notice_text())
	await _fly(60.0, func() -> bool: return joined.sent == 2 and joined.busy_count() == 0)
	assert_eq(joined.out_count(), 2)


func test_the_menu_separates_them_orders_them_and_joins_them_again() -> void:
	assert_not_null(joined)
	assert_eq([_entry()["label"], _entry()["sub"], _entry()["page"]["title"]], [WingPage.PART, "joined", WingPage.PART])
	joined.on_threat(0, 3)
	await wait_physics_frames(60)
	assert_eq(joined.sent, 0, "the pilot says when")
	await _separate(Order.DEFEND)
	assert_eq([(main.ship as FlownCapital).capital, JumpCapability.can_open(cap)], [cap, true], "the pilot has the upper one, which opens the jump point")
	assert_eq(_entry()["label"], WingPage.PIECES)
	assert_true(_labels(_entry()["page"]).has(WingPage.JOIN))
	for hull: CapitalShip in joined.craft_out():
		assert_eq(int(hull.get_meta(&"capital_charge", 0)), cap.get_instance_id(), "they fly with it")
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, WingPage.ALL))
	assert_true(await _fly(240.0, func() -> bool: return joined.is_whole()), joined.describe())
	assert_eq([_entry()["label"], cap.damage.live_mounts().size()], [WingPage.PART, 12], "one ship again")


func test_on_a_jump_they_go_along_and_come_out_beside_it() -> void:
	await _separate(Order.DEFEND)
	var both: Array[CapitalShip] = joined.craft_out()
	var enemy: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "Target", main.world.rest_velocity())
	enemy.hangar.empty()
	main.world.spawn(enemy, main.world.to_universe(cap.global_transform * Vector3(9000.0, 0.0, 0.0)), cap.global_basis)
	enemy.set_course(Vector3.ZERO, main.world.rest_velocity())
	CapitalGuns.of(main.world).hold(enemy, true)
	CapitalBeams.of(main.world).hold(enemy, true)
	await wait_physics_frames(5)
	var jump: OwnJumpPoint = main.own_ship.jump
	assert_true(DebugConsole.registry.execute("shipcmd jump open")[0].ok)
	assert_true(await _fly(120.0, func() -> bool: return jump.stage == Stage.AWAY or jump.stage == Stage.ARRIVING), "gone through")
	assert_true(await _fly(90.0, func() -> bool: return jump.stage == Stage.SHUT), "and out again")
	await wait_physics_frames(30)
	assert_true(both.all(func(hull: CapitalShip) -> bool: return FleetGroup.is_in_play(hull) and hull.global_position.distance_to(cap.global_position) < 6000.0),
			"both beside it: %s" % [both.map(func(hull: CapitalShip) -> float: return hull.global_position.distance_to(cap.global_position))])
	assert_eq([joined.out_count(), joined.lost], [2, 0], "and still its own")
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, WingPage.ALL), main.own_ship.notice_text())
	assert_true(await _fly(240.0, func() -> bool: return joined.is_whole()), joined.describe())
