extends TestSteps
## The livery picked in the ship list, in flight: the player's ship wears it from the start, after a respawn and after the pause
## menu's change of ship, on the hull already flying too; a Starfury's or Thunderbolt's is the wing the player leads, with its
## callsigns, its paint and its own Cobra arm; scenes outside free flight keep the usual paint and wing.

const STARFURY: StringName = &"starfury_aurora"
const THUNDERBOLT: StringName = &"ea_thunderbolt"
const SHUTTLE: StringName = &"ea_shuttle"

var main: Main = null
var _saved: Variant = null
var _saved_liveries: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	_saved_liveries = Settings.get_value(FreeFlightLivery.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(STARFURY))
	Settings.set_value(FreeFlightLivery.SETTING, "")


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)
	Settings.set_value(FreeFlightLivery.SETTING, _saved_liveries)


func _main(scenario: String = ScenarioLoader.FREE_FLIGHT_PATH, ship: StringName = &"", allies: int = 4) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = scenario
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = allies
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)


# What the hull is drawn with, not only what the ship says it wears.
func _drawn(ship: Ship) -> Array:
	return [ship.hull.get_instance_shader_parameter(&"livery_primary"), ship.hull.get_instance_shader_parameter(&"livery_pattern"),
			ship.hull.get_instance_shader_parameter(&"livery_number")]


func _paint(type: StringName, key: String) -> Array:
	var livery: Livery = FreeFlightLivery.paint(type, key)
	return [Livery.shader_value(livery.primary), livery.pattern_index, livery.number]


func _callsigns() -> PackedStringArray:
	var out := PackedStringArray()
	for member: Combatant in main.wings.player_wing().members():
		out.append(member.display_name)
	return out


func test_a_start_and_a_respawn_wear_the_pick_and_lead_its_wing() -> void:
	FreeFlightLivery.store(STARFURY, "beta")
	await _main()
	assert_eq(_drawn(main.ship), _paint(STARFURY, "beta"))
	var wing: Wing = main.wings.player_wing()
	assert_eq(wing.callsign(0), "BETA 1", "the player is Beta 1")
	main.wings.replenish()
	assert_eq(_callsigns(), PackedStringArray(["BETA 2", "BETA 3", "BETA 4"]))
	for member: Combatant in wing.members():
		assert_eq(member.ship.livery.wing, "beta", "%s in Beta's paint" % member.display_name)
	assert_true(String(main.wings.give_order(AiContext.Order.FORM_ON_ME)["line"]).begins_with("BETA 2:"), "comms name the wing")
	assert_eq(main.services.launch_arm("alpha"), "beta", "and launch from Beta's arm")
	main.respawn()
	await _ticks(2)
	assert_eq(_drawn(main.ship), _paint(STARFURY, "beta"), "after a respawn too")
	assert_eq(main.wings.player_wing().name, "BETA")


func test_the_player_launches_from_the_arm_of_their_wing() -> void:
	FreeFlightLivery.store(STARFURY, "delta")
	await _main()
	assert_eq(main.services.start_with_hull_launch(), "")
	assert_true(main.services.launches.is_launching("delta"))
	assert_false(main.services.launches.is_launching("alpha"))


func test_the_pause_list_repaints_the_ship_flying_and_renames_its_wing() -> void:
	await _main()
	main.wings.replenish()
	assert_eq(_callsigns(), PackedStringArray(["ALPHA 2", "ALPHA 3", "ALPHA 4"]))
	var ship: Ship = main.ship
	main.pause_menu.open()
	var page: ShipListScreen = main.pause_menu.open_ship_change()
	page.step_livery(-1)
	assert_eq(_drawn(main.ship), _paint(STARFURY, "alpha"), "nothing changes until the ship is chosen")
	page.button_of(STARFURY).pressed.emit()
	assert_false(main.pause_menu.is_open())
	assert_eq(main.ship, ship, "the same hull")
	assert_eq(main.ship_swap.swaps, 0)
	assert_eq(_drawn(ship), _paint(STARFURY, "zeta"), "in the new paint")
	assert_eq(_callsigns(), PackedStringArray(["ZETA 2", "ZETA 3", "ZETA 4"]))
	for member: Combatant in main.wings.player_wing().members():
		assert_eq(member.targetable.display_name, member.display_name, "on the HUD too")
		assert_eq(member.ship.livery.wing, "zeta")
		assert_eq(member.ship.livery.number, int(member.display_name.get_slice(" ", 1)), "the number of its callsign")


