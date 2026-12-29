extends TestSteps
## The wing-hull rule (M10 Q120): only the Starfuries and the Thunderbolt fly in a Starfury wing. In any other free-flight hull
## the player flies alone: no wing, no wingman joins it, no order, roster or replenish reaches it. In a Starfury or a
## Thunderbolt it leads ALPHA. A change of ship hands the flight to its first wingman and takes it back; a ship of another
## kind is refused a place in a Starfury wing.

const ALLY: StringName = ShipPool.ALLY_TYPE
const SHUTTLE: StringName = &"ea_shuttle"
const THUNDERBOLT: StringName = &"ea_thunderbolt"

var main: Main = null
var _saved: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	ContactScan.invalidate()


# Free flight in `ship`, with `allies` pooled allied Starfuries so a replenish can fill the wing.
func _main(ship: StringName, allies: int = 3) -> Main:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = allies
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	return main


func _non_wing_hulls() -> Array[StringName]:
	var out: Array[StringName] = []
	for type: StringName in FreeFlightShips.types():
		if not ShipCatalog.is_wing_hull(type):
			out.append(type)
	return out


# Nothing that reaches a wing reaches the player: no wing, no wingman launched at a wave, no order, no roster, no comms ring.
func _assert_flies_alone(type: StringName) -> void:
	assert_true(main.wings.player_flies_alone, "%s flies alone" % type)
	assert_null(main.wings.player_wing(), "%s has no wing" % type)
	for wing: Wing in main.wings.wings:
		assert_ne(wing.leader, main.combatant, "%s leads no wing" % type)
	main.waves.wave_started.emit(2, "TEST WAVE")
	assert_eq(main.wings.replenish().size(), 0, "%s: no wingman is launched" % type)
	assert_eq(main.ships.alive(ALLY).size(), 0, "%s: no ally in play" % type)
	assert_false(main.wings.give_order(AiContext.Order.FORM_ON_ME)["ok"], "%s: no order to give" % type)
	assert_eq(main.wings.hud_roster(), [] as Array[Dictionary], "%s: the HUD shows no wing" % type)
	assert_false(_exec("wing").ok, "%s: the console says there is no wing" % type)
	_assert_no_wing_orders_on_the_menu(type)
	assert_false(get_tree().paused, "and it did not pause the game")


# The comms menu refuses for want of a wing. Only a capital with turrets, a jump point of its own, a fade or a hold, or a freighter with
# guns in its pods, opens it, on its own ship's orders (Q207, Q647), and no wing order is among them.
func _assert_no_wing_orders_on_the_menu(type: StringName) -> void:
	var refused: String = main.comms.open()
	var capital: CapitalShip = main.own_ship.flown()
	var orders: bool = capital != null and (TurretOrders.weapons_of(capital) > 0 or capital.can_open_jump_point()
			or CapitalData.fades(capital.type_id) or (capital.poses != null and capital.poses.opens_by_order()))
	orders = orders or main.combatant.gun_pods != null
	if not orders:
		assert_string_contains(refused, "no wing", "%s: the comms menu has no wing orders" % type)
		return
	assert_eq(refused, "", "%s: its own orders" % type)
	assert_string_starts_with(main.comms.menu.page_title(), "YOUR SHIP", str(type))
	var shown: PackedStringArray = main.comms._console_entries()
	assert_gt(shown.size(), 0, str(type))
	for order: Dictionary in CommsMenu.wing_orders(true):
		assert_false(shown.has(str(order["label"]).to_lower()), "%s: no %s" % [type, order["label"]])
	main.comms.close()


func test_a_player_in_any_non_wing_hull_has_no_wing_and_no_wingmen_join_it() -> void:
	var hulls: Array[StringName] = _non_wing_hulls()
	assert_eq(hulls.size(), FreeFlightShips.types().size() - 2, "every free-flight hull but the Starfury and the Thunderbolt")
	await _main(hulls[0])
	_assert_flies_alone(hulls[0])
	for type: StringName in hulls:
		assert_eq(main.ship_swap.swap_to(type), "", "%s swaps in" % type)
		await _ticks(2)
		_assert_flies_alone(type)
	assert_push_error_count(0)


func test_the_starfury_leads_alpha_and_its_wingmen_join() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	_assert_leads_a_full_alpha()


func test_the_thunderbolt_leads_alpha_and_its_wingmen_join() -> void:
	await _main(THUNDERBOLT)
	_assert_leads_a_full_alpha()


func _assert_leads_a_full_alpha() -> void:
	assert_false(main.wings.player_flies_alone)
	var wing: Wing = main.wings.player_wing()
	assert_not_null(wing)
	assert_eq(wing.name, Wing.DEFAULT_NAME)
	assert_eq(wing.leader, main.combatant, "the player leads ALPHA")
	main.waves.wave_started.emit(2, "TEST WAVE")
	assert_eq(wing.members().size(), 3, "a wave start fills its slots")
	assert_eq(main.wings.hud_roster().size(), 3, "the HUD shows them")
	assert_true(main.wings.give_order(AiContext.Order.FORM_ON_ME)["ok"])


