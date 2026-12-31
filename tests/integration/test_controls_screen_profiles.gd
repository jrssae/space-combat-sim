extends ControlsScreenCase
## The mapping pages' profiles (architecture §18.31): choosing one, deleting one, saving the changes made on the page in it or as a
## copy under a name, what happens to unsaved changes when the page is left, and the page's own reset.


func _names() -> PackedStringArray:
	return ControlProfiles.store.user_names()


func _open_list() -> ProfileListScreen:
	screen.focus_first()
	await _choose("Profile:")
	return _page() as ProfileListScreen


# --- Choosing ----------------------------------------------------------------------------------------------------


func test_picking_a_profile_applies_it_and_the_diagram_follows() -> void:
	await _open_controls()
	assert_eq(_focused_text(), "Profile: Standard")
	assert_eq(frame.pad_diagram().legend.label_for(&"dpad_right"), "Comms menu", "the standard one opens the comms menu on D-pad right")
	await _pad(&"ui_accept")
	assert_not_null(_page() as ProfileListScreen)
	assert_eq(_focused_text(), "Standard  (in use)", "the profile in use has the focus")
	await _pad(&"ui_down")
	assert_eq(_focused_text(), "Classic")
	await _pad(&"ui_accept")
	assert_eq(ControlProfiles.active_name, "m1_classic")
	assert_eq(_page(), screen, "back on the list")
	assert_string_contains(screen.status(), "You now use Classic")
	assert_eq(_focused_text(), "Profile: Classic")
	assert_string_contains(frame.pad_diagram().legend.label_for(&"dpad_right"), "Roll", "it rolls on the D-pad")
	assert_eq(_cell_text(InputAdapter.ROLL_RIGHT), "D-pad right", "the list shows the profile now in use")


func test_b_in_the_picker_goes_back_to_the_list_not_out_of_the_page() -> void:
	await _open_controls()
	await _pad(&"ui_accept")
	await _pad(&"ui_cancel")
	assert_eq(_page(), screen)
	assert_eq(frame.depth(), 2)
	assert_string_contains(_focused_text(), "Profile:", "to the row it left")


func test_the_choice_is_kept_for_the_next_start() -> void:
	Settings.config_path = SETTINGS_PATH
	await _open_controls()
	screen.persist = true
	await _pad(&"ui_accept")
	await _choose("Classic")
	assert_eq(_profile_in_the_file(), "m1_classic")


func _profile_in_the_file() -> String:
	var cfg := ConfigFile.new()
	assert_eq(cfg.load(SETTINGS_PATH), OK, "the settings file was written")
	return cfg.get_value("settings", "control_profile", "")


func test_another_profile_asks_before_it_drops_changes() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _clear_control(InputAdapter.FIRE)
	var list: ProfileListScreen = await _open_list()
	await _choose("Classic")
	assert_eq(_page().title, "Drop your changes?")
	await _pad(&"ui_accept")  # the focus starts on No
	assert_eq([_page(), ControlProfiles.active_name, ControlProfiles.is_unsaved()], [list, ControlProfile.DEFAULT_NAME, true])
	await _choose("Classic")
	await _choose("Yes")
	assert_eq([_page(), ControlProfiles.active_name, ControlProfiles.is_unsaved()], [screen, "m1_classic", false])


# --- Deleting ----------------------------------------------------------------------------------------------------