func test_back_in_the_pause_list_drops_the_pick() -> void:
	await _main()
	main.pause_menu.open()
	main.pause_menu.open_ship_change().step_livery(1)
	main.pause_menu.frame().go_back()
	assert_eq(_drawn(main.ship), _paint(STARFURY, "alpha"))
	assert_eq(FreeFlightLivery.chosen(STARFURY), "alpha")


func test_each_fighter_brings_its_own_wing_through_a_swap() -> void:
	FreeFlightLivery.store(THUNDERBOLT, "delta")
	await _main()
	main.wings.replenish()
	assert_eq(main.ship_swap.swap_to(THUNDERBOLT), "")
	await _ticks(2)
	assert_eq(_drawn(main.ship), _paint(THUNDERBOLT, "delta"))
	assert_eq(_callsigns(), PackedStringArray(["DELTA 2", "DELTA 3", "DELTA 4"]))
	assert_eq(main.ship_swap.swap_to(STARFURY), "")
	await _ticks(2)
	assert_eq(_drawn(main.ship), _paint(STARFURY, "alpha"))
	assert_eq(main.wings.player_wing().name, "ALPHA")


func test_the_shuttle_changes_paint_only_and_the_wing_comes_back_under_the_new_name() -> void:
	await _main()
	main.wings.replenish()
	assert_eq(main.ship_swap.swap_to(SHUTTLE, "ea_asimov"), "")
	await _ticks(2)
	assert_eq(_drawn(main.ship), _paint(SHUTTLE, "ea_asimov"))
	assert_null(main.wings.player_wing(), "a shuttle leads no wing")
	assert_eq(main.ship_swap.swap_to(SHUTTLE, "standard"), "")
	assert_eq(main.ship.livery.number, 3, "the standard shuttle's own number")
	assert_eq(main.ship_swap.swap_to(STARFURY, "beta"), "")
	await _ticks(2)
	var wing: Wing = main.wings.player_wing()
	assert_eq(wing.name, "BETA")
	assert_true(wing.leader.is_player)
	for member: Combatant in wing.members():
		assert_true(member.display_name.begins_with("BETA "), member.display_name)
		assert_eq(member.ship.livery.wing, "beta")


func test_a_renamed_wing_gives_no_callsign_twice() -> void:
	await _main(ScenarioLoader.FREE_FLIGHT_PATH, &"", 5)
	var other: Combatant = main.ships.acquire("BETA 3", UniversePos.new(4000.0, 0.0, 0.0), Basis.IDENTITY,
			Vector3.ZERO, null, ShipPool.ALLY_TYPE)
	assert_not_null(other)
	main.wings.replenish()
	assert_eq(main.ship_swap.swap_to(STARFURY, "beta"), "")
	assert_eq(_callsigns(), PackedStringArray(["BETA 2", "BETA 5", "BETA 4"]), "3 is taken, so the next free one")


func test_a_wingman_on_its_way_to_the_dock_is_still_found_there() -> void:
	await _main()
	main.wings.replenish()
	var member: Combatant = main.wings.player_wing().members()[0]
	assert_eq(main.docking.start_wingman(member), "")
	assert_eq(main.ship_swap.swap_to(STARFURY, "delta"), "")
	assert_eq(member.display_name, "DELTA 2")
	assert_not_null(main.docking.visit_of("DELTA 2"))
	assert_null(main.docking.visit_of("ALPHA 2"))


func test_other_scenes_keep_the_usual_paint_and_wing() -> void:
	FreeFlightLivery.store(STARFURY, "beta")
	await _main("res://data/scenarios/combat_sandbox.json")
	assert_eq(main.ship.livery.describe(), "alpha 01 (bands)")
	assert_eq(main.wings.player_wing().name, "ALPHA")
	assert_eq(main.services.launch_arm("alpha"), "alpha")


func test_the_console_changes_the_livery() -> void:
	await _main()
	assert_eq(DebugConsole.registry.read("ship_choice.livery")["value"], "alpha")
	assert_eq(DebugConsole.registry.read("ship_choice.liveries")["value"], "alpha, beta, delta, zeta")
	assert_string_contains(_exec("changeship starfury_aurora beta").text(), "Beta wing")
	assert_eq(DebugConsole.registry.read("ship_choice.livery")["value"], "beta")
	assert_false(_exec("changeship starfury_aurora gamma").ok, "no such wing")
	assert_eq(main.ship.livery.wing, "beta")
	assert_false(_exec("changeship ea_omega beta").ok, "a ship with one livery")
	assert_eq(main.player_type(), STARFURY, "and no ship is changed")
