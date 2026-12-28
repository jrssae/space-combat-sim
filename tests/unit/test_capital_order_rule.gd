extends GutTest
## Who takes the player's orders (M10-T77, Q100, the maintainer's rule): Earth Alliance capitals that are not renegades always
## comply; renegades never do; another faction by the mission's word, else the scenario's, else its relation to the player (an
## ally takes orders, a neutral or hostile one does not); and the scenario's `capital_orders` as data.

const EA: StringName = Factions.EARTH_ALLIANCE
const NARN: StringName = &"narn"
const RENEGADES: StringName = &"renegades"


func after_each() -> void:
	Factions.reset()  # the relations set here are process-wide


func test_earth_alliance_capitals_always_comply() -> void:
	var rule := CapitalOrderRule.new()
	assert_true(rule.takes_orders(EA, EA))
	assert_true(rule.takes_orders(EA, EA, {EA: false}), "a mission cannot refuse them")
	assert_ne(rule.set_for(EA, false), "", "nor a scenario")


func test_renegades_never_take_orders() -> void:
	var rule := CapitalOrderRule.new()
	assert_true(CapitalOrderRule.is_renegade(RENEGADES), "they broadcast the Earth Alliance's transponder")
	assert_false(CapitalOrderRule.is_renegade(EA))
	assert_false(CapitalOrderRule.is_renegade(NARN))
	assert_false(CapitalOrderRule.is_renegade(&"no_such_side"))
	assert_false(rule.takes_orders(EA, RENEGADES))
	assert_false(rule.takes_orders(EA, RENEGADES, {RENEGADES: true}), "whatever a mission says")
	assert_ne(rule.set_for(RENEGADES, true), "", "or a scenario")
	Factions.table().set_relation(EA, RENEGADES, Factions.Relation.FRIENDLY)
	assert_false(rule.takes_orders(EA, RENEGADES), "or the relations")


func test_one_he_only_fights_beside_takes_no_orders_and_no_docking() -> void:
	Factions.table().stand_apart(&"player_side", EA)
	Factions.table().befriend(NARN)
	assert_eq(Factions.relation(&"player_side", NARN), Factions.Relation.FRIENDLY)
	assert_false(CapitalOrderRule.new().takes_orders(&"player_side", NARN))
	assert_false(ShipDockRules.accepts({"accepts": ShipDockRules.ACCEPTS_ALLIED}, &"player_side", NARN))
	assert_true(CapitalOrderRule.new().takes_orders(&"player_side", EA))


func test_another_faction_follows_its_relation_to_the_player() -> void:
	var rule := CapitalOrderRule.new()
	Factions.table().set_relation(EA, NARN, Factions.Relation.FRIENDLY)
	assert_true(rule.takes_orders(EA, NARN), "an ally takes orders")
	Factions.table().set_relation(EA, NARN, Factions.Relation.NEUTRAL)
	assert_false(rule.takes_orders(EA, NARN), "a neutral does not")
	Factions.table().set_relation(EA, NARN, Factions.Relation.HOSTILE)
	assert_false(rule.takes_orders(EA, NARN), "nor a hostile one")


func test_a_scenario_and_then_a_mission_set_it_per_faction() -> void:
	var rule := CapitalOrderRule.new()
	Factions.table().set_relation(EA, NARN, Factions.Relation.NEUTRAL)
	assert_eq(rule.set_for(NARN, true), "")
	assert_true(rule.takes_orders(EA, NARN), "the scenario's word over the relation")
	assert_false(rule.takes_orders(EA, NARN, {NARN: false}), "the mission's word over the scenario's")
	Factions.table().set_relation(EA, NARN, Factions.Relation.FRIENDLY)
	assert_eq(rule.set_for(NARN, false), "")
	assert_false(rule.takes_orders(EA, NARN), "an ally the scenario says no to")
	assert_ne(rule.set_for(&"no_such_side", true), "", "an unknown faction is refused")


func test_a_scenarios_capital_orders_parse() -> void:
	var parsed: Variant = CapitalOrderRule.parse({"narn": true, "centauri": false}, "s: capital_orders")
	assert_true(parsed is Dictionary, str(parsed))
	var table: Dictionary = parsed
	assert_eq(table.size(), 2)
	assert_true(bool(table[NARN]))
	assert_false(bool(table[&"centauri"]))
	assert_true((CapitalOrderRule.parse(null, "s") as Dictionary).is_empty(), "absent: by relation")
	assert_true(CapitalOrderRule.parse({"no_such_side": true}, "s") is String, "an unknown faction")
	assert_true(CapitalOrderRule.parse({"narn": "yes"}, "s") is String, "not a bool")
	assert_true(CapitalOrderRule.parse(["narn"], "s") is String, "not an object")


func test_a_disguised_renegade_shows_its_orders_but_does_not_carry_them_out() -> void:
	# Q101: the menu by the faction the player sees, the deed by the true faction.
	var rule := CapitalOrderRule.new()
	var seen: StringName = Transponder.seen_faction(RENEGADES, EA, EA)
	assert_eq(seen, EA, "it passes for the Earth Alliance")
	assert_true(rule.takes_orders(EA, seen), "so it shows the orders menu")
	assert_false(rule.takes_orders(EA, RENEGADES), "and its captain does not comply")
	assert_false(rule.takes_orders(EA, Transponder.seen_faction(RENEGADES, &"", EA)), "revealed: no menu")
