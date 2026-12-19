extends GutTest
## The comms menu's page of an allied capital's orders (M10-T77), pure: attack, a carrier's launch ring and recall, escort, hold,
## jump out only for a hull that opens its own point (Q22), and a sitrep, each only when the ship can carry it out (Q171); the
## payloads the director carries out.

const WINGS: Array[Dictionary] = [{"callsign": "Delta", "out": true}, {"callsign": "Echo", "out": false}]
const EVERY_ORDER: Array[StringName] = [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"]


func _labels(page: Array[Dictionary]) -> Array[String]:
	var out: Array[String] = []
	for entry: Dictionary in page:
		out.append(str(entry["label"]))
	return out


func test_a_carrier_that_jumps_lists_every_order_one_slice_each() -> void:
	var page: Array[Dictionary] = CapitalOrders.page(EVERY_ORDER, WINGS, "raider 3")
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
	var page: Array[Dictionary] = CapitalOrders.page(CapitalOrderSet.from_traits(false, true, false, false), [], "no target")
	assert_eq(_labels(page), ["ATTACK", "ESCORT", "HOLD POSITION", "SITREP"] as Array[String])


func test_the_orders_follow_what_the_ship_carries() -> void:
	assert_eq(CapitalOrderSet.from_traits(false, true, true, true), EVERY_ORDER, "an armed carrier that jumps: every order")
	assert_eq(CapitalOrderSet.from_traits(false, false, true, true),
			[&"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"] as Array[StringName], "no guns: no attack")
	assert_eq(CapitalOrderSet.from_traits(false, true, true, false),
			[&"attack", &"launch", &"recall", &"escort", &"hold", &"sitrep"] as Array[StringName], "no jump engine: no jump out")
	assert_eq(CapitalOrderSet.from_traits(false, false, false, false), [&"hold", &"sitrep"] as Array[StringName], "nothing to fight with")
	assert_eq(CapitalOrderSet.from_traits(true, true, true, true), [&"hold", &"jump", &"sitrep"] as Array[StringName],
			"a civilian: no military order whatever it carries")
	for order: StringName in [&"attack", &"launch", &"recall", &"escort", &"jump"]:
		assert_ne(CapitalOrderSet.refusal(order), "", "%s has a refusal" % order)
	assert_true(CapitalOrderSet.is_armed({"weapons": [{"kind": "interceptor"}, {"kind": "beam"}]}), "a beam fights ships")
	assert_false(CapitalOrderSet.is_armed({"weapons": [{"kind": "interceptor"}, {"kind": "mine"}]}), "interceptors and mines do not")


func test_launch_wing_opens_a_ring_of_its_wings_and_all() -> void:
	var menu := CommsMenu.new()
	menu.set_root_page("EAS NOVA", CapitalOrders.page(EVERY_ORDER, WINGS, ""))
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