func test_a_profile_is_deleted_after_a_question_and_a_built_in_one_has_no_delete() -> void:
	for named: String in ["pilot_one", "pilot_two"]:
		assert_true(ControlProfiles.save_as(named).is_empty())
	await _open_controls()
	var list: ProfileListScreen = await _open_list()
	for entry: Dictionary in ControlProfiles.store.entries():
		assert_eq(list.delete_button(entry["name"]) == null, bool(entry["builtin"]), String(entry["name"]))
	await _walk_to("Pilot one")
	await _pad(&"ui_right")
	assert_eq(_focused_text(), "Delete")
	await _pad(&"ui_accept")
	assert_eq([_page().title, _focused_text()], ["Delete Pilot one?", "No"])
	await _pad(&"ui_cancel")
	assert_eq([_page(), _names()], [list, PackedStringArray(["pilot_one", "pilot_two"])], "B keeps it")
	assert_eq(_focused_text(), "Delete")
	await _pad(&"ui_accept")
	await _choose("Yes")
	assert_eq([_page(), _names()], [list, PackedStringArray(["pilot_two"])])
	assert_null(list.button_of("pilot_one"))
	assert_string_contains(frame.detail_text(), "Pilot one is deleted.")
	assert_eq(ControlProfiles.active_name, "pilot_two", "the one in use stays")


func test_the_standard_controls_take_the_place_of_a_deleted_profile_in_use() -> void:
	Settings.config_path = SETTINGS_PATH
	var standard: PackedStringArray = _bindings(InputAdapter.BRAKE)
	assert_true(ControlProfiles.bind(&"brake", "key:F9")["ok"])
	assert_true(ControlProfiles.save_as("pilot_one").is_empty())
	assert_ne(_bindings(InputAdapter.BRAKE), standard)
	await _open_controls()
	screen.persist = true
	var list: ProfileListScreen = await _open_list()
	list.delete_button("pilot_one").pressed.emit()
	await wait_process_frames(2)
	assert_string_contains(frame.detail_text(), "Standard takes its place")
	await _choose("Yes")
	assert_eq([ControlProfiles.active_name, _bindings(InputAdapter.BRAKE), _names().size()], [ControlProfile.DEFAULT_NAME, standard, 0])
	assert_eq(_profile_in_the_file(), ControlProfile.DEFAULT_NAME, "the next start does not look for it")
	await _pad(&"ui_cancel")
	assert_eq(_focused_text(), "Profile: Standard")


# --- Saving ------------------------------------------------------------------------------------------------------


func test_save_changes_works_only_for_a_changed_profile_of_the_players_own() -> void:
	await _open_controls(ControlsModel.KEYS)
	assert_true(_bar_button("Save changes").disabled, "nothing changed")
	await _clear_control(InputAdapter.FIRE)
	assert_eq(_names().size(), 0, "nothing is written until the player saves")
	assert_true(_bar_button("Save changes").disabled, "Standard came with the game")
	assert_true(ControlProfiles.save_as("pilot_one").is_empty())
	await _open_controls(ControlsModel.KEYS)
	assert_true(_bar_button("Save changes").disabled, "saved")
	await _clear_control(InputAdapter.BRAKE)
	assert_string_ends_with(screen.status(), "Not saved yet.")
	assert_eq((screen._list.lines[1 + screen.mouse_settings().focus_column().size()][0] as Button).text, "Profile: Pilot one (unsaved changes)")
	assert_false(_bar_button("Save changes").disabled)


func test_save_changes_keeps_them_in_the_profile_in_use() -> void:
	Settings.config_path = SETTINGS_PATH
	assert_true(ControlProfiles.save_as("pilot_one").is_empty())
	await _open_controls(ControlsModel.KEYS)
	screen.persist = true
	await _clear_control(InputAdapter.FIRE)
	var changed: PackedStringArray = _bindings(InputAdapter.FIRE)
	screen.focus_first()
	await _pad(&"ui_up")
	await _pad(&"ui_right")
	assert_eq(_focused_text(), "Save changes", "beside Back")
	await _pad(&"ui_accept")
	assert_eq([screen.status(), ControlProfiles.is_unsaved(), _names()], ["Saved in Pilot one.", false, PackedStringArray(["pilot_one"])])
	assert_eq(_focused_text(), "Profile: Pilot one")
	assert_true(_bar_button("Save changes").disabled)
	assert_eq(_profile_in_the_file(), "pilot_one", "and the next start uses it")
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	assert_ne(_bindings(InputAdapter.FIRE), changed)
	assert_true(ControlProfiles.use("pilot_one")["ok"])
	assert_eq(_bindings(InputAdapter.FIRE), changed)


