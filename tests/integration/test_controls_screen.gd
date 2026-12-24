extends ControlsScreenCase
## The mapping pages (architecture §18, D57, Q15; AC4): pick a profile, list every action, see why a change was refused, and
## let the diagram follow. Driven by injected `ui_*` events for the menu, against the real `ControlProfiles` autoload with its
## user folder pointed at a scratch folder. Rebinding by a press is `test_controls_screen_binding`.

# --- The list ----------------------------------------------------------------------------------------------------


func test_every_game_action_is_listed_with_its_bindings() -> void:
	await _open_controls()
	var texts: PackedStringArray = []
	for child: Node in screen.get_children():
		if child is Button:
			texts.append((child as Button).text)
	assert_eq(texts.size(), InputAdapter.ACTIONS.size() + 4, "the layout, the profile, every action, save as and back")
	var live: ControlProfile = ControlProfile.from_input_map("live")
	for action: StringName in InputAdapter.ACTIONS:
		assert_has(texts, ControlsModel.row_text(live, action, ControlsModel.PAD))
	assert_string_contains(texts[0], "Controller layout: Auto", "the layout is the first option (M10-T63)")
	assert_string_contains(texts[1], "Profile: default")
	assert_eq(screen.title, "Controller mapping")
	assert_eq(frame.current_page(), screen)


func test_the_keyboards_page_lists_the_keys_and_mouse_buttons_alone() -> void:
	await _open_controls(ControlsModel.KEYS)
	var texts: PackedStringArray = []
	for child: Node in screen.get_children():
		if child is Button:
			texts.append((child as Button).text)
	assert_eq(texts.size(), InputAdapter.ACTIONS.size() + 3, "the profile, every action, save as and back: no controller layout")
	assert_string_contains(texts[0], "Profile: default")
	assert_has(texts, "Fire: Mouse left")
	assert_has(texts, "Pitch up: Mouse movement", "the mouse turns the ship with nothing bound")
	assert_eq(screen.title, "Keyboard and mouse mapping")
	assert_false(frame.pad_diagram().is_visible_in_tree(), "no controller diagram beside the keys")


func test_the_right_panel_says_that_a_profile_holds_both_sides() -> void:
	for device: StringName in [ControlsModel.PAD, ControlsModel.KEYS]:
		await _open_controls(device)
		assert_string_contains(String(frame.objectives_panel().content["lines"][0]["text"]), "both mapping pages")


func test_the_pad_walks_the_list_and_b_leaves_the_page() -> void:
	await _open_controls()
	assert_string_contains(_focused_text(), "Profile: default", "A works without pointing first")
	await _pad(&"ui_down")
	assert_string_contains(_focused_text(), ControlsModel.action_title(InputAdapter.ACTIONS[0]))
	await _pad(&"ui_cancel")
	assert_eq(frame.depth(), 1, "B at the list goes back to the page below")


func test_the_right_panel_gives_the_exact_bindings_of_the_action_in_focus() -> void:
	await _open_controls()
	await _walk_to("Fire:")
	var content: Dictionary = frame.objectives_panel().content
	assert_eq(content["title"], "FIRE")
	assert_string_contains(String(content["lines"][0]["text"]), "fire: pad:button:0")


func test_the_diagram_lights_the_buttons_of_the_action_in_focus() -> void:
	await _open_controls()
	await _walk_to("Fire:")
	assert_eq(frame.pad_diagram().highlighted(), [&"a"] as Array[StringName])
	await _pad(&"ui_cancel")
	assert_eq(frame.pad_diagram().highlighted().size(), 0, "nothing stays lit once the page is left")


# --- Controller layout (M10-T63) ----------------------------------------------------------------------------------


func test_the_first_row_cycles_the_controller_layout_and_every_button_name_follows() -> void:
	await _open_controls()
	await _pad(&"ui_up")
	assert_string_contains(_focused_text(), "Controller layout: Auto (detected:")
	var saved: StringName = PadLayout.active
	await _pad(&"ui_accept")
	assert_eq(Settings.get_value(&"pad_layout"), &"xbox360", "the next choice after Auto")
	assert_string_contains(_focused_text(), "Controller layout: Xbox 360", "the row keeps the focus and shows the pick")
	for _step: int in 2:
		await _pad(&"ui_accept")
	assert_eq(Settings.get_value(&"pad_layout"), &"switch")
	assert_eq(PadLayout.active, PadLayout.SWITCH, "Joypads applied it at once")
	var fire_row: String = ""
	for child: Node in screen.get_children():
		if child is Button and (child as Button).text.begins_with("Fire:"):
			fire_row = (child as Button).text
	assert_string_contains(fire_row, "B", "the bottom button of a Switch pad is printed B")
	Settings.reset(&"pad_layout")
	await get_tree().process_frame
	assert_eq(PadLayout.active, saved, "back to the detected layout")


# --- Profiles ----------------------------------------------------------------------------------------------------


