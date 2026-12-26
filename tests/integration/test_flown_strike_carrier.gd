extends TestSteps
## The raiders' strike carrier flown by the player: a raider on every rack, two wings of nine that launch and come home on the
## player's orders, clear of the hull, and a lost one leaves its rack empty.

const SPEED_UP: float = 8.0
const Order = CarrierWing.Order

var main: Main = null
var cap: CapitalShip = null
var wings: CarrierWings = null


func before_each() -> void:
	get_tree().paused = false
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.player_ship = &"raider_strike_carrier"
	add_child_autofree(main)
	await _ticks(3)
	for c: Combatant in main.ships.alive():
		if c != main.combatant:
			main.ships.release(c)
	cap = (main.ship as FlownCapital).capital
	wings = cap.hangar.wings
	await _ticks(20)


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


# How many raiders are seen on the racks.
func _on_racks() -> int:
	return cap.hangar.stands.count()


func test_every_rack_has_a_raider_and_they_are_two_wings() -> void:
	assert_null(cap.pads, "the racks are the hangar's, not its captain's")
	assert_null(CarrierComplement.of(cap))
	assert_eq(cap.hangar.fighters_aboard(), 18, "a raider for every rack")
	assert_eq(_on_racks(), 18, "each in sight on its own")
	assert_eq(cap.hangar.wing_count(), 2)
	for k: int in 2:
		assert_eq(int(wings.state(k)["aboard"]), 9, "wing %d" % (k + 1))
	var racks: Array = cap.hardpoints()["cradles"]
	for i: int in cap.hangar.cradles.count():
		if not cap.hangar.cradles.outside[i]:
			continue
		var rack: Dictionary = racks.filter(func(r: Dictionary) -> bool: return r["name"] == cap.hangar.cradles.names[i])[0]
		var at: Array = rack["position"]
		assert_almost_eq(cap.hangar.cradles.positions[i], Vector3(at[0], at[1], at[2]), Vector3.ONE * 0.01, "%s in its place" % rack["name"])
		assert_almost_eq(-cap.hangar.cradles.bases[i].z, Vector3.FORWARD, Vector3.ONE * 0.01, "nose ahead")


func test_a_wing_launches_and_comes_home_to_the_racks_on_orders() -> void:
	var hull: float = cap.damageable.hull.hp
	await _fly(5.0)
	assert_eq(cap.hangar.sent, 0, "nobody leaves without an order")
	assert_eq(wings.launch(0), 9, "the first wing goes")
	await _fly(60.0, func() -> bool: return not cap.hangar.is_launching())
	assert_eq(int(wings.state(0)["out"]), 9)
	assert_eq(int(wings.state(1)["aboard"]), 9, "the second stays")
	assert_eq(_on_racks(), 9, "and half the racks are empty")
	assert_eq(wings.launch(1), 9)
	await _fly(60.0, func() -> bool: return not cap.hangar.is_launching())
	assert_eq(_on_racks(), 0)
	await _fly(20.0)
	assert_eq(cap.hangar.out_count(), 18, "none ran into the hull or another")
	var one: Combatant = wings.list[0].flying()[0]
	one.damageable.invulnerable = false
	one.damageable.kill(HitInfo.CAUSE_CARRIER_LOST)
	await _fly(1.0)
	wings.give(-1, Order.RECALL)
	await _fly(400.0, func() -> bool: return cap.hangar.out_count() == 0)
	gut.p("home: %d of 17, at %.0f s" % [cap.hangar.recoveries, SimClock.now()])
	assert_eq(cap.hangar.recoveries, 17, "all but the lost one are home")
	assert_eq(_on_racks(), 17, "whose rack stays empty")
	assert_eq(int(wings.state(0)["left"]), 8)
	assert_eq(int(wings.state(1)["left"]), 9)
	assert_eq(cap.damageable.hull.hp, hull, "nobody touched the hull")


func test_a_ring_shot_off_takes_its_raiders_along() -> void:
	cap.hangar.on_section_changed("ring_mid", CapitalSection.State.DESTROYED)
	await _ticks(12)
	assert_eq(cap.hangar.fighters_aboard(), 12, "six stood on it")
	assert_eq(_on_racks(), 12)