func test_leaving_with_changes_asks_what_to_do_with_them() -> void:
	assert_true(ControlProfiles.save_as("pilot_one").is_empty())
	var before: PackedStringArray = _bindings(InputAdapter.FIRE)
	for answer: String in ["Stay on this page", "Drop changes", "Save changes"]:
		await _open_controls(ControlsModel.KEYS)
		await _clear_control(InputAdapter.FIRE)
		await _pad(&"ui_cancel")
		assert_eq(_page().title, "Save your changes?")
		await _choose(answer)
		assert_eq(frame.depth(), 2 if answer.begins_with("Stay") else 1, answer)
		assert_eq(ControlProfiles.is_unsaved(), answer.begins_with("Stay"), answer)
		assert_eq(_bindings(InputAdapter.FIRE) == before, answer.begins_with("Drop"), answer)
	assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	await _open_controls(ControlsModel.KEYS)
	await _pad(&"ui_cancel")
	assert_eq(frame.depth(), 1, "without a change it just leaves")


func test_leaving_with_changes_to_a_built_in_profile_offers_a_profile_of_ones_own() -> void:
	await _open_controls(ControlsModel.KEYS)
	await _clear_control(InputAdapter.FIRE)
	_bar_button("Back").pressed.emit()
	await wait_process_frames(2)
	await _choose("Save as My controls")
	assert_eq([frame.depth(), ControlProfiles.active_name, _names()], [1, "my_controls", PackedStringArray(["my_controls"])])


# --- A copy under a name -------------------------------------------------------------------------------------------


func _open_save_as() -> ProfileNameScreen:
	screen.focus_first()
	await _pad(&"ui_up")
	while not _focused_text().begins_with("Save copy as") and screen.focused_option() != _bar_button("Reset"):
		await _pad(&"ui_right")
	await _pad(&"ui_accept")
	assert_eq(_focused_text(), "Save", "A saves under the suggested name")
	return _page() as ProfileNameScreen


func test_a_copy_is_saved_under_a_name_and_used() -> void:
	assert_true(ControlProfiles.bind(&"brake", "pad:button:2")["ok"])
	await _open_controls()
	var page: ProfileNameScreen = await _open_save_as()
	assert_eq(page.name_edit().text, "My controls")
	page.name_edit().text = "Pilot One"
	await _pad(&"ui_accept")
	assert_eq(_page(), screen)
	assert_eq(ControlProfiles.active_name, "pilot_one")
	assert_eq(screen.status(), "Saved as Pilot one.")
	assert_false(ControlProfiles.is_unsaved())
	var loaded: Dictionary = ControlProfiles.store.load_profile("pilot_one")
	assert_true(loaded["ok"])
	assert_has((loaded["profile"] as ControlProfile).descriptors_for(InputAdapter.BRAKE), "pad:button:2")
	assert_eq(_focused_text(), "Profile: Pilot one", "the focus is on the profile now in use")


