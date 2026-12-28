extends GutTest
## Every catalogue capital's order ring offers only the orders it can carry out (M10-T77, Q171): attack only with guns, launch
## and recall only with fighters aboard, no military order for a civilian, jump out only with its own jump engine (not the Nova,
## the Asimov or the smaller Vorchan) or by fading (the battlecrabs). The table names each hull's ring; a capital added to the
## catalogue needs a row.

## Each catalogue capital's ring, in ring order.
const EXPECTED: Dictionary = {
	&"raider_strike_carrier": [&"hold", &"jump", &"sitrep"],  # no guns; its raiders launch by its own logic, not a hangar
	&"capital_test_cruiser": [&"attack", &"escort", &"hold", &"jump", &"sitrep"],
	&"ea_omega": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"ea_nova": [&"attack", &"launch", &"recall", &"escort", &"hold", &"sitrep"],
	&"ea_hyperion": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"ea_warlock": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"ea_asimov": [&"hold", &"sitrep"],
	&"ea_explorer": [&"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"ea_mining_transport": [&"hold", &"sitrep"],
	&"ea_earthforce_one": [&"hold", &"sitrep"],
	&"centauri_vorchan": [&"attack", &"escort", &"hold", &"sitrep"],
	&"centauri_vorchan_ii": [&"attack", &"escort", &"hold", &"jump", &"sitrep"],
	&"centauri_primus": [&"attack", &"escort", &"hold", &"jump", &"sitrep"],
	&"centauri_primus_driver": [&"attack", &"escort", &"hold", &"jump", &"sitrep"],
	&"minbari_sharlin": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"isa_victory": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"isa_whitestar": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"narn_gquan": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"drazi_stormfalcon": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"drakh_raider": [&"attack", &"escort", &"hold", &"sitrep"],
	&"drazi_sunhawk": [&"attack", &"escort", &"hold", &"sitrep"],
	&"drazi_warbird": [&"attack", &"escort", &"hold", &"sitrep"],
	&"vree_xill": [&"attack", &"escort", &"hold", &"sitrep"],
	&"brakiri_avioki": [&"attack", &"escort", &"hold", &"jump", &"sitrep"],
	&"shadow_battlecrab": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"shadow_battlecrab_1500": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"shadow_battlecrab_2000": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
	&"shadow_scout": [&"attack", &"escort", &"hold", &"jump", &"sitrep"],
	&"drakh_carrier": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],  # its raiders hang on racks, no hangar
	&"varn_exile": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],  # it comes apart and joins again
	&"varn_exile_corner": [&"attack", &"escort", &"hold", &"sitrep"],
	&"varn_exile_bridge": [&"attack", &"escort", &"hold", &"sitrep"],
	&"vorlon_destroyer": [&"attack", &"escort", &"hold", &"jump", &"sitrep"],
	&"vorlon_heavy_cruiser": [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"],
}
## The ring's labels by order.
const LABELS: Dictionary = {&"attack": "ATTACK", &"launch": "LAUNCH WING", &"recall": "RECALL", &"escort": "ESCORT",
		&"hold": "HOLD POSITION", &"jump": "JUMP OUT", &"sitrep": "SITREP"}


func test_every_catalogue_capital_offers_only_what_it_can_carry_out() -> void:
	var types: Array[StringName] = ShipCatalog.data().ids_where("role", "capital")
	assert_eq(types.size(), EXPECTED.size(), "a row per catalogue capital: %s" % [types])
	for type: StringName in types:
		assert_true(EXPECTED.has(type), "%s has a row" % type)
		var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "TEST", Vector3.ZERO)
		assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
		if cap == null or not EXPECTED.has(type):
			continue
		var orders: Array[StringName] = CapitalOrderSet.of_ship(cap)
		var want: Array[StringName] = []
		want.assign(EXPECTED[type])
		assert_eq(orders, want, "%s's orders" % type)
		var labels: Array[String] = []
		for entry: Dictionary in CapitalOrders.page(orders, [], "my target"):
			labels.append(str(entry["label"]))
		var want_labels: Array[String] = []
		for order: StringName in want:
			want_labels.append(str(LABELS[order]))
		assert_eq(labels, want_labels, "%s's ring" % type)
		assert_eq(orders.has(&"jump"), cap.can_open_jump_point() or CapitalData.fades(type), "%s: jump out only with its own jump engine, or by fading" % type)
		if cap.civilian:
			for order: StringName in [&"attack", &"launch", &"recall", &"escort"]:
				assert_false(orders.has(order), "%s is a civilian: no %s" % [type, order])
		cap.free()
	for type: StringName in [&"ea_nova", &"ea_asimov", &"centauri_vorchan"]:
		assert_false((EXPECTED[type] as Array).has(&"jump"), "%s opens no jump point of its own (Q171)" % type)