func test_a_swap_to_a_shuttle_hands_the_flight_over_and_a_starfury_retakes_it() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var wing: Wing = main.wings.player_wing()
	assert_eq(main.wings.replenish().size(), 3)
	var second: Combatant = wing.member_at(1)
	assert_eq(second.display_name, "ALPHA 2")
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	await _ticks(2)
	assert_null(main.wings.player_wing(), "the shuttle leaves the wing")
	assert_true(main.wings.wings.has(wing), "the flight stays in the world")
	assert_eq(wing.leader, second, "under its first wingman")
	assert_eq(wing.members().size(), 2, "with the other two on it")
	for member: Combatant in wing.members():
		var pilot := member.driver.brain as AiPilot
		assert_eq(pilot.context.leader_id, second.targetable.get_instance_id(), "%s follows ALPHA 2" % member.display_name)
	assert_eq(main.wings.hud_roster(), [] as Array[Dictionary], "the player's HUD shows no wing")
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(2)
	assert_eq(main.wings.player_wing(), wing, "the Starfury takes the same flight back")
	assert_eq(wing.leader, main.combatant)
	assert_eq(wing.members().size(), 3, "ALPHA 2 flies a slot again")
	assert_gt(wing.slot_of(second), 0)
	assert_eq(main.wings.hud_roster().size(), 3)
	assert_push_error_count(0)


func test_a_flight_handed_over_by_a_swap_engages_at_will() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var wing: Wing = main.wings.player_wing()
	assert_eq(main.wings.replenish().size(), 3)
	assert_true(main.wings.give_order(AiContext.Order.FORM_HOLD_FIRE)["ok"], "form up, hold fire")
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	await _ticks(2)
	assert_ne(wing.leader, main.combatant, "an AI lead has the flight")
	assert_eq(wing.order, AiContext.Order.ENGAGE_AT_WILL, "the new lead's flight engages at will")
	for member: Combatant in wing.members():
		var pilot := member.driver.brain as AiPilot
		assert_eq(pilot.context.order, AiContext.Order.ENGAGE_AT_WILL, "%s engages at will" % member.display_name)
	assert_eq(main.ship_swap.swap_to(ShipCatalog.PLAYER_TYPE), "")
	await _ticks(2)
	assert_eq(wing.leader, main.combatant, "the Starfury retakes the flight")
	assert_eq(wing.order, AiContext.Order.FORM_ON_ME, "and it forms up on the player again")


func test_a_flight_lost_while_in_the_shuttle_leaves_an_empty_alpha_that_fills() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	await _ticks(2)
	assert_eq(main.wings.wings, [] as Array[Wing], "an empty wing has nobody to lead it on")
	assert_eq(main.ship_swap.swap_to(THUNDERBOLT), "")
	await _ticks(2)
	var wing: Wing = main.wings.player_wing()
	assert_not_null(wing, "the Thunderbolt leads a wing again")
	assert_eq(wing.name, Wing.DEFAULT_NAME)
	assert_eq(wing.leader, main.combatant)
	main.waves.wave_started.emit(2, "TEST WAVE")
	assert_eq(wing.members().size(), 3, "and it fills as the player's wing always does")


func test_a_starfury_to_thunderbolt_swap_keeps_the_wing() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var wing: Wing = main.wings.player_wing()
	main.wings.replenish()
	assert_eq(main.ship_swap.swap_to(THUNDERBOLT), "")
	await _ticks(2)
	assert_eq(main.wings.player_wing(), wing)
	assert_eq(wing.leader, main.combatant, "the Thunderbolt leads it")
	assert_eq(wing.members().size(), 3)


func test_a_ship_of_another_kind_is_refused_a_place_in_a_starfury_wing() -> void:
	await _main(ShipCatalog.PLAYER_TYPE)
	var wing: Wing = main.wings.player_wing()
	assert_true(_exec("spawn raider ai 3000").ok)
	var raider: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	assert_string_contains(main.wings.hull_refusal(wing, raider), "only Starfuries and Thunderbolts")
	assert_eq(main.wings.add_member(wing, raider), -1, "the player's wing refuses a raider")
	assert_null(main.wings.join(wing.name, raider), "so does a scenario join")
	assert_push_warning_count(1)
	assert_eq(wing.members().size(), 0)
	var ally: Array[Combatant] = main.wings.replenish()
	assert_eq(ally.size(), 3)
	var red: Wing = main.wings.create_wing("RED", raider)
	assert_string_contains(main.wings.hull_refusal(red, ally[0]), "no wing of other hulls", "and a raider group takes no Starfury")