func test_a_name_that_cannot_be_used_turns_the_field_red_with_the_reason_under_it() -> void:
	assert_true(ControlProfiles.save_as("ace").is_empty())
	await _open_controls()
	var page: ProfileNameScreen = await _open_save_as()
	var edit: LineEdit = page.name_edit()
	var usual: Color = (edit.get_theme_stylebox(&"normal") as StyleBoxFlat).border_color
	var wrong: Dictionary[String, String] = {"bad/name": "cannot have \"/\"", "  ": "Type a name.", "x".repeat(33): "too long: 33 characters, and 32",
			"standard": "already a profile called Standard", "Ace": "already a profile called Ace", "con": "keeps this name"}
	for bad: String in wrong:
		edit.text = bad
		edit.text_changed.emit(bad)
		assert_string_contains(page.problem(), wrong[bad])
		for state: StringName in [&"normal", &"focus"]:
			var box := edit.get_theme_stylebox(state) as StyleBoxFlat
			if state == &"normal" or box.border_width_top > 0:
				assert_gt(box.border_color.r, box.border_color.g + 0.3, "%s: red, %s" % [bad, state])
		await wait_process_frames(2)
		var why := page.get_child(page.get_children().find(edit) + 1) as Label
		assert_eq([why.text, why.is_visible_in_tree()], [page.problem(), true], "right under the field")
		assert_gt(why.get_theme_color(&"font_color").r, why.get_theme_color(&"font_color").g + 0.3)
		page._save_button.pressed.emit()
		assert_eq([_page(), _names()], [page, PackedStringArray(["ace"])], "%s: not saved" % bad)
		assert_true(edit.has_focus(), "on the field to put it right")
		edit.text = "Ace two"
		edit.text_changed.emit(edit.text)
		assert_eq([page.problem(), (edit.get_theme_stylebox(&"normal") as StyleBoxFlat).border_color], ["", usual], "gone once it is right")
	await _press_key(KEY_ENTER)
	assert_eq([_page(), ControlProfiles.active_name], [screen, "ace_two"])


# --- The page's own reset ------------------------------------------------------------------------------------------


func test_the_reset_of_a_mapping_page_leaves_every_other_page_alone() -> void:
	var saved: Dictionary = {}
	for key: StringName in Settings.schema.keys():
		saved[key] = Settings.get_value(key)
	Settings.set_value(&"mouse_sensitivity", 3.0)
	Settings.set_value(&"stick_deadzone", 0.2)
	Settings.set_value(&"sfx_volume", 0.11)
	Settings.set_value(&"pad_layout", &"switch")
	for device: StringName in [ControlsModel.PAD, ControlsModel.KEYS]:
		var other: StringName = ControlsModel.KEYS if device == ControlsModel.PAD else ControlsModel.PAD
		assert_true(ControlProfiles.bind(&"brake", "key:F9")["ok"])
		assert_true(ControlProfiles.bind(&"brake", "pad:button:2")["ok"])
		var theirs: PackedStringArray = ControlEdit.on_side(ControlProfile.from_input_map("live"), InputAdapter.BRAKE, other)
		var settings_were: Array = [Settings.get_value(&"mouse_sensitivity"), Settings.get_value(&"pad_layout")]
		await _open_controls(device)
		_bar_button("Reset").pressed.emit()
		await wait_process_frames(2)
		assert_eq(_page().title, "Reset %s to defaults?" % ControlsScreen.TITLES[device])
		await _choose("Yes")
		assert_eq(_page(), screen)
		assert_string_contains(screen.status(), "has its defaults again")
		var live: ControlProfile = ControlProfile.from_input_map("live")
		for action: StringName in InputAdapter.ACTIONS:
			assert_false(ControlEdit.differs(live, ControlProfiles.store.default_profile(), action, device), "%s, %s" % [device, action])
		assert_eq(ControlEdit.on_side(live, InputAdapter.BRAKE, other), theirs, "the other page's stay")
		if device == ControlsModel.PAD:
			assert_eq([Settings.get_value(&"mouse_sensitivity"), Settings.get_value(&"pad_layout")], [settings_were[0], &"auto"])
		else:
			assert_eq(Settings.get_value(&"mouse_sensitivity"), Settings.schema.get_default(&"mouse_sensitivity"))
		assert_almost_eq(float(Settings.get_value(&"stick_deadzone")), 0.2, 1e-4, "the Controls page's own")
		assert_almost_eq(float(Settings.get_value(&"sfx_volume")), 0.11, 1e-4)
		assert_true(ControlProfiles.use(ControlProfile.DEFAULT_NAME)["ok"])
	for key: StringName in saved:
		Settings.set_value(key, saved[key])
