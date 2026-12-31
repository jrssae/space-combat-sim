extends TestSteps
## The free-flight ship choice (M10-T98, Q116, Q122): the Free flight page's Ship row opens the ship list, a choice there is
## kept in the setting, and the right panel shows the chosen (in the list, the highlighted) hull's turning wireframe; in a free
## flight the pause menu's Change ship page, the same list (absent in the sandbox), swaps the player's ship in place, keeping
## position, heading and velocity, with everything that follows the player following it.

const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")
const SHUTTLE: StringName = &"ea_shuttle"
const FULL_HD: Vector2 = Vector2(1920, 1080)
## A fighter, flat and long hulls, and the largest one, for the wireframe's size.
const FRAMED: Array[StringName] = [&"starfury_aurora", &"drakh_carrier", &"raider_fighter", &"ea_explorer", &"shadow_battlecrab"]
## A ship other than the Starfury, chosen in the list.
var _second: StringName = FreeFlightShips.next(ShipCatalog.PLAYER_TYPE)

var main: Main = null
var _saved: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(FreeFlightShips.SETTING)
	Settings.set_value(FreeFlightShips.SETTING, String(ShipCatalog.PLAYER_TYPE))


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(FreeFlightShips.SETTING, _saved)


func _main(scenario: String = ScenarioLoader.FREE_FLIGHT_PATH, ship: StringName = &"") -> Main:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = scenario
	main.waves_auto_start = false
	main.raider_pool_size = 1
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	return main


func _free_flight_page() -> FreeFlightSelect:
	var frame: MenuFrame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(frame)
	var page := FreeFlightSelect.new()
	page.setup_free_flight()
	frame.set_root(page)
	return page


func _views(frame: MenuFrame) -> Array[Control]:
	return frame.objectives_panel().shown_views()


func _asset(type: StringName) -> String:
	return ShipCatalog.spec_for(type).asset_id


# --- The Free flight page ------------------------------------------------------------------------------------------


func test_the_ship_row_comes_first_and_opens_the_list_on_the_chosen_ship() -> void:
	Settings.set_value(FreeFlightShips.SETTING, String(SHUTTLE))
	var page: FreeFlightSelect = _free_flight_page()
	var row := page.get_child(0) as Button
	assert_eq(row.text, "Ship: EA crew shuttle", "the row before the switches, on the saved ship")
	row.pressed.emit()
	var list := _frame_of(page).current_page() as ShipListScreen
	assert_not_null(list, "the press opens the ship list over the page")
	assert_eq(list.highlighted(), SHUTTLE, "on the chosen ship")
	assert_eq(list.focused_option(), list.button_of(SHUTTLE), "with the focus there")
	assert_string_contains(list.button_of(SHUTTLE).text, ShipListScreen.CURRENT_MARK.strip_edges(), "marked as the current one")
	assert_eq(list.model.ships().size(), FreeFlightShips.SHIPS.size(), "every ship")


func test_choosing_in_the_list_keeps_the_setting_and_comes_back_to_the_page() -> void:
	var page: FreeFlightSelect = _free_flight_page()
	var frame: MenuFrame = _frame_of(page)
	var row := page.get_child(0) as Button
	row.grab_focus()
	var list: ShipListScreen = page.open_ship_list()
	list.button_of(_second).pressed.emit()
	assert_eq(frame.current_page(), page, "the list closes on a choice")
	assert_eq(row.text, "Ship: %s" % FreeFlightShips.display_name(_second))
	assert_eq(Settings.get_value(FreeFlightShips.SETTING), String(_second), "the choice is kept in the setting")
	assert_eq(page.chosen_ship(), _second, "Start asks for it")
	assert_eq(page.focused_option(), row, "the focus back on the row")


func test_back_in_the_list_keeps_the_old_ship() -> void:
	var page: FreeFlightSelect = _free_flight_page()
	var frame: MenuFrame = _frame_of(page)
	var list: ShipListScreen = page.open_ship_list()
	list.jump(&"end")
	assert_ne(list.highlighted(), ShipCatalog.PLAYER_TYPE, "the highlight moved")
	frame.go_back()
	assert_eq(frame.current_page(), page)
	assert_eq(page.chosen_ship(), ShipCatalog.PLAYER_TYPE, "nothing chosen")
	assert_eq(Settings.get_value(FreeFlightShips.SETTING), "starfury_aurora")


