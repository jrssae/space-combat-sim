extends TestSteps
## The raiders of a Drakh carrier the player flies, on the real main scene: they wait for the pilot, stand in "Your ship" and on the HUD as
## any carrier's wing does, launch, attack what the pilot selects, form up below the ship and come home on its orders.

const SPEED_UP: float = 6.0
const Order = CarrierWing.Order

var main: Main = null
var cap: CapitalShip = null
var racks: WarshipRacks = null


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 2
	main.player_ship = &"drakh_carrier"
	add_child_autofree(main)
	await wait_physics_frames(3)
	DebugConsole.flags.invulnerable = true
	cap = (main.ship as FlownCapital).capital if main.ship is FlownCapital else null
	racks = WarshipRacks.of(cap)


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


func _fly(seconds: float, done: Callable) -> void:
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


func _state() -> Dictionary:
	return WingPage.states(cap)[0]


func test_the_pilot_orders_them_as_a_wing() -> void:
	assert_not_null(racks)
	if racks == null:
		return
	assert_false(racks.auto, "they wait for the pilot")
	var states: Array[Dictionary] = WingPage.states(cap)
	assert_eq(states.size(), 1, "one wing")
	assert_eq([_state()["left"], _state()["full"], _state()["out"], _state()["ready"]], [40, 40, 0, racks.out_most])
	assert_false(WingPage.entry(cap, states, "").is_empty(), "the menu has them")
	assert_eq(CapitalStatus.wing_rows(states)[0]["state"], "ABOARD")
	racks.on_threat(3, 1)
	await wait_physics_frames(60)
	assert_eq(racks.sent, 0, "not by themselves")
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, WingPage.ALL), main.own_ship.notice_text())
	await _fly(60.0, func() -> bool: return racks.sent == racks.out_most and racks.busy_count() == 0)
	assert_eq([_state()["out"], _state()["order"], _state()["ready"]], [racks.out_most, &"defend", 0])
	for hull: CapitalShip in racks.craft_out():
		assert_eq(int(hull.get_meta(&"capital_charge", 0)), cap.get_instance_id(), "they screen it")
	assert_true(main.own_ship.order_wings(cap, Order.FORM_UP, WingPage.ALL))
	await _fly(180.0, func() -> bool: return int(_state().get("formed", 0)) == racks.out_most)
	assert_eq(int(_state().get("formed", 0)), racks.out_most, "in their places")
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, WingPage.ALL))
	await _fly(240.0, func() -> bool: return racks.out_count() == 0)
	assert_eq([_state()["aboard"], _state()["out"]], [40, 0], "home")


func test_they_attack_what_the_pilot_selects() -> void:
	if racks == null:
		return
	var enemy: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "Target", main.world.rest_velocity())
	enemy.hangar.empty()
	main.world.spawn(enemy, main.world.to_universe(cap.global_position - cap.global_basis.z * 9000.0), cap.global_basis)
	enemy.set_course(Vector3.ZERO, main.world.rest_velocity())
	await wait_physics_frames(3)
	assert_true(main.own_ship.order_wings(cap, Order.ATTACK, WingPage.ALL))
	await _fly(60.0, func() -> bool: return racks.sent == racks.out_most and racks.busy_count() == 0)
	assert_eq(str(_state()["target"]), "", "none selected: they defend the ship")
	assert_true(main.ship.targeting.select_by_name("Target"))
	await wait_physics_frames(30)
	assert_eq(str(_state()["target"]), "Target", "followed live")
	for hull: CapitalShip in racks.craft_out():
		assert_eq(int(CapitalBrains.of(main.world).brain_state(hull).get("target", 0)), enemy.get_instance_id())
