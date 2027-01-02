extends TestSteps
## The raiders of a Drakh carrier the player flies, on the real main scene: eight wings of five, a row of the belly each, that wait for the
## pilot and stand in "Your ship" and on the HUD as any carrier's wings do. All of them launch row by row from the bow to the stern; each
## wing launches, attacks, forms up below the ship and comes home by itself too.

const SPEED_UP: float = 6.0
const Order = CarrierWing.Order

const DockCase = preload("res://tests/fixtures/dock_case.gd")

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


func _state(wing: int = 0) -> Dictionary:
	return WingPage.states(cap)[wing]


func _all_out() -> bool:
	return racks.waiting_count() == 0 and racks.busy_count() == 0


func _formed() -> int:
	return racks.formed(racks.craft_out())


func test_every_wing_launches_row_by_row_from_the_front_and_comes_home() -> void:
	assert_not_null(racks)
	if racks == null:
		return
	assert_false(racks.auto, "they wait for the pilot")
	var states: Array[Dictionary] = WingPage.states(cap)
	assert_eq(states.size(), 8, "a wing for each row")
	assert_eq(states.map(func(s: Dictionary) -> String: return s["callsign"]), ["Delta", "Echo", "Foxtrot", "Gamma", "Kilo", "Lima", "Sierra", "Tango"])
	for s: Dictionary in states:
		assert_eq([s["left"], s["full"], s["out"], s["ready"]], [5, 5, 0, 5])
	assert_eq(CapitalStatus.wing_rows(states).size(), 8)
	racks.on_threat(3, 1)
	await wait_physics_frames(60)
	assert_eq(racks.sent, 0, "not by themselves")
	racks.on_threat(0, 0)
	var dropped: Array[Vector2] = []  # when, and how far aft its rack is
	var seen: Dictionary = {}
	var t0: float = SimClock.now()
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, WingPage.ALL), main.own_ship.notice_text())
	await _fly(90.0, func() -> bool:
		for hull: CapitalShip in racks.craft_out():
			if not seen.has(hull):
				seen[hull] = true
				dropped.append(Vector2(SimClock.now() - t0, racks.cradles.positions[racks.rack_of(hull)].z))
		return racks.sent == 40 and _all_out())
	assert_eq([racks.sent, racks.out_count(), racks.aboard(), racks.lost], [40, 40, 0, 0], "all forty")
	gut.p("the last of forty dropped after %.1f s, all were clear after %.1f s" % [dropped.back().x if not dropped.is_empty() else -1.0, SimClock.now() - t0])
	for k: int in range(1, dropped.size()):
		assert_gte(dropped[k].y, dropped[k - 1].y - 1.0, "from the front row to the last")
		if k % 5 != 0:
			assert_almost_eq(dropped[k].x, dropped[k - 1].x, 0.05, "a row goes together")
	assert_lt(dropped.back().x, 20.0, "and the rows one right after another")
	await _fly(180.0, func() -> bool: return _formed() == 40)
	assert_eq(_formed(), 40, "with nobody to fight they stand in formation below the ship")
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, WingPage.ALL))
	t0 = SimClock.now()
	var racked: Dictionary = {}
	for hull: CapitalShip in racks.craft_out():
		racked[racks.rack_of(hull)] = true
	await _fly(240.0, func() -> bool: return racks.out_count() == 0)
	gut.p("all forty were home after %.0f s" % (SimClock.now() - t0))
	assert_eq([racks.aboard(), racks.out_count(), racks.recoveries, racked.size()], [40, 0, 40, 40], "each in its own recess")
	assert_eq(_state(7)["ready"], 5, "ready to go again")
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, WingPage.ALL))
	await _fly(60.0, func() -> bool: return racks.sent == 80 and _all_out())
	assert_eq([racks.sent, racks.out_count(), racks.lost], [80, 40, 0], "and they do")


func test_one_wing_goes_fights_and_comes_home_by_itself() -> void:
	if racks == null:
		return
	assert_true(main.own_ship.order_wings(cap, Order.FORM_UP, 2) == false, "aboard: nothing to form up")
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, 2), main.own_ship.notice_text())
	await _fly(60.0, func() -> bool: return racks.sent == 5 and _all_out())
	assert_eq([racks.sent, _state(2)["out"], _state(2)["order"], _state(0)["out"]], [5, 5, &"defend", 0])
	for hull: CapitalShip in racks.craft_out():
		assert_eq(racks.wing_of(hull), 2, "the third row alone")
	assert_true(main.own_ship.order_wings(cap, Order.DEFEND, 5))
	await _fly(60.0, func() -> bool: return racks.sent == 10 and _all_out())
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, 2))
	await _fly(200.0, func() -> bool: return int(_state(2)["out"]) == 0)
	assert_eq([_state(2)["aboard"], _state(5)["out"], _state(5)["order"]], [5, 5, &"defend"], "the other flies on")
	racks.craft_out()[0].damageable.kill()
	assert_eq([_state(5)["left"], _state(5)["lost"], _state(5)["full"]], [4, 1, 5], "a loss is its own wing's")