func test_picking_a_profile_applies_it_and_the_diagram_follows() -> void:
	await _open_controls()
	assert_eq(frame.pad_diagram().legend.label_for(&"dpad_right"), "Comms menu", "the default opens the comms menu on D-pad right")
	await _pad(&"ui_accept")
	assert_eq(screen.current_view(), ControlsScreen.View.PROFILES)
	assert_string_contains(_focused_text(), "* default", "the profile in use has the focus")
	await _pad(&"ui_down")
	assert_string_contains(_focused_text(), "m1_classic")
	await _pad(&"ui_accept")
	assert_eq(ControlProfiles.active_name, "m1_classic")
	assert_eq(screen.current_view(), ControlsScreen.View.LIST, "back on the list")
	assert_string_contains(screen.status(), "Using m1_classic")
	assert_string_contains(_focused_text(), "Profile: m1_classic")
	assert_string_contains(frame.pad_diagram().legend.label_for(&"dpad_right"), "Roll", "m1_classic rolls on the D-pad")
	var row: String = ""
	for child: Node in screen.get_children():
		if child is Button and (child as Button).text.begins_with("Roll right:"):
			row = (child as Button).text
	assert_string_contains(row, "D-pad right", "the list shows the profile now in use")


func test_picking_a_profile_drops_unsaved_changes_and_says_so() -> void:
	assert_true(ControlProfiles.bind(&"brake", "pad:button:2")["ok"])
	await _open_controls()
	assert_string_contains(_focused_text(), "unsaved changes")
	await _pad(&"ui_accept")
	await _pad(&"ui_accept")  # the profile in use, again
	assert_string_contains(screen.status(), "unsaved changes were dropped")
	assert_false(ControlProfiles.is_unsaved())
	assert_does_not_have(_bindings(InputAdapter.BRAKE), "pad:button:2")


func test_b_in_the_picker_goes_back_to_the_list_not_out_of_the_page() -> void:
	await _open_controls()
	await _pad(&"ui_accept")
	await _pad(&"ui_cancel")
	assert_eq(screen.current_view(), ControlsScreen.View.LIST)
	assert_eq(frame.depth(), 2)
	assert_string_contains(_focused_text(), "Profile:", "to the row it left")


func test_the_choice_is_kept_for_the_next_start() -> void:
	Settings.config_path = SETTINGS_PATH
	await _open_controls()
	screen.persist = true
	await _pad(&"ui_accept")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(SETTINGS_PATH), OK, "the settings file was written")
	assert_eq(cfg.get_value("settings", "control_profile", ""), "m1_classic")


# --- Save as -----------------------------------------------------------------------------------------------------


func test_save_as_writes_the_layout_and_uses_it() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	await _press_button(JOY_BUTTON_X)
	screen.advance(ControlsScreen.GRACE_S + 0.1)
	await _pad(&"ui_cancel")
	await _walk_to("Save as a new profile")
	await _pad(&"ui_accept")
	assert_eq(screen.current_view(), ControlsScreen.View.SAVE_AS)
	assert_eq(_focused_text(), "Save", "A saves under the suggested name")
	assert_eq(screen.name_edit().text, "my_controls")
	screen.name_edit().text = "Pilot One"
	await _pad(&"ui_accept")
	assert_eq(screen.current_view(), ControlsScreen.View.LIST)
	assert_has(ControlProfiles.store.user_names(), "pilot_one")
	assert_eq(ControlProfiles.active_name, "pilot_one")
	assert_string_contains(screen.status(), "Saved pilot_one")
	assert_false(ControlProfiles.is_unsaved())
	var loaded: Dictionary = ControlProfiles.store.load_profile("pilot_one")
	assert_true(loaded["ok"])
	assert_has((loaded["profile"] as ControlProfile).descriptors_for(InputAdapter.BRAKE), "pad:button:2")
	assert_string_contains(_focused_text(), "Save as", "the focus is back on the row it came from")
	assert_eq(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"], true)
	assert_does_not_have(_bindings(InputAdapter.BRAKE), "pad:button:2")
	assert_true(ControlProfiles.use("pilot_one")["ok"])
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:2")


func test_save_as_refuses_a_built_in_name_and_says_why() -> void:
	await _open_controls()
	await _walk_to("Save as a new profile")
	await _pad(&"ui_accept")
	screen.name_edit().text = "default"
	await _pad(&"ui_accept")
	assert_eq(screen.current_view(), ControlsScreen.View.SAVE_AS, "the page stays for another name")
	assert_string_contains(screen.status(), "built-in")
	assert_eq(ControlProfiles.store.user_names().size(), 0)


func test_save_as_refuses_a_name_that_cannot_be_a_file() -> void:
	await _open_controls()
	await _walk_to("Save as a new profile")
	await _pad(&"ui_accept")
	screen.name_edit().text = "bad/name!"
	await _pad(&"ui_accept")
	assert_string_contains(screen.status(), "not a profile name")
	assert_eq(ControlProfiles.store.user_names().size(), 0)


func test_saving_over_the_profile_in_use_is_suggested_and_noted() -> void:
	await _open_controls()
	await _walk_to("Save as a new profile")
	await _pad(&"ui_accept")
	await _pad(&"ui_accept")
	assert_eq(ControlProfiles.active_name, "my_controls")
	await _walk_to("Save as a new profile")
	await _pad(&"ui_accept")
	assert_eq(screen.name_edit().text, "my_controls", "a user profile in use is offered for saving over")
	await _pad(&"ui_accept")
	assert_string_contains(screen.status(), "replaced the old one")


func test_b_leaves_save_as_for_the_list() -> void:
	await _open_controls()
	await _walk_to("Save as a new profile")
	await _pad(&"ui_accept")
	await _pad(&"ui_cancel")
	assert_eq(screen.current_view(), ControlsScreen.View.LIST)
	assert_eq(frame.depth(), 2)


# --- The frame keeps its place while a press is awaited ------------------------------------------------------------


func test_the_frame_does_not_leave_the_page_while_a_press_is_awaited() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	assert_true(frame.go_back(), "the pause action in flight asks the frame to go back")
	assert_true(screen.is_capturing())
	assert_eq(frame.depth(), 2)
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION)


