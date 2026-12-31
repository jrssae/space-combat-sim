extends ControlsScreenCase
## The mapping pages (architecture §18.31): the groups and what each action does, the walk through them, profiles, and a copy under a
## name. Driven by injected `ui_*` events for the menu, against the real `ControlProfiles` autoload with its user folder pointed at
## a scratch folder. Changing a control is `test_controls_screen_binding`.

const PAGES: Array[StringName] = [ControlsModel.PAD, ControlsModel.KEYS]


func _texts(root: Node) -> PackedStringArray:
	var out: PackedStringArray = []
	for node: Node in root.find_children("*", "Label", true, false) + root.find_children("*", "Button", true, false):
		out.append(String(node.get(&"text")))
	return out


# --- The list ----------------------------------------------------------------------------------------------------


func test_each_page_lists_every_action_under_its_group() -> void:
	for device: StringName in PAGES:
		await _open_controls(device)
		var texts: PackedStringArray = _texts(screen)
		for group: Dictionary in ControlHelp.GROUPS:
			assert_has(texts, String(group["title"]).to_upper())
		var live: ControlProfile = ControlProfile.from_input_map("live")
		for action: StringName in InputAdapter.ACTIONS:
			if not ControlsModel.shows(live, action, device):
				continue
			assert_has(texts, ControlsModel.row_title(live, action, device))
			for at: int in ControlEdit.PLACES:
				assert_eq(_cell_text(action, at), ControlsModel.place_text(live, action, device, at), "%s, place %d" % [action, at])
		assert_eq(screen.title, ControlsScreen.TITLES[device])
		assert_eq(frame.pad_diagram().is_visible_in_tree(), false, "the small window of the tests has no room for the diagram")


func test_the_mouses_settings_head_the_keyboards_page() -> void:
	await _open_controls(ControlsModel.KEYS)
	assert_eq(screen.mouse_settings().listed_keys(), ControlsScreen.MOUSE_SETTINGS)
	await _pad(&"ui_up")
	assert_true(screen.mouse_settings().is_ancestor_of(screen.focused_option()), "above the profile's row")
	var saved: Variant = Settings.get_value(&"invert_look_y")
	await _pad(&"ui_accept")
	assert_ne(Settings.get_value(&"invert_look_y"), saved, "and they work there")
	Settings.set_value(&"invert_look_y", saved)
	await _open_controls()
	assert_null(screen.mouse_settings(), "the controller's page has none")


func test_the_text_under_the_list_says_what_the_control_in_focus_does() -> void:
	for device: StringName in PAGES:
		await _open_controls(device)
		screen.cell(InputAdapter.BRAKE, 0).grab_focus()
		await wait_process_frames(1)
		assert_string_contains(frame.detail_text(), ControlHelp.text_of(InputAdapter.BRAKE))
		assert_string_contains(frame.detail_text(), "change", "and how to change it")


func test_back_and_the_copy_stand_at_the_top_and_the_first_row_has_the_focus() -> void:
	for device: StringName in PAGES:
		await _open_controls(device)
		var bar: Node = screen.get_child(1)  # after the heading of the other views
		assert_eq([(bar.get_child(0) as Button).text, (bar.get_child(1) as Button).text], ["Back", "Save a copy..."])
		assert_not_null((bar.get_child(0) as Button).icon, "with the settings pages' arrow")
		assert_eq(screen.find_children("*", "Button", true, false).filter(func(b: Button) -> bool: return b.text == "Back" and b.icon != null).size(), 1)
		screen.focus_first()
		assert_ne(screen.focused_option().get_parent(), bar, "a press at once does not leave the page")


func test_the_target_button_of_the_keyboards_page_explains_itself() -> void:
	await _open_controls(ControlsModel.KEYS)
	assert_null(screen.cell(InputAdapter.TARGET_CYCLE, 0), "the standard profile has the other one on the controller alone")
	var texts: PackedStringArray = _texts(screen)
	assert_has(texts, "Target / target menu")
	assert_does_not_have(texts, "Target / target menu (second button)")
	screen.cell(InputAdapter.TARGET_NEXT, 0).grab_focus()
	await wait_process_frames(1)
	assert_string_contains(frame.detail_text(), "Tap to target the nearest enemy. Hold to open the target menu.")