func test_they_attack_what_the_pilot_selects() -> void:
	if racks == null:
		return
	var enemy: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "Target", main.world.rest_velocity())
	enemy.hangar.empty()
	main.world.spawn(enemy, main.world.to_universe(cap.global_position - cap.global_basis.z * 9000.0), cap.global_basis)
	enemy.set_course(Vector3.ZERO, main.world.rest_velocity())
	await wait_physics_frames(3)
	assert_true(main.own_ship.order_wings(cap, Order.ATTACK, WingPage.ALL))
	await _fly(60.0, func() -> bool: return racks.sent == 40 and _all_out())
	assert_eq(str(_state()["target"]), "", "none selected: they defend the ship")
	assert_true(main.ship.targeting.select_by_name("Target"))
	await wait_physics_frames(30)
	assert_eq(str(_state()["target"]), "Target", "followed live")
	for hull: CapitalShip in racks.craft_out():
		assert_eq(int(CapitalBrains.of(main.world).brain_state(hull).get("target", 0)), enemy.get_instance_id())


func test_each_wing_called_home_is_counted_by_itself() -> void:
	if racks == null:
		return
	for wing: int in [1, 2, 5]:
		assert_true(main.own_ship.order_wings(cap, Order.DEFEND, wing), main.own_ship.notice_text())
	await _fly(60.0, func() -> bool: return racks.sent == 15 and _all_out())
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, 2))
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, 5))
	assert_eq(_recalled(), ["", "", "RECALLED 0 OF 5", "", "", "RECALLED 0 OF 5", "", ""])
	racks.wings.ships(racks.wings.list[5])[0].damageable.kill()
	assert_eq(_recalled()[5], "RECALLED 0 OF 4", "one lost on the way is not waited for")
	var read: Dictionary[String, bool] = {}
	await _fly(200.0, func() -> bool:
		read[_recalled()[2]] = true
		return int(_state(2)["out"]) == 0)
	read[_recalled()[2]] = true
	assert_eq(read.keys().size(), 6, "one after the other: %s" % [read.keys()])
	assert_eq(_recalled().slice(0, 2), ["", ""], "none of them counts for another wing")
	assert_eq(CapitalStatus.wing_rows([_state(2)])[0]["state"], "RECALLED 5 OF 5", "to the end")
	# The other was still dropping when it was called, so it is home later.
	await _fly(200.0, func() -> bool: return int(_state(5)["out"]) == 0)
	assert_eq(_recalled()[5], "RECALLED 4 OF 4")
	await _fly(RecallCount.SHOWN_S + 1.0, func() -> bool: return false)
	assert_eq(_recalled(), ["", "", "", "", "", "", "", ""])
	assert_eq(CapitalStatus.wing_rows([_state(2)])[0]["state"], "ABOARD")
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, 1))
	assert_eq(_recalled()[1], "RECALLED 0 OF 5")
	assert_true(main.own_ship.order_wings(cap, Order.FORM_UP, 1))
	assert_eq(_recalled()[1], "", "another order ends the count")


func _recalled() -> Array:
	return WingPage.states(cap).map(WingPage.recalled_text)


func test_a_recall_ends_for_those_who_find_no_rack() -> void:
	if racks == null:
		return
	for wing: int in [1, 2]:
		assert_true(main.own_ship.order_wings(cap, Order.DEFEND, wing), main.own_ship.notice_text())
	await _fly(60.0, func() -> bool: return racks.sent == 10 and _all_out())
	assert_true(main.own_ship.order_wings(cap, Order.RECALL, 2))
	assert_eq(_recalled()[2], "RECALLED 0 OF 5")
	DockCase.blow(cap, "belly")
	await _fly(2.0, func() -> bool: return false)
	assert_false(racks.has_racks())
	assert_eq(racks.wings.out(racks.wings.list[2]), 5, "they fly on")
	assert_eq(_recalled()[2], "", "and nobody waits for them")
	assert_ne(racks.wings.list[2].order, Order.RECALL)
	assert_eq(CapitalStatus.wing_rows([_state(2)])[0]["state"], "5 OUT, NO RACK LEFT")