func test_the_frame_holds_still_for_a_moment_after_the_press_then_steps_back_normally() -> void:
	await _open_controls()
	await _start_capture_on("Brake")
	await _press_button(JOY_BUTTON_X)
	assert_true(frame.go_back())
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION, "the same press, as the pause action, is not a Back")
	screen.advance(ControlsScreen.GRACE_S + 0.1)
	assert_true(frame.go_back())
	assert_eq(screen.current_view(), ControlsScreen.View.LIST, "afterwards Back steps out of the view")
	assert_eq(frame.depth(), 2)
	assert_true(frame.go_back())
	assert_eq(frame.depth(), 1, "then out of the page")


# --- Reachable from both menus -----------------------------------------------------------------------------------


func test_the_front_end_opens_the_page_with_the_pad_alone() -> void:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	add_child_autofree(front)
	await wait_process_frames(2)
	frame = front.frame()
	await _walk_to("Settings")
	assert_eq(_focused_text(), "Settings")
	await _pad(&"ui_accept")
	await _pad(&"ui_down")
	assert_eq(_focused_text(), "Controls", "the second of the settings groups")
	await _pad(&"ui_accept")
	assert_eq(_focused_text(), "Controller mapping...", "the first row of the Controls page")
	await _pad(&"ui_accept")
	screen = frame.current_page() as ControlsScreen
	assert_not_null(screen, "the placeholder is gone")
	screen.persist = false
	await _start_capture_on("Brake")
	await _press_button(JOY_BUTTON_X)
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:2")
	assert_string_contains(frame.pad_diagram().legend.label_for(&"x"), "Brake", "the diagram of the front end follows")
	screen.advance(1.0)
	await _pad(&"ui_cancel")
	await _pad(&"ui_cancel")
	assert_eq(frame.depth(), 3, "B leaves the view, then the page (back at Controls)")
	assert_eq(_focused_text(), "Controller mapping...", "on the row it left")


func test_the_pause_menu_opens_the_page_and_start_during_a_wait_does_not_leave_it() -> void:
	var source := FakeInputSource.new()
	var main: Main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = 1
	add_child_autofree(main)
	main.pause_menu.game = game
	await wait_physics_frames(2)
	source.hold(InputAdapter.PAUSE)
	await wait_physics_frames(2)
	source.release(InputAdapter.PAUSE)
	await wait_physics_frames(2)
	assert_true(main.pause_menu.is_open())
	frame = main.pause_menu.frame()
	await _walk_to("Settings")
	await _pad(&"ui_accept")
	await _pad(&"ui_down")
	await _pad(&"ui_accept")
	await _pad(&"ui_accept")  # its first row, Controller mapping
	screen = frame.current_page() as ControlsScreen
	assert_not_null(screen, "the mapping page from the pause menu is the real page")
	screen.persist = false
	await _start_capture_on("Brake")
	source.hold(InputAdapter.PAUSE)  # Start, as Main reads it
	await wait_physics_frames(3)
	source.release(InputAdapter.PAUSE)
	await wait_physics_frames(3)
	assert_true(main.pause_menu.is_open())
	assert_eq(frame.depth(), 4, "Start did not step back while a press was awaited")
	assert_true(screen.is_capturing())
	await _press_button(JOY_BUTTON_START)  # the press is bound, and is also the pause action
	source.hold(InputAdapter.PAUSE)
	await wait_physics_frames(3)
	source.release(InputAdapter.PAUSE)
	await wait_physics_frames(3)
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:6")
	assert_eq(frame.depth(), 4, "nor did the same press arriving as the pause action just after")
	assert_eq(screen.current_view(), ControlsScreen.View.ACTION)
	assert_true(main.pause_menu.is_open())
	main.pause_menu.close()
