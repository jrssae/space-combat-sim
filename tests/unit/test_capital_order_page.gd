extends GutTest
## The comms menu's page of an allied capital's orders (M10-T77), pure: attack, a carrier's launch ring and recall, escort, hold,
## jump out only for a hull that opens its own point (Q22), and a sitrep; the payloads the director carries out.

const WINGS: Array[Dictionary] = [{"callsign": "Delta", "out": true}, {"callsign": "Echo", "out": false}]


func _labels(page: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in page:
		out.append(str(entry["label"]))
	return out


func test_a_carrier_that_jumps_lists_every_order_one_slice_each() -> void:
	var page: Array[Dictionary] = CapitalOrders.page(WINGS, true, true, "raider 3")
	assert_eq(_labels(page), ["ATTACK", "LAUNCH WING", "RECALL", "ESCORT", "HOLD POSITION", "JUMP OUT", "SITREP"] as Array[String])
	assert_eq(page[0]["sub"], "raider 3", "attack names the designated target")
	var menu := CommsMenu.new()
	menu.set_root_page("EAS AGAMEMNON", page)
	menu.open()
	assert_eq(menu.radial.slice_count(), 7)
	for i: int in page.size():
		if i != 1:
			assert_true(CapitalOrders.is_payload(page[i]["payload"]), _labels(page)[i])


func test_a_warship_with_no_bays_or_own_point_has_neither() -> void:
	var page: Array[Dictionary] = CapitalOrders.page([], false, false, "no target")
	assert_eq(_labels(page), ["ATTACK", "ESCORT", "HOLD POSITION", "SITREP"] as Array[String])


func test_launch_wing_opens_a_ring_of_its_wings_and_all() -> void:
	var menu := CommsMenu.new()
	menu.set_root_page("EAS NOVA", CapitalOrders.page(WINGS, true, true, ""))
	menu.open()
	menu.radial.set_highlight(1)
	assert_true(menu.select().is_empty(), "a ring, not a pick")
	assert_eq(menu.page_title(), "LAUNCH WING")
	assert_eq(menu.radial.slice_count(), 3, "Delta, Echo, All")
	assert_eq(menu.radial.slots()[0]["sub"], "out")
	assert_eq(menu.radial.slots()[1]["sub"], "aboard")
	menu.radial.set_highlight(1)
	assert_eq(menu.select()["payload"], "capital:launch:1", "a wing by its number")


func test_payloads_are_told_apart() -> void:
	assert_true(CapitalOrders.is_payload("capital:hold"))
	assert_false(CapitalOrders.is_payload("station:grid"), "Babylon 5's")
	assert_false(StationCommands.is_payload("capital:hold"))
	assert_false(CapitalOrders.is_payload(AiContext.Order.HOLD_POSITION), "a wing order")