func test_the_page_starts_on_the_saved_ship_or_the_starfury() -> void:
	Settings.set_value(FreeFlightShips.SETTING, "ea_shuttle")
	assert_eq((_free_flight_page().get_child(0) as Button).text, "Ship: EA crew shuttle")
	Settings.set_value(FreeFlightShips.SETTING, "gone_hull")
	assert_eq((_free_flight_page().get_child(0) as Button).text, "Ship: Starfury", "an unknown saved ship falls back")


func test_the_right_panel_shows_the_chosen_hull_turning_and_the_list_shows_the_highlighted_one() -> void:
	var page: FreeFlightSelect = _free_flight_page()
	var frame: MenuFrame = _frame_of(page)
	await get_tree().process_frame
	var views: Array[Control] = _views(frame)
	assert_eq(views.size(), 1, "one wireframe in the panel")
	var view := views[0] as ShipWireView
	assert_not_null(view)
	assert_eq(view.hull_key(), _asset(ShipCatalog.PLAYER_TYPE))
	assert_true(view.wire.live, "it renders while it shows")
	var lines: PackedStringArray = frame.objectives_panel().shown_lines()
	assert_eq(lines[0], "Starfury", "the ship's name above")
	assert_eq(lines[1], "Answer calls for help, call Babylon 5 for fighters and commands, and dock at the station or fly through the jumpgate.", "the free-flight text below")
	var yaw: float = view.wire.yaw()
	await _ticks(10)
	assert_ne(view.wire.yaw(), yaw, "it turns")
	var list: ShipListScreen = page.open_ship_list()
	await get_tree().process_frame
	assert_eq(_views(frame), [list.panel_view()] as Array[Control], "the list's own views in the panel")
	assert_true(list.view.wire.live, "its wireframe turning")
	assert_false(view.wire.live, "the page's stops while hidden")
	list.button_of(_second).grab_focus()
	assert_eq(list.highlighted(), _second, "the highlight follows the focus")
	assert_eq(list.view.hull_key(), _asset(_second), "and the wireframe the highlight")
	assert_eq(frame.objectives_panel().shown_lines()[0], FreeFlightShips.display_name(_second))
	list.button_of(_second).pressed.emit()
	await get_tree().process_frame
	assert_eq(_views(frame), [view] as Array[Control], "back on the page, its view")
	assert_eq(view.hull_key(), _asset(_second), "showing the new choice")
	assert_eq(frame.objectives_panel().shown_lines()[0], FreeFlightShips.display_name(_second))


func _frame_of(node: Node) -> MenuFrame:
	var at: Node = node
	while at != null and not at is MenuFrame:
		at = at.get_parent()
	return at as MenuFrame


# --- The ship list's panel ----------------------------------------------------------------------------------------


func _list_on(ship: StringName) -> ShipListScreen:
	var page: FreeFlightSelect = _free_flight_page()
	var frame: MenuFrame = _frame_of(page)
	frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	frame.size = FULL_HD
	frame.position = Vector2.ZERO  # 4.8 grows a center-growing control both ways when sized
	var list: ShipListScreen = page.open_ship_list()
	list.button_of(ship).grab_focus()
	for i: int in 600:
		await get_tree().process_frame
		if list.view.wire.lines_found():
			break
	await wait_process_frames(4)
	return list


func test_the_wireframe_takes_up_to_half_the_page_inside_its_width_from_a_fighter_to_the_drakh_carrier() -> void:
	for ship: StringName in FRAMED:
		var list: ShipListScreen = await _list_on(ship)
		var view: ShipWireView = list.view
		assert_true(view.wire.lines_found(), "%s's lines" % ship)
		assert_lte(view.size.y, FULL_HD.y * 0.5 + 1.0, "%s: half the page at most" % ship)
		var hull: Vector2 = view.wire.reach() * 2.0 * view.size.y / view.wire.view_height()
		assert_lte(hull.x, view.size.x, "%s: inside its width through the turn" % ship)
		assert_lte(hull.y, view.size.y, "%s: and its height" % ship)
		assert_true(hull.x > view.size.x * 0.85 or hull.y > FULL_HD.y * 0.5 * 0.8, "%s fills the width or half the page: %s in %s" % [ship, hull, view.size])