func test_the_hint_names_only_what_works_on_the_control_in_focus() -> void:
	assert_true(ControlProfiles.bind(&"brake", "key:F9")["ok"])
	await _open_controls(ControlsModel.KEYS)
	DeviceInUse.note(InputEventKey.new())
	var wanted: Array[Dictionary] = [
		{"control": screen.cell(InputAdapter.FIRE, 0), "change": true, "clear": true},
		{"control": screen.cell(InputAdapter.PITCH_UP, 0), "change": true, "clear": false},
		{"control": screen.reset_button(InputAdapter.BRAKE), "change": false, "clear": false}]
	assert_eq(_cell_text(InputAdapter.PITCH_UP), "Not set", "the mouse pitches unasked")
	for case: Dictionary in wanted:
		(case["control"] as Button).grab_focus()
		await wait_process_frames(1)
		var said: String = frame.detail_text()
		assert_eq([said.contains(": change"), said.contains(": clear"), said.contains(": other groups")], [case["change"], case["clear"], true], said)
	await _open_controls()
	screen.cell(InputAdapter.FIRE, 0).grab_focus()
	await wait_process_frames(1)
	assert_false(frame.detail_text().contains(": clear"), "the controller keeps an action's last control")
	DeviceInUse.forget()


func test_the_diagram_lights_the_buttons_of_the_action_in_focus() -> void:
	await _open_controls()
	screen.cell(InputAdapter.FIRE, 0).grab_focus()
	assert_eq(frame.pad_diagram().highlighted(), [&"a"] as Array[StringName])
	await _pad(&"ui_cancel")
	assert_eq(frame.pad_diagram().highlighted().size(), 0, "nothing stays lit once the page is left")


# --- The walk ----------------------------------------------------------------------------------------------------


func test_the_pad_walks_down_every_row_and_b_leaves_the_page() -> void:
	await _open_controls()
	var walked: Dictionary[StringName, bool] = {}
	for i: int in InputAdapter.ACTIONS.size() + 4:
		walked[screen._focused_key()] = true
		await _pad(&"ui_down")
	for action: StringName in InputAdapter.ACTIONS:
		if screen.cell(action, 0) != null:
			assert_true(walked.has(action), String(action))
	await _pad(&"ui_cancel")
	assert_eq(frame.depth(), 1, "B at the list goes back to the page below")


func test_the_row_in_focus_is_never_cut() -> void:
	await _open_controls(ControlsModel.KEYS)
	frame.set_anchors_preset(Control.PRESET_TOP_LEFT)
	frame.size = Vector2(1280.0, 720.0)
	var scroll: ScrollContainer = screen.get_parent().get_parent() as ScrollContainer
	for i: int in 16:
		await _pad(&"ui_down")
		await wait_process_frames(2)
		var row: MenuRow = screen.focused_option().get_parent().get_parent() as MenuRow
		if row != null:
			assert_true(scroll.get_global_rect().grow(0.5).encloses(row.get_global_rect()), String(screen._focused_key()))
	assert_gt(scroll.scroll_vertical, 0, "the list had to scroll")


func test_left_and_right_walk_a_row_and_down_keeps_to_the_column() -> void:
	await _open_controls()
	screen.cell(InputAdapter.PITCH_UP, 0).grab_focus()
	await _pad(&"ui_right")
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.PITCH_UP, 1))
	await _pad(&"ui_right")
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.PITCH_UP, 1), "no Reset where nothing was changed")
	await _pad(&"ui_down")
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.PITCH_DOWN, 1))
	await _pad(&"ui_left")
	assert_eq(screen.focused_option(), screen.cell(InputAdapter.PITCH_DOWN, 0))


func test_the_shoulder_buttons_and_the_page_keys_jump_from_group_to_group() -> void:
	await _open_controls()
	var firsts: Array[StringName] = []
	for group: Dictionary in ControlHelp.GROUPS:
		firsts.append((group["actions"] as Array)[0])
	for first: StringName in firsts:
		await _press_button(JOY_BUTTON_RIGHT_SHOULDER)
		assert_eq(screen._focused_key(), first)
	await _press_button(JOY_BUTTON_RIGHT_SHOULDER)
	assert_eq(screen._focused_key(), ControlsScreen.KEY_LAYOUT, "round to the top")
	await _press_button(JOY_BUTTON_LEFT_SHOULDER)
	assert_eq(screen._focused_key(), firsts[-1])
	await _press_key(KEY_PAGEUP)
	assert_eq(screen._focused_key(), firsts[-2])
	await _press_key(KEY_PAGEDOWN)
	assert_eq(screen._focused_key(), firsts[-1])


