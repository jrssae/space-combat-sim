extends TestSteps
## Free flight's own wing launches in parts: the comms ring asks how many, those form up on the player, more may follow up to the whole
## wing, and the bay's racks lack just the ones that fly.

const STARFURY: StringName = &"starfury_aurora"
const THUNDERBOLT: StringName = &"ea_thunderbolt"

var main: Main = null
var source: FakeInputSource = null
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


# The player in `ship` launched, from its wing's arm when it has one, and handed over, alone.
func _start(ship: StringName = STARFURY) -> void:
	source = FakeInputSource.new()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.ally_pool_size = 24
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	assert_eq(main.services.start_with_hull_launch(), "")
	await _ticks(2)
	main.launches.skip()
	await _all_away()


func _press(action: StringName) -> void:
	source.hold(action)
	await _ticks(2)
	source.release(action)
	await _ticks(2)


# Every launch over: its fighters are away and its doors shut.
func _all_away() -> void:
	for i: int in 60:
		if main.launches.launches.is_empty():
			return
		await _ticks(60)
	assert_true(main.launches.launches.is_empty(), "every fighter is away")


func _parked() -> Array:
	return (main.services.scene_root.get_node(NodePath(LaunchRackWing.NODE_NAME)) as LaunchRackWing).parked().map(
			func(m: MeshInstance3D) -> int: return int(m.get_instance_shader_parameter(&"livery_number")))


func _out(wing: Wing = null) -> Array:
	var numbers: Array = (wing if wing != null else main.wings.player_wing()).members().map(
			func(c: Combatant) -> int: return int(Livery.parse_name(c.display_name)[1]))
	numbers.sort()
	return numbers


func _labels() -> Array:
	return main.comms.menu.radial.slots().map(func(e: Dictionary) -> String: return e["label"])


# The labels that can be picked.
func _lit() -> Array:
	return main.comms.menu.radial.slots().filter(func(e: Dictionary) -> bool: return not bool(e.get("off", false))).map(
			func(e: Dictionary) -> String: return e["label"])


# Picks the entry called `label` of the ring on screen, by its key.
func _pick(label: String) -> void:
	assert_has(_labels(), label)
	await _press(InputAdapter.RADIAL_ENTRIES[maxi(_labels().find(label), 0)])


func test_the_ring_asks_how_many_and_those_form_up_while_the_rest_stay_on_their_racks() -> void:
	await _start()
	assert_eq(_parked(), range(2, 13))
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), CommsMenuDirector.CALL_TITLE, "nobody to order yet")
	assert_eq(_labels(), ["LAUNCH ALPHA", "BABYLON 5"])
	await _pick("LAUNCH ALPHA")
	assert_eq(main.comms.menu.page_title(), "LAUNCH ALPHA")
	assert_eq(_labels(), ["1", "2", "3", "5", "7", "ALL"])
	assert_eq(_lit(), _labels(), "the whole wing is aboard")
	assert_eq(main.comms.menu.radial.slots()[5]["sub"], "11 left")
	await _pick("2")
	assert_false(main.comms.is_open())
	assert_eq(main.station_commands.last_line, "Alpha 2 and 3, cleared to launch. Form up on your leader.")
	assert_eq(_out(), [2, 3])
	assert_eq(main.wings.player_wing().order, AiContext.Order.FORM_ON_ME)
	await _ticks(2)
	assert_eq(_parked(), range(4, 13), "just those two are gone from the racks")
	assert_eq((main.launches.launches[0]["seq"] as LaunchSequence).fighters.size(), 2)
	await _all_away()
	assert_eq(_parked(), range(4, 13), "and the others stay")
	assert_eq(_out(), [2, 3], "both fly")


func test_later_calls_add_more_and_what_is_not_there_is_dimmed() -> void:
	await _start()
	assert_true(main.station_commands.run_payload("station:launch:alpha:5")["ok"])
	assert_eq(main.station_commands.last_line, "Alpha 2 through 6, cleared to launch. Form up on your leader.")
	assert_false(main.station_commands.run_payload("station:launch:alpha:1")["ok"], "one launch of a wing at a time")
	assert_eq(main.station_commands.last_line, "Alpha Wing is still launching. Call again when they are clear.")
	await _all_away()
	main.wings.give_order(AiContext.Order.COVER_ME)
	assert_true(main.station_commands.run_payload("station:launch:alpha:3")["ok"])
	assert_eq(_out(), range(2, 10))
	assert_eq(main.wings.player_wing().order, AiContext.Order.COVER_ME, "they fly the order the wing has")
	await _ticks(2)
	assert_eq(_parked(), range(10, 13))
	await _all_away()
	assert_eq(_out(), range(2, 10), "the second row alone launches too")
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(main.comms.menu.page_title(), "WING ORDERS")
	assert_has(_labels(), "DOCK", "near the bay the ring is full")
	await _pick("BABYLON 5")
	assert_eq(_labels()[0], "LAUNCH ALPHA", "so it comes first of Babylon 5's")
	await _pick("LAUNCH ALPHA")
	assert_eq(_lit(), ["1", "2", "3", "ALL"])
	await _pick("5")
	assert_true(main.comms.is_open(), "a dimmed number does nothing")
	assert_eq(main.comms.menu.page_title(), "LAUNCH ALPHA")
	assert_false(main.launches.is_launching("alpha"))
	await _pick("ALL")
	assert_eq(main.station_commands.last_line, "Rest of Alpha Wing, cleared to launch. Form up on your leader.")
	assert_eq(_out(), range(2, 13))
	await _all_away()
	assert_eq(_parked(), [], "all fly")
	assert_false(main.station_commands.run(&"launch", "alpha")["ok"])
	assert_eq(main.station_commands.last_line, "Negative. Alpha Wing is already out.")
	await _press(InputAdapter.COMMS_MENU)
	await _pick("BABYLON 5")
	assert_does_not_have(_labels(), "LAUNCH ALPHA", "nobody is left")
	await _press(InputAdapter.RADIAL_BACK)
	await _press(InputAdapter.RADIAL_BACK)