func test_the_ship_lists_text_has_room_above_and_below_it() -> void:
	for ship: StringName in [&"starfury_aurora", &"drakh_carrier"] as Array[StringName]:
		var list: ShipListScreen = await _list_on(ship)
		var padded: int = 0
		for content: Dictionary in list.info()["lines"]:
			if content.has("pad") and (content["pad"] as Vector2).x > 0.0:
				padded += 1
		assert_gte(padded, 3, "%s: the description, the note and the lines under them" % ship)


# --- The pause menu ------------------------------------------------------------------------------------------------


func test_change_ship_is_in_the_pause_menu_in_free_flight_only() -> void:
	await _main()
	var ids: Array[StringName] = []
	for entry: Dictionary in main.pause_menu.entries():
		ids.append(entry["id"])
	assert_eq(ids, [&"resume", &"restart", &"change_ship", &"encounters_civilian", &"encounters_allied", &"encounters_enemy", &"settings",
			&"quit", &"quit_game"] as Array[StringName])


func test_the_sandbox_offers_no_change_of_ship() -> void:
	await _main("res://data/scenarios/combat_sandbox.json")
	var ids: Array[StringName] = []
	for entry: Dictionary in main.pause_menu.entries():
		ids.append(entry["id"])
	assert_false(ids.has(&"change_ship"), "not in the sandbox")
	assert_false(ids.has(&"encounters_enemy"), "nor the encounter switches")
	assert_true(main.ship_swap.refusal(SHUTTLE).contains("free flight"), "nor by the console")


func test_a_mission_offers_no_change_of_ship() -> void:
	for path: String in ["res://data/scenarios/civilian_escort.json", "res://data/scenarios/tutorial.json"]:
		await _main(path)
		var ids: Array[StringName] = []
		for entry: Dictionary in main.pause_menu.entries():
			ids.append(entry["id"])
		assert_false(ids.has(&"change_ship"), "not in %s" % path)
		assert_false(ids.has(&"encounters_enemy"), "nor the encounter switches in %s" % path)
		assert_false(main.ship_swap.offered, "%s does not offer it" % path)
		main.queue_free()
		await _ticks(1)


func test_the_change_ship_list_opens_on_the_ship_flying_and_a_choice_swaps_and_resumes() -> void:
	await _main()
	main.pause_menu.open()
	var page: ShipListScreen = main.pause_menu.open_ship_change()
	assert_not_null(page)
	assert_eq(page.title, "Change ship")
	assert_eq(page.highlighted(), ShipCatalog.PLAYER_TYPE, "the list opens on the ship flying")
	assert_eq(page.focused_option(), page.button_of(ShipCatalog.PLAYER_TYPE))
	await get_tree().process_frame
	assert_eq(_views(main.pause_menu.frame()).size(), 1, "the same turning wireframe panel as the Free flight page")
	page.button_of(_second).grab_focus()
	assert_eq(Settings.get_value(FreeFlightShips.SETTING), "starfury_aurora", "nothing is kept by moving the highlight")
	page.button_of(_second).pressed.emit()
	assert_false(main.pause_menu.is_open(), "a choice closes the menu onto the new ship")
	assert_eq(main.player_type(), _second)
	assert_eq(main.ship.spec.asset_id, _asset(_second))
	assert_eq(Settings.get_value(FreeFlightShips.SETTING), String(_second), "the choice is kept")


func test_back_on_the_change_ship_list_keeps_the_ship() -> void:
	await _main()
	main.pause_menu.open()
	var page: ShipListScreen = main.pause_menu.open_ship_change(SHUTTLE)
	assert_eq(page.highlighted(), SHUTTLE, "`changeship open <ship>` opens on that ship")
	assert_false(page.button_of(SHUTTLE).text.contains(ShipListScreen.CURRENT_MARK), "the mark stays on the ship flying")
	assert_true(page.button_of(ShipCatalog.PLAYER_TYPE).text.ends_with(ShipListScreen.CURRENT_MARK))
	main.pause_menu.frame().go_back()
	assert_true(main.pause_menu.is_open(), "back to the pause list")
	assert_eq(main.pause_menu.frame().current_page().title, "PAUSED")
	assert_eq(main.player_type(), ShipCatalog.PLAYER_TYPE, "the same ship")


# --- The swap ------------------------------------------------------------------------------------------------------