func test_a_jump_puts_the_groups_heading_at_the_top_of_the_list() -> void:
	for device: StringName in PAGES:
		await _open_controls(device)
		frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		frame.size = Vector2(1280.0, 720.0)
		await wait_process_frames(4)
		var list := frame.get_node(^"%Scroll") as ScrollContainer
		var at_top: int = 0
		for key: int in [JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_LEFT_SHOULDER]:
			for i: int in ControlHelp.GROUPS.size():
				await _press_button(key)
				await wait_process_frames(3)
				var heading: Control = _heading_over(screen.focused_option())
				if heading == null:
					assert_eq(list.scroll_vertical, 0, "the page's first rows, with Back over them")
					continue
				var top: float = heading.global_position.y - list.global_position.y
				if list.scroll_vertical >= roundi(list.get_v_scroll_bar().max_value - list.size.y) - 1:
					assert_between(top, -0.5, list.size.y, "as far as the list's end allows")
				else:
					assert_almost_eq(top, 0.0, 1.0)
					at_top += 1
		assert_gt(at_top, 6, String(device))


# The heading of the group `option`'s row is in, or null over the first one.
func _heading_over(option: Control) -> Control:
	var at: int = MenuRow.of(option).get_index() if MenuRow.of(option) != null else 0
	while at > 0 and not (screen.get_child(at) is HBoxContainer and screen.get_child(at).get_child(1) is Label):
		at -= 1
	return screen.get_child(at) as Control if at > 0 else null


func test_a_control_stands_near_its_name_and_the_mouses_settings_in_the_same_column() -> void:
	for case: Array in [[Vector2(1920.0, 1080.0), 24], [Vector2(1280.0, 720.0), 24], [Vector2(1280.0, 720.0), 36]]:
		Settings.set_value(MenuText.SETTING, case[1])
		for device: StringName in PAGES:
			await _open_controls(device)
			frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
			frame.size = case[0]
			await wait_process_frames(4)
			var cell: Control = screen.cell(InputAdapter.FIRE, 0)
			var name := cell.get_parent().get_child(0) as Control
			assert_lte(cell.global_position.x - name.global_position.x, MenuText.scaled(560.0) + MenuRow.PART_GAP, "%s, %s" % [device, case])
			var row := cell.get_parent() as Control
			assert_lte(screen.reset_button(InputAdapter.FIRE).get_global_rect().end.x, row.get_global_rect().end.x + 0.5, "nothing past the row's end")
			var titles: Control = _heading_over(cell)
			assert_almost_eq((titles.get_child(1) as Control).global_position.x, cell.global_position.x, 1.0, "its title over it")
			if screen.mouse_settings() != null:
				for key: StringName in ControlsScreen.MOUSE_SETTINGS:
					assert_almost_eq(screen.mouse_settings()._fields[key].global_position.x, cell.global_position.x, 1.0, "%s, %s" % [key, case])
			frame.queue_free()
	Settings.reset(MenuText.SETTING)


# --- Controller layout ---------------------------------------------------------------------------------------------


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
	assert_eq(_cell_text(InputAdapter.FIRE), "B", "the bottom button of a Switch pad is printed B")
	Settings.reset(&"pad_layout")
	await get_tree().process_frame
	assert_eq(PadLayout.active, saved, "back to the detected layout")


# --- Profiles ----------------------------------------------------------------------------------------------------


func test_picking_a_profile_applies_it_and_the_diagram_follows() -> void:
	await _open_controls()
	assert_eq(_focused_text(), "Profile: Standard")
	assert_eq(frame.pad_diagram().legend.label_for(&"dpad_right"), "Comms menu", "the standard one opens the comms menu on D-pad right")
	await _pad(&"ui_accept")
	assert_eq(screen.current_view(), ControlsScreen.View.PROFILES)
	assert_eq(_focused_text(), "Standard  (in use)", "the profile in use has the focus")
	await _pad(&"ui_down")
	assert_eq(_focused_text(), "Classic")
	await _pad(&"ui_accept")
	assert_eq(ControlProfiles.active_name, "m1_classic")
	assert_eq(screen.current_view(), ControlsScreen.View.LIST, "back on the list")
	assert_string_contains(screen.status(), "You now use Classic")
	assert_eq(_focused_text(), "Profile: Classic")
	assert_string_contains(frame.pad_diagram().legend.label_for(&"dpad_right"), "Roll", "it rolls on the D-pad")
	assert_eq(_cell_text(InputAdapter.ROLL_RIGHT), "D-pad right", "the list shows the profile now in use")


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


