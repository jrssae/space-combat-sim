extends GutTest
## The front end (architecture §18, D57; AC2): the main menu, its pages and what each starts, all driven the way a pad drives
## them, with injected `ui_*` events. A recording stand-in for `Game` takes the requests, so nothing is loaded.

const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const FIXTURES := "res://tests/fixtures/scenarios/"

var game: RecordingGame
var quits: int = 0


const SWITCH_KEYS: Array[StringName] = [&"encounters_civilian", &"encounters_allied", &"encounters_enemy"]

var _encounters_backup: Dictionary = {}
var _ship_backup: Variant = null


func before_each() -> void:
	get_tree().paused = false
	for key: StringName in SWITCH_KEYS:
		_encounters_backup[key] = Settings.get_value(key)
		Settings.set_value(key, true)
	_ship_backup = Settings.get_value(FreeFlightShips.SETTING)
	game = RecordingGame.new()
	autofree(game)
	quits = 0


func after_each() -> void:
	for key: StringName in SWITCH_KEYS:
		Settings.set_value(key, _encounters_backup[key])
	Settings.set_value(FreeFlightShips.SETTING, _ship_backup)


func _missions() -> Array[Dictionary]:
	return [
		{"id": &"mission_demo", "title": "Demo Run", "briefing": "Escort the freighter.\nHold the line."},
		{"id": &"mission_second", "title": "Second", "briefing": "Another one."},
	]


func _front_end(missions: Array[Dictionary] = [], scenarios: Array[Dictionary] = []) -> FrontEnd:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	front.mission_entries = func() -> Array[Dictionary]: return missions
	front.test_scenario_entries = func() -> Array[Dictionary]: return scenarios
	front.quit_game = func() -> void: quits += 1
	add_child_autofree(front)
	await wait_process_frames(2)
	return front