func test_the_swap_keeps_position_heading_and_velocity_with_a_full_hull() -> void:
	await _main()
	var old: Ship = main.ship
	old.global_basis = Basis(Vector3.UP, 0.7) * Basis(Vector3.RIGHT, 0.2)
	old.linear_velocity = Vector3(12.0, -3.0, -40.0)
	old.angular_velocity = Vector3(0.1, 0.2, -0.05)
	main.combatant.damageable.hull.apply(main.combatant.damageable.hull.max_hp * 0.5)
	assert_lt(main.combatant.damageable.hull.fraction(), 0.9, "the old hull is damaged")
	var at: Vector3 = old.global_position
	var basis: Basis = old.global_basis
	var velocity: Vector3 = old.linear_velocity
	var spin: Vector3 = old.angular_velocity
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	var ship: Ship = main.ship
	assert_ne(ship, old, "a new hull")
	assert_eq(ship.spec.asset_id, _asset(SHUTTLE))
	assert_almost_eq(ship.global_position, at, Vector3.ONE * 0.01, "in the same place")
	assert_true(ship.global_basis.is_equal_approx(basis), "facing the same way")
	assert_almost_eq(ship.linear_velocity, velocity, Vector3.ONE * 0.001, "at the same velocity")
	assert_almost_eq(ship.angular_velocity, spin, Vector3.ONE * 0.001, "with the same spin")
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "a full hull")
	assert_true(old.is_queued_for_deletion() and not old.is_inside_tree(), "the old hull leaves play")
	assert_eq(main.world.focus, ship, "the World's origin follows it")
	assert_eq(main.flight_reference.ship, ship, "the flight reference")
	assert_eq(main.ships.player, ship, "the console's spawn")
	assert_eq(main.director.player, main.combatant, "its death and respawn")
	assert_eq(AiPilotDriver.player, main.combatant, "the AI think rate's distance rule")
	assert_null(main.wings.player_wing(), "a shuttle leads no wing (Q120)")
	var follows: bool = false
	for child: Node in ship.cockpit_anchor.get_children():
		follows = follows or child is RemoteTransform3D
	assert_true(follows, "the cockpit camera rides the new hull")
	await _ticks(3)
	assert_almost_eq(ship.linear_velocity, velocity, Vector3.ONE * 0.5, "and flies on at that velocity")


func test_respawns_and_restarts_keep_the_new_ship() -> void:
	await _main()
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	var ship: Ship = main.ship
	main.respawn()
	await _ticks(2)
	assert_eq(main.ship, ship, "the respawn puts the same hull back at the start")
	assert_eq(main.player_type(), SHUTTLE)


func test_a_free_flight_request_starts_in_its_ship() -> void:
	await _main(ScenarioLoader.FREE_FLIGHT_PATH, SHUTTLE)
	assert_eq(main.player_type(), SHUTTLE)
	assert_eq(main.ship.spec.asset_id, _asset(SHUTTLE))


func test_without_a_ship_asked_for_free_flight_flies_the_starfury() -> void:
	await _main(ScenarioLoader.FREE_FLIGHT_PATH, &"")
	assert_eq(main.player_type(), ShipCatalog.PLAYER_TYPE, "no ship asked for: the Starfury as before")


func test_ai_that_targeted_the_old_ship_turns_on_the_new_one() -> void:
	await _main()
	assert_true(_exec("spawn raider ai 400").ok)
	await _ticks(20)
	var raider: Combatant = main.ships.alive()[0]
	ContactScan.note_selection(raider.ship)
	raider.ship.targeting.select_id(main.combatant.targetable.get_instance_id())
	assert_eq(raider.ship.targeting.selected_id(), main.combatant.targetable.get_instance_id(), "it hunts the player")
	assert_eq(main.ship_swap.swap_to(SHUTTLE), "")
	await _ticks(2)
	assert_eq(raider.ship.targeting.selected_id(), main.combatant.targetable.get_instance_id(), "and now the new hull")


func test_the_console_reads_the_choice() -> void:
	await _main()
	assert_eq(DebugConsole.registry.read("ship_choice.flying")["value"], "starfury_aurora")
	assert_true(_exec("changeship ea_shuttle").ok)
	assert_eq(DebugConsole.registry.read("ship_choice.flying")["value"], "ea_shuttle")
	assert_eq(DebugConsole.registry.read("ship_choice.chosen")["value"], "ea_shuttle")
	assert_eq(DebugConsole.registry.read("ship_choice.swaps")["value"], 1)
	assert_false(_exec("changeship raider").ok, "only the listed ships")