# --- A copy under a name ---------------------------------------------------------------------------------------------


func _open_save_as() -> void:
	screen.focus_first()
	await _pad(&"ui_up")
	await _pad(&"ui_right")
	assert_eq(_focused_text(), "Save a copy...", "beside Back")
	await _pad(&"ui_accept")
	assert_eq(screen.current_view(), ControlsScreen.View.SAVE_AS)
	assert_eq(_focused_text(), "Save", "A saves under the suggested name")


func test_a_copy_is_saved_under_a_name_and_used() -> void:
	assert_true(ControlProfiles.bind(&"brake", "pad:button:2")["ok"])
	await _open_controls()
	await _open_save_as()
	assert_eq(screen.name_edit().text, "My controls")
	screen.name_edit().text = "Pilot One"
	await _pad(&"ui_accept")
	assert_eq(screen.current_view(), ControlsScreen.View.LIST)
	assert_eq(ControlProfiles.active_name, "pilot_one")
	assert_eq(screen.status(), "Saved as Pilot one.")
	assert_false(ControlProfiles.is_unsaved())
	var loaded: Dictionary = ControlProfiles.store.load_profile("pilot_one")
	assert_true(loaded["ok"])
	assert_has((loaded["profile"] as ControlProfile).descriptors_for(InputAdapter.BRAKE), "pad:button:2")
	assert_string_contains(_focused_text(), "Save a copy", "the focus is back on the row it came from")


func test_a_name_the_game_has_or_that_cannot_be_a_file_is_refused() -> void:
	await _open_controls()
	await _open_save_as()
	for bad: String in ["default", "bad/name!"]:
		screen.name_edit().text = bad
		await _pad(&"ui_accept")
		assert_eq(screen.current_view(), ControlsScreen.View.SAVE_AS, "the page stays for another name")
		assert_string_contains(screen.status(), "Not saved. Use another name")
	assert_eq(ControlProfiles.store.user_names().size(), 0)
	await _pad(&"ui_cancel")
	assert_eq(screen.current_view(), ControlsScreen.View.LIST, "B leaves it for the list")
	assert_eq(frame.depth(), 2)


# --- Reachable from both menus -----------------------------------------------------------------------------------


func test_the_front_end_opens_the_page_with_the_pad_alone() -> void:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	add_child_autofree(front)
	await wait_process_frames(2)
	frame = front.frame()
	await _walk_to("Settings")
	await _pad(&"ui_accept")
	await _pad(&"ui_down")
	assert_eq(_focused_text(), "Controls", "the second of the settings groups")
	await _pad(&"ui_accept")
	assert_eq(_focused_text(), "Controller mapping...", "the first row of the Controls page")
	await _pad(&"ui_accept")
	screen = frame.current_page() as ControlsScreen
	assert_not_null(screen)
	screen.persist = false
	await _start_capture_on(InputAdapter.BRAKE)
	await _press_button(JOY_BUTTON_BACK)
	screen.advance(1.0)
	await _pad(&"ui_accept")  # the button had a use: move it here
	assert_has(_bindings(InputAdapter.BRAKE), "pad:button:4")
	assert_string_contains(frame.pad_diagram().legend.label_for(&"back"), "Brake", "the diagram of the front end follows")
	await _pad(&"ui_cancel")
	assert_eq(frame.depth(), 3, "B leaves the page (back at Controls)")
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
	await _start_capture_on(InputAdapter.BRAKE)
	source.hold(InputAdapter.PAUSE)  # Start, as Main reads it
	await wait_physics_frames(3)
	source.release(InputAdapter.PAUSE)
	await wait_physics_frames(3)
	assert_true(main.pause_menu.is_open())
	assert_eq(frame.depth(), 4, "Start did not step back while a press was awaited")
	assert_true(screen.is_capturing())
	await _press_button(JOY_BUTTON_START)  # the press is taken, and is also the pause action
	source.hold(InputAdapter.PAUSE)
	await wait_physics_frames(3)
	source.release(InputAdapter.PAUSE)
	await wait_physics_frames(3)
	assert_eq(frame.depth(), 4, "nor did the same press arriving as the pause action just after")
	assert_eq(screen.current_view(), ControlsScreen.View.CONFLICT, "it asks: Start pauses the game")
	assert_true(main.pause_menu.is_open())
	main.pause_menu.close()