func test_more_than_are_left_launches_the_rest_and_says_so() -> void:
	await _start()
	assert_true(main.station_commands.run_payload("station:launch:alpha:7")["ok"])
	await _all_away()
	assert_true(main.station_commands.run_payload("station:launch:alpha:7")["ok"], "chosen before the others left")
	assert_eq(main.station_commands.last_line, "There are not that many left in the bay. Launching the rest of Alpha Wing.")
	assert_eq(_out(), range(2, 13))


func test_the_choice_is_babylon_5s_own_command_too() -> void:
	await _start()
	await _press(InputAdapter.COMMS_MENU)
	await _pick("BABYLON 5")
	await _pick("LAUNCH WING")
	assert_eq(_labels(), ["ALPHA", "BETA", "DELTA", "ZETA", "ALL"])
	await _pick("ALPHA")
	assert_eq(main.comms.menu.page_title(), "LAUNCH ALPHA")
	await _pick("1")
	assert_eq(main.station_commands.last_line, "Alpha 2, cleared to launch. Form up on your leader.")
	await _ticks(2)
	assert_eq(_parked(), range(3, 13))


func test_a_change_of_ship_in_between_keeps_count_of_both_wings() -> void:
	await _start()
	assert_true(main.station_commands.run_payload("station:launch:alpha:2")["ok"])
	await _all_away()
	assert_eq(main.ship_swap.swap_to(THUNDERBOLT, "delta"), "")
	await _ticks(2)
	assert_eq(_parked().size(), 11, "all of Delta")
	assert_eq(main.station_commands.own_wing(), "delta")
	assert_eq(main.launches.wings.left("delta"), 11)
	assert_true(main.station_commands.run_payload("station:launch:delta:3")["ok"])
	assert_eq(_out(), [2, 3, 4])
	await _all_away()
	assert_eq(_parked(), range(5, 13))
	assert_eq(main.ship_swap.swap_to(STARFURY, "alpha"), "")
	await _ticks(2)
	assert_eq(_out().size(), 2, "the two of Alpha form up again")
	assert_eq(main.launches.wings.left("alpha"), 9)
	assert_eq(_parked().size(), 9)
	assert_true(main.station_commands.run_payload("station:launch:alpha:9")["ok"])
	assert_eq(main.station_commands.last_line, "Rest of Alpha Wing, cleared to launch. Form up on your leader.")
	assert_eq(_out().size(), 11)
	await _ticks(2)
	assert_eq(_parked(), [])


func test_a_raid_on_the_station_brings_another_wing_and_leaves_the_players_own_to_him() -> void:
	await _start()
	assert_true(main.station_commands.run_payload("station:launch:alpha:2")["ok"])
	await _all_away()
	assert_eq(main.traffic.scramble_for_raid(), "")
	assert_true(main.launches.is_launching("beta"), "Beta goes")
	assert_eq(_out(), [2, 3], "his own stay with him")
	assert_eq(main.wings.player_wing().order, AiContext.Order.FORM_ON_ME)
	assert_eq(_parked(), range(4, 13), "and the rest on their racks")
	assert_eq(main.launches.wings.left("alpha"), 9)


func test_a_lost_fighter_has_a_successor_aboard() -> void:
	await _start()
	assert_true(main.station_commands.run_payload("station:launch:alpha:2")["ok"])
	await _all_away()
	main.wings.player_wing().members()[0].damageable.kill()
	await _ticks(5)
	assert_eq(main.launches.wings.left("alpha"), 10)
	assert_eq(_parked().size(), 10)


# Nobody but a pilot in a wing's livery has a wing to launch on the first ring: it is Babylon 5's own, whose page launches any.
func test_only_a_pilot_in_a_wings_livery_is_offered_a_wing_first(p: Array = use_parameters([
		[STARFURY, FreeFlightLivery.UNAFFILIATED], [THUNDERBOLT, FreeFlightLivery.UNAFFILIATED], [&"minbari_nial", ""], [&"ea_omega", ""]])) -> void:
	if not String(p[1]).is_empty():
		FreeFlightLivery.store(p[0], p[1])
	await _start(p[0])
	assert_eq(main.services.player_hull, p[0])
	assert_eq(main.station_commands.launch_entry(), {})
	for tick: int in 3600:  # some hulls leave the bay in a longer shot
		if main.comms.why_not().is_empty():
			break
		await get_tree().physics_frame
	await _press(InputAdapter.COMMS_MENU)
	assert_true(main.comms.is_open(), main.comms.why_not())
	assert_eq(_labels().filter(func(label: String) -> bool: return label.begins_with("LAUNCH ") and label != "LAUNCH WING"), [])


func test_the_wing_offered_is_the_one_of_the_livery_flown() -> void:
	FreeFlightLivery.store(THUNDERBOLT, "delta")
	await _start(THUNDERBOLT)
	await _press(InputAdapter.COMMS_MENU)
	assert_eq(_labels(), ["LAUNCH DELTA", "BABYLON 5"])
