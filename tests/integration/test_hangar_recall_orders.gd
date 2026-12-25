extends HangarRecallCase
## Orders that cross a recall: those aboard launch again while others of their wing are still in line, a wing on its way home
## takes new orders, and a launch and a recall on one bay each get their turn.


# What the comms menu's page for wing `index` offers.
func _offered(index: int) -> Array:
	var of: Array[Dictionary] = WingPage.states(cap).filter(func(w: Dictionary) -> bool: return index in [WingPage.ALL, w["index"]])
	return (WingPage.orders(cap, index, of, "")["entries"] as Array).map(func(e: Dictionary) -> String: return e["label"])


func _order(order: int, index: int) -> bool:
	return main.own_ship.order_wings(cap, order, index)


func test_half_a_wing_launches_again_while_the_rest_is_in_line_and_is_recalled_again() -> void:
	await _start(&"ea_omega")
	assert_eq(wings.launch(0), 8)
	await _all_out()
	assert_does_not_have(_offered(0), "LAUNCH", "nobody aboard to launch")
	assert_true(_order(Order.RECALL, WingPage.ALL))
	await _fly(120.0, func() -> bool: return cap.hangar.recoveries >= 4)
	assert_gt(int(wings.state(0)["out"]), 0, "some are still in line")
	assert_has(_offered(0), "LAUNCH", "the menu offers those aboard")
	assert_has(_offered(WingPage.ALL), "LAUNCH")
	assert_true(_order(WingPage.LAUNCH, 0))
	assert_eq(wings.state(0)["order"], &"defend", "the recall is off")
	await _fly(180.0, func() -> bool: return cap.hangar.returning_count() == 0 and cap.hangar.held_ships().is_empty() and int(wings.state(0)["out"]) == 8)
	assert_eq(int(wings.state(0)["out"]), 8, "the whole wing is out again, those too that were cleared in when the recall was called off")
	assert_true(_order(Order.RECALL, 0))
	await _fly(200.0, func() -> bool: return cap.hangar.out_count() == 0)
	assert_eq([int(wings.state(0)["aboard"]), int(wings.state(0)["ready"])], [8, 8], "all home, all ready")


func test_a_recalled_wing_not_yet_aboard_takes_new_orders() -> void:
	await _start(&"isa_whitestar")
	wings.launch()
	await _all_out()
	for order: CarrierWing.Order in [Order.FORM_UP, Order.AT_WILL, Order.DEFEND]:
		for combatant: Combatant in wings.list[0].flying():  # far enough out that nobody is cleared in at once
			combatant.ship.reset_to(Transform3D(combatant.ship.global_basis, combatant.ship.global_position + cap.global_basis.x * 2000.0))
			combatant.ship.linear_velocity = cap.linear_velocity
		_order(Order.RECALL, 0)
		await _fly(1.0)
		assert_eq(cap.hangar.returning_count(), 2)
		assert_has(_offered(0), WingPage.NAMES[order])
		assert_true(_order(order, 0))
		assert_eq([cap.hangar.returning_count(), wings.list[0].order], [0, order], "both turn back")
	_order(Order.RECALL, 0)
	await _fly(150.0, func() -> bool: return cap.hangar.out_count() == 0)
	assert_eq(cap.hangar.fighters_aboard(), 2)


func test_a_recall_while_the_wing_is_still_launching_brings_everyone_home() -> void:
	await _start(&"ea_omega")
	wings.launch(0)
	await _fly(60.0, func() -> bool: return cap.hangar.sent >= 3)
	assert_true(_order(Order.RECALL, 0))
	assert_eq(cap.hangar.queued_count(), 0, "those not yet out stay aboard")
	await _fly(200.0, func() -> bool: return cap.hangar.out_count() == 0)
	assert_eq([cap.hangar.out_count(), int(wings.state(0)["ready"])], [0, 8])


func test_a_launch_waits_its_minute_for_a_long_recall_and_then_goes() -> void:
	await _start(&"ea_omega")
	for index: int in [1, 2, 3]:
		wings.launch(index)
	await _all_out()
	for index: int in [1, 2, 3]:
		wings.give(index, Order.RECALL)
	await _fly(20.0)
	assert_eq(wings.launch(0), 8)
	await _fly(150.0, func() -> bool: return int(wings.state(0)["out"]) == 8)
	assert_eq(int(wings.state(0)["out"]), 8, "the wing is out")
	assert_gt(cap.hangar.returning_count(), 0, "before the last of the recalled ones is home")
	await _fly(300.0, func() -> bool: return cap.hangar.returning_count() == 0 and cap.hangar.out_count() == 8)
	assert_eq([cap.hangar.fighters_aboard(), cap.hangar.out_count()], [24, 8], "and those come in after it")


func test_a_fighter_cleared_in_when_its_recall_is_called_off_docks_and_goes_out_again_under_the_new_order() -> void:
	await _start(&"isa_whitestar")
	wings.launch()
	await _all_out()
	_order(Order.RECALL, 0)
	await _fly(60.0, func() -> bool: return cap.hangar.held_entries().any(func(e: Dictionary) -> bool: return bool(e.get("cleared", false))))
	assert_true(_order(Order.AT_WILL, 0))
	assert_eq(cap.hangar.returning_count(), 1, "the one cleared in still comes")
	await _fly(150.0, func() -> bool: return cap.hangar.recoveries == 1 and int(wings.state(0)["out"]) == 2)
	assert_eq([cap.hangar.recoveries, int(wings.state(0)["out"]), wings.list[0].order], [1, 2, Order.AT_WILL])