## One pad press: a `ui_*` action event down, delivered, then up.
func _pad(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		event.strength = 1.0 if pressed else 0.0
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await get_tree().process_frame


func _focused_text(front: FrontEnd) -> String:
	var focused: Control = front.frame().current_page().focused_option()
	return (focused as Button).text if focused is Button else ""


func _page_title(front: FrontEnd) -> String:
	return front.frame().current_page().title


# --- The start screen ----------------------------------------------------------------------------------------


func test_the_start_screen_lists_the_entries_and_focuses_the_first() -> void:
	var front: FrontEnd = await _front_end()
	var menu: ChoiceListScreen = front.frame().current_page() as ChoiceListScreen
	assert_eq(menu.option_ids(), [&"new_game", &"load_game", &"free_flight", &"test_scenarios", &"settings", &"quit"] as Array[StringName])
	assert_eq(_focused_text(front), "Campaign", "the pad's A works without pointing first")
	assert_eq(front.frame().depth(), 1)


func test_the_start_screen_has_no_pad_diagram_or_right_panel() -> void:
	var front: FrontEnd = await _front_end([], _scenarios())
	assert_not_null(front.frame().pad_diagram(), "the nodes stay in the kit")
	assert_false(front.frame().pad_diagram().is_visible_in_tree(), "no controller diagram on the start screen")
	assert_false(front.frame().objectives_panel().is_visible_in_tree(), "no right panel either")
	assert_false((front.frame().current_page() as MenuScreen).show_pad)
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Free flight")
	assert_true(front.frame().objectives_panel().is_visible_in_tree(), "its text sits in a box of its own beside the list (M7-T31)")
	assert_false(front.frame().pad_diagram().is_visible_in_tree())
	await _pad(&"ui_cancel")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Test scenarios")
	assert_true(front.frame().objectives_panel().is_visible_in_tree(), "its description sits in a box of its own too")
	await _pad(&"ui_cancel")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Settings")
	assert_true(front.frame().objectives_panel().is_visible_in_tree(), "the settings pages keep the help panel")


func test_load_game_is_greyed_out_and_the_focus_skips_it_both_ways() -> void:
	var front: FrontEnd = await _front_end()
	var menu: ChoiceListScreen = front.frame().current_page() as ChoiceListScreen
	assert_true(menu.button_of(&"load_game").disabled)
	assert_eq(menu.button_of(&"load_game").focus_mode, Control.FOCUS_NONE)
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Free flight", "down skips Load game")
	await _pad(&"ui_up")
	assert_eq(_focused_text(front), "Campaign", "up skips it too")
	menu.button_of(&"load_game").pressed.emit()
	assert_eq(front.frame().depth(), 1, "A on it does nothing")
	assert_eq(game.played.size(), 0)


func test_the_pad_alone_walks_the_menu_and_back() -> void:
	var front: FrontEnd = await _front_end()
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Free flight")
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Test scenarios", "right below Free flight")
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Settings")
	await _pad(&"ui_up")
	await _pad(&"ui_up")
	assert_eq(_focused_text(front), "Free flight")
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Free flight", "A opens the page")
	assert_eq(front.frame().depth(), 2)
	await _pad(&"ui_cancel")
	assert_eq(front.frame().depth(), 1, "B goes back")
	assert_eq(_focused_text(front), "Free flight", "to the entry it left")


func test_b_on_the_start_screen_does_nothing_harmful() -> void:
	var front: FrontEnd = await _front_end()
	await _pad(&"ui_cancel")
	assert_eq((front.get_node(^"%Audio") as AudioDirector).times_played(&"ui_back"), 0, "no beep for a back that goes nowhere")
	assert_eq(front.frame().depth(), 1)
	assert_eq(game.played.size(), 0)
	assert_eq(quits, 0)


func test_the_pad_never_strands_when_the_focus_is_lost() -> void:
	var front: FrontEnd = await _front_end()
	await _pad(&"ui_down")
	front.get_viewport().gui_release_focus()
	assert_null(front.frame().current_page().focused_option())
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Campaign", "the D-pad lands on the first option")
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Free flight", "and walks on from there")


func test_quit_quits() -> void:
	var front: FrontEnd = await _front_end()
	(front.frame().current_page() as ChoiceListScreen).button_of(&"quit").pressed.emit()
	assert_eq(quits, 1)


# --- Free flight -------------------------------------------------------------------------------------------------


func _open_free_flight(front: FrontEnd) -> void:
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(_focused_text(front), "Ship: %s" % FreeFlightShips.display_name(FreeFlightShips.chosen()), "the ship row first (M10-T98)")
	await _pad(&"ui_down")  # on to the switches


func test_free_flight_starts_with_all_three_switches_on_by_default() -> void:
	var front: FrontEnd = await _front_end()
	await _open_free_flight(front)
	assert_eq(_focused_text(front), "Civilian traffic: on")
	assert_string_contains(front.frame().detail_text(), "Answer calls for help", "the text sits under the list")
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Allied patrols: on")
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Enemy encounters: on")
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Start")
	await _pad(&"ui_accept")
	_assert_free_flight(true)


func test_free_flight_switches_toggle_alone_by_pad_and_are_kept() -> void:
	var front: FrontEnd = await _front_end()
	await _open_free_flight(front)
	await _pad(&"ui_accept")  # civilian traffic
	assert_eq(_focused_text(front), "Civilian traffic: off")
	await _pad(&"ui_down")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")  # enemy encounters
	assert_eq(_focused_text(front), "Enemy encounters: off")
	assert_false(bool(Settings.get_value(&"encounters_civilian")))
	assert_true(bool(Settings.get_value(&"encounters_allied")), "the middle one is untouched")
	assert_false(bool(Settings.get_value(&"encounters_enemy")))
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	_assert_free_flight(true)  # allied patrols still on
	var again: FrontEnd = await _front_end()
	await _open_free_flight(again)
	assert_eq(_focused_text(again), "Civilian traffic: off", "and opens with them next time")


func test_free_flight_with_all_switches_off_asks_for_no_encounters() -> void:
	for key: StringName in SWITCH_KEYS:
		Settings.set_value(key, false)
	var front: FrontEnd = await _front_end()
	await _open_free_flight(front)
	for i: int in 3:
		await _pad(&"ui_down")
	await _pad(&"ui_accept")
	_assert_free_flight(false)


# One free-flight request with `encounters`, on a fresh session seed (M5-T17).
func _assert_free_flight(encounters: bool) -> void:
	assert_eq(game.played.size(), 1)
	if game.played.size() != 1:
		return
	var request: Dictionary = game.played[0]
	assert_eq(request, GameFlow.make_request(&"free_flight", &"free_flight", encounters, int(request["seed"]),
			FreeFlightShips.chosen()))
	assert_gt(int(request["seed"]), 0, "a fresh session seed")


func test_a_refused_start_is_shown_not_swallowed() -> void:
	game.refusal = "no scenario 'free_flight'"
	var front: FrontEnd = await _front_end()
	await _open_free_flight(front)
	for i: int in 3:
		await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(front.frame().message(), "no scenario 'free_flight'")


# --- Campaign ----------------------------------------------------------------------------------------------------


func test_new_game_lists_only_the_missions() -> void:
	var front: FrontEnd = await _front_end(_missions())
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Campaign")
	var page: NewGameSelect = front.frame().current_page() as NewGameSelect
	assert_eq(page.option_ids(), [&"mission_demo", &"mission_second"] as Array[StringName], "no test scenario on the mission list")
	assert_eq(_focused_text(front), "Demo Run")
	assert_true(page.show_right, "the text sits in its own box beside the list (M7-T31)")


func test_the_text_under_the_list_follows_the_highlight() -> void:
	var front: FrontEnd = await _front_end(_missions())
	await _pad(&"ui_accept")
	assert_eq(front.frame().detail_text(), "Demo Run\nEscort the freighter.\nHold the line.")
	await _pad(&"ui_down")
	assert_eq(front.frame().detail_text(), "Second\nAnother one.", "the briefing of the next mission")


func test_the_shipped_mission_list_is_the_tutorial_and_the_civilian_escort() -> void:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	add_child_autofree(front)
	await wait_process_frames(2)
	await _pad(&"ui_accept")
	var page: NewGameSelect = front.frame().current_page() as NewGameSelect
	assert_not_null(page, "Campaign opens with the catalogue of data/scenarios")
	assert_eq(page.option_ids(), [&"tutorial", &"civilian_escort"] as Array[StringName], "exactly the two missions, the tutorial first")


func test_choosing_a_mission_starts_it() -> void:
	var front: FrontEnd = await _front_end(_missions())
	await _pad(&"ui_accept")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(game.played.size(), 1)
	assert_eq(game.played[0]["scenario_id"], &"mission_second")
	assert_eq(game.played[0]["kind"], &"mission")
	assert_gt(int(game.played[0]["seed"]), 0, "a fresh seed per start (M5-T30: the civilian varies)")


# --- Test scenarios ----------------------------------------------------------------------------------------------


func _scenarios() -> Array[Dictionary]:
	return [
		{"id": &"arena_one", "title": "Arena One", "description": "A quiet arena."},
		{"id": &"arena_two", "title": "Arena Two", "description": "A busy arena."},
	]


func _open_test_scenarios(front: FrontEnd) -> TestScenarioSelect:
	await _pad(&"ui_down")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	return front.frame().current_page() as TestScenarioSelect


func test_the_page_lists_the_scenarios_with_their_description_beside_them() -> void:
	var front: FrontEnd = await _front_end([], _scenarios())
	var page: TestScenarioSelect = await _open_test_scenarios(front)
	assert_not_null(page, "A on Test scenarios opens its page")
	assert_eq(_page_title(front), "Test scenarios")
	assert_eq(page.option_ids(), [&"arena_one", &"arena_two"] as Array[StringName])
	assert_eq(_focused_text(front), "Arena One")
	assert_true(page.show_right)
	assert_eq(front.frame().detail_text(), "Arena One\nA quiet arena.")
	await _pad(&"ui_down")
	assert_eq(front.frame().detail_text(), "Arena Two\nA busy arena.")


func test_a_test_scenario_starts_as_a_sandbox_run() -> void:
	var front: FrontEnd = await _front_end([], _scenarios())
	var page: TestScenarioSelect = await _open_test_scenarios(front)
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(game.played, [GameFlow.make_request(&"sandbox", &"arena_two")] as Array[Dictionary])


func test_b_leaves_test_scenarios_for_the_entry_it_came_from() -> void:
	var front: FrontEnd = await _front_end([], _scenarios())
	await _open_test_scenarios(front)
	await _pad(&"ui_cancel")
	assert_eq(front.frame().depth(), 1)
	assert_eq(_focused_text(front), "Test scenarios")


func test_the_shipped_test_scenarios_are_every_scenario_but_the_missions_and_free_flight() -> void:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	add_child_autofree(front)
	await wait_process_frames(2)
	var page: TestScenarioSelect = await _open_test_scenarios(front)
	var expected: Array[StringName] = []
	for file: String in DirAccess.get_files_at(GameFlow.SCENARIO_DIR):
		var id := StringName(file.get_basename())
		if file.get_extension() == "json" and id != &"free_flight" and id != &"tutorial" and id != &"civilian_escort":
			expected.append(id)
	expected.sort()
	var listed: Array[StringName] = page.option_ids()
	listed.sort()
	assert_eq(listed, expected)
	for id: StringName in [&"belt_showcase", &"combat_sandbox", &"dogfight", &"instructor_route", &"liner_dock", &"mass_driver_showcase", &"ship_showcase",
			&"station_dock", &"station_launch", &"station_showcase"]:
		assert_has(listed, id)
	page.button_of(FleetSandbox.SCENARIO).pressed.emit()
	assert_true(front.frame().current_page() is FleetSandboxScreen, "the fleet sandbox asks what to bring first")
	front.frame().go_back()
	listed.erase(FleetSandbox.SCENARIO)
	for id: StringName in listed:
		page.button_of(id).pressed.emit()
	assert_eq(game.played.size(), listed.size(), "each other one starts from the page")
	for i: int in listed.size():
		assert_eq(game.played[i], GameFlow.make_request(&"sandbox", listed[i]))
		assert_true(FileAccess.file_exists(GameFlow.scenario_path(listed[i])), "%s exists" % listed[i])


func test_every_shipped_test_scenario_has_a_title_and_a_description_and_still_loads() -> void:
	for entry: Dictionary in MissionCatalog.test_scenarios():
		var id: StringName = entry["id"]
		assert_false(String(entry["description"]).is_empty(), "%s has a description" % id)
		assert_false(String(entry["title"]).is_empty(), "%s has a title" % id)
		assert_true(ScenarioLoader.load(GameFlow.scenario_path(id))["ok"], "%s loads" % id)


func test_a_mission_with_checkpoints_asks_where_to_begin_on_a_page_of_its_own() -> void:
	var id: StringName = &"civilian_escort"
	game.checkpoints = {String(id): [{"checkpoint": {"step": "breather_one", "label": "the end of the first wave"}},
			{"checkpoint": {"step": "breather_two", "label": "the end of the second wave"}}]}
	var front: FrontEnd = await _front_end([{"id": id, "title": "Civilian escort", "briefing": "Escort."},
			{"id": &"tutorial", "title": "Tutorial", "briefing": "Fly."}])
	front._on_main_chosen(&"new_game")
	assert_eq((front.frame().current_page() as NewGameSelect).option_ids(), [id, &"tutorial"] as Array[StringName], "missions only")
	await _pad(&"ui_accept")
	assert_eq([_page_title(front), game.played.size()], ["Civilian escort", 0])
	assert_eq(_focused_text(front), "Continue from the end of the second wave")
	await _pad(&"ui_up")
	await _pad(&"ui_accept")
	assert_eq(game.continued, [[id, &"breather_one"]])
	await _pad(&"ui_up")
	assert_eq(_focused_text(front), "Start over")
	await _pad(&"ui_accept")
	assert_eq(game.played.map(func(request: Dictionary) -> StringName: return request["scenario_id"]), [id], "at once: nothing is lost")
	await _pad(&"ui_up")
	assert_eq(_focused_text(front), "Back")
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Campaign")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(game.played.size(), 2, "a mission without a checkpoint just starts")


func test_a_mission_won_has_a_check_and_a_count_and_opens_its_page() -> void:
	var missions: Array[Dictionary] = []
	for id: StringName in [&"part", &"all", &"fresh"]:
		missions.append({"id": id, "title": String(id).capitalize(), "briefing": "Fly.", "objectives": [
				{"id": "ship", "text": "Escort the {civilian}", "primary": true}, {"id": "home", "text": "Bring them home", "primary": false}]})
	game.career.won = {"part": PackedStringArray(["ship"]), "all": PackedStringArray(["home", "ship"])}
	var front: FrontEnd = await _front_end(missions)
	front._on_main_chosen(&"new_game")
	var list := front.frame().current_page() as NewGameSelect
	assert_eq([&"part", &"all", &"fresh"].map(func(id: StringName) -> String: return list.button_of(id).text),
			["Part \u00b7 1 of 2 objectives", "All \u00b7 2 of 2 objectives", "Fresh"])
	var bright: Callable = func(id: StringName) -> float: return list.button_of(id).get_theme_color(&"icon_normal_color").get_luminance() \
			* list.button_of(id).get_theme_color(&"icon_normal_color").a
	assert_gt(bright.call(&"all"), bright.call(&"part") + 0.2, "a brighter mark with every objective done")
	var drawn: Callable = func(id: StringName) -> bool: return not list.button_of(id).icon.get_image().is_invisible()
	assert_eq([&"part", &"all", &"fresh"].map(drawn), [true, true, false], "no mark on a mission never won")
	await _pad(&"ui_accept")
	assert_eq([_page_title(front), _focused_text(front), game.played.size()], ["Part", "Start over", 0])
	var page: MenuScreen = front.frame().current_page()
	var marks: Array[Node] = page.find_children("*", "StateMark", true, false)
	assert_eq(marks.map(func(m: StateMark) -> Array: return [m.state, (m.get_parent().get_child(1) as Label).text]),
			[[&"done", "Escort the civilian"], [&"box", "Bring them home (optional)"]])
	assert_lt((marks[1] as Control).global_position.y, (page as MissionStartSelect).button_of(MissionStartSelect.START_OVER).global_position.y)
	await _pad(&"ui_accept")
	assert_eq(game.played.size(), 1)
	await _pad(&"ui_cancel")
	await _pad(&"ui_down")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_eq(game.played.size(), 2, "one never won just starts")


func test_b_leaves_new_game() -> void:
	var front: FrontEnd = await _front_end()
	await _pad(&"ui_accept")
	await _pad(&"ui_cancel")
	assert_eq(front.frame().depth(), 1)
	assert_eq(_focused_text(front), "Campaign")


# --- Settings and Controls ---------------------------------------------------------------------------------------


func test_settings_lists_five_groups_and_each_opens_its_page() -> void:
	var front: FrontEnd = await _front_end()
	for i: int in 3:
		await _pad(&"ui_down")
	await _pad(&"ui_accept")
	assert_true(front.frame().current_page() is SettingsGroupsScreen)
	var list: ChoiceListScreen = front.frame().current_page() as ChoiceListScreen
	assert_eq(list.option_ids(), [&"gameplay", &"controls", &"camera_hud", &"video", &"audio"] as Array[StringName])
	var titles: Array[String] = []
	for id: StringName in list.option_ids():
		titles.append(list.button_of(id).text)
	assert_eq(titles, ["Gameplay", "Controls", "Camera & HUD", "Video", "Audio"] as Array[String])
	for i: int in 5:
		var page_title: String = _focused_text(front)
		await _pad(&"ui_accept")
		assert_eq(_page_title(front), page_title, "A opens the %s page" % page_title)
		assert_eq(front.frame().depth(), 3)
		await _pad(&"ui_cancel")
		assert_eq(_page_title(front), "Settings")
		assert_eq(_focused_text(front), page_title, "B returns to the group it left")
		await _pad(&"ui_down")


func test_the_controls_page_opens_both_mapping_pages() -> void:
	var front: FrontEnd = await _front_end()
	front.frame().set_anchors_preset(Control.PRESET_TOP_LEFT)
	front.frame().size = Vector2(1920.0, 1080.0)  # a small window has no room for the diagram beside the list
	for i: int in 3:
		await _pad(&"ui_down")
	await _pad(&"ui_accept")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	var page: SettingsScreen = front.frame().current_page() as SettingsScreen
	assert_not_null(page, "Controls is a settings page")
	assert_eq(page.listed_keys(), SettingsMenuModel.new(null, [&"controls"] as Array[StringName]).visible_keys())
	assert_eq(_focused_text(front), "Controller mapping...")
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Controller mapping")
	assert_true(front.frame().pad_diagram().is_visible_in_tree(), "it highlights the button of the action in focus")
	await _pad(&"ui_cancel")
	await _pad(&"ui_down")
	assert_eq(_focused_text(front), "Keyboard and mouse mapping...")
	await _pad(&"ui_accept")
	assert_eq(_page_title(front), "Keyboard and mouse mapping")
	assert_false(front.frame().pad_diagram().is_visible_in_tree(), "the diagram has nothing to say about keys")
	for i: int in 3:
		await _pad(&"ui_cancel")
	assert_eq(_page_title(front), "B5 Space Combat Sim")
	assert_eq(_focused_text(front), "Settings")


# --- Sound and sky -----------------------------------------------------------------------------------------------


func test_moving_and_accepting_make_the_menu_sounds() -> void:
	var front: FrontEnd = await _front_end()
	var audio: AudioDirector = front.get_node(^"%Audio") as AudioDirector
	assert_true(audio.has_sound(&"ui_move"), "run scripts/gen_assets.sh, then import")
	assert_true(audio.has_sound(&"ui_accept"))
	assert_true(audio.has_sound(&"ui_back"))
	assert_eq(audio.times_played(&"ui_move"), 0, "showing the first page is silent")
	await _pad(&"ui_down")
	assert_eq(audio.times_played(&"ui_move"), 1)
	await _pad(&"ui_accept")
	assert_eq(audio.times_played(&"ui_accept"), 1)
	await _pad(&"ui_cancel")
	assert_eq(audio.times_played(&"ui_back"), 1)


func test_the_sky_drifts_slowly_and_stays_near_the_nebula() -> void:
	assert_true(FrontEnd.drift_basis(0.0).is_equal_approx(Basis.IDENTITY), "it starts on the forward view")
	var worst_deg: float = 0.0
	var fastest_deg_s: float = 0.0
	var last: Basis = FrontEnd.drift_basis(0.0)
	for step: int in range(1, 3601):
		var now: Basis = FrontEnd.drift_basis(float(step))
		fastest_deg_s = maxf(fastest_deg_s, rad_to_deg(last.get_rotation_quaternion().angle_to(now.get_rotation_quaternion())))
		worst_deg = maxf(worst_deg, rad_to_deg(Basis.IDENTITY.get_rotation_quaternion().angle_to(now.get_rotation_quaternion())))
		last = now
	assert_lt(fastest_deg_s, 1.5, "slow: about a degree a second at most")
	assert_lt(worst_deg, 40.0, "never far from the view that has the nebula in it")
	assert_gt(worst_deg, 20.0, "but it does move")


func test_the_camera_follows_the_drift() -> void:
	var front: FrontEnd = await _front_end()
	var camera: Camera3D = front.get_node(^"%Camera") as Camera3D
	assert_true(camera.current)
	await wait_seconds(0.5)
	assert_false(camera.basis.is_equal_approx(Basis.IDENTITY), "the camera has turned a little")


# --- ui_* actions ------------------------------------------------------------------------------------------------


func test_the_pads_dpad_a_and_b_are_in_the_default_ui_maps() -> void:
	var expected: Dictionary = {
		&"ui_up": JOY_BUTTON_DPAD_UP, &"ui_down": JOY_BUTTON_DPAD_DOWN, &"ui_left": JOY_BUTTON_DPAD_LEFT,
		&"ui_right": JOY_BUTTON_DPAD_RIGHT, &"ui_accept": JOY_BUTTON_A, &"ui_cancel": JOY_BUTTON_B,
	}
	for action: StringName in expected:
		var found: bool = false
		for event: InputEvent in InputMap.action_get_events(action):
			if event is InputEventJoypadButton and (event as InputEventJoypadButton).button_index == expected[action]:
				found = true
		assert_true(found, "%s has pad button %d" % [action, expected[action]])
	var stick: bool = false
	for event: InputEvent in InputMap.action_get_events(&"ui_down"):
		stick = stick or (event is InputEventJoypadMotion and (event as InputEventJoypadMotion).axis == JOY_AXIS_LEFT_Y)
	assert_true(stick, "the left stick walks the menu too")


func test_applying_a_control_profile_leaves_the_ui_actions_alone() -> void:
	var before: Dictionary = {}
	for action: StringName in InputMap.get_actions():
		if String(action).begins_with("ui_"):
			before[action] = InputMap.action_get_events(action).size()
	assert_gt(before.size(), 10)
	assert_true(ControlProfile.from_input_map("probe").apply_to_input_map().is_empty())
	for action: StringName in before:
		assert_eq(InputMap.action_get_events(action).size(), before[action], "%s is as it was" % action)
	for action: StringName in InputAdapter.ACTIONS:
		assert_false(String(action).begins_with("ui_"), "%s: no game action is a ui_ action" % action)


func test_the_menu_is_ready_once_its_shaders_were_asked_for() -> void:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	front.quit_game = func() -> void: quits += 1
	front.warm_up = true
	add_child_autofree(front)
	assert_false(front.loading_done(), "what the children deferred comes first")
	await wait_process_frames(2)
	assert_true(front.loading_done())
	assert_eq(DebugConsole.registry.read("warmup.result")["value"], "headless", "asked, and without a display nothing to build")
