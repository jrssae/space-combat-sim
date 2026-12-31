extends GutTest
## The Settings page (architecture §18, D57, Q15; AC3): built from the schema, the console-only entries left out, and driven
## the way a pad drives it. Change, apply, revert and reset work against a scratch `Settings` so the project's own file and the
## live audio buses stay as they were.

const SettingsScript := preload("res://src/autoload/settings.gd")
const FrameScene: PackedScene = preload("res://src/frontend/menu_frame.tscn")
const SCRATCH := "user://test_settings_screen.cfg"

var settings: SettingsScript
var frame: MenuFrame
var screen: SettingsScreen


func before_each() -> void:
	get_tree().paused = false
	_clean()
	settings = SettingsScript.new()
	settings.config_path = SCRATCH
	add_child_autofree(settings)
	frame = FrameScene.instantiate() as MenuFrame
	add_child_autofree(frame)
	var home := ChoiceListScreen.new()
	home.setup("HOME", [{"id": &"settings", "text": "Settings"}] as Array[Dictionary])
	frame.set_root(home)
	screen = MenuScreens.settings_screen() as SettingsScreen
	screen.settings = settings
	frame.push_screen(screen)
	await wait_process_frames(2)


func after_each() -> void:
	_clean()


func _clean() -> void:
	if FileAccess.file_exists(SCRATCH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(SCRATCH))


func _pad(action: StringName) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = action
		event.pressed = pressed
		event.strength = 1.0 if pressed else 0.0
		Input.parse_input_event(event)
		Input.flush_buffered_events()
		await get_tree().process_frame


func _focus(key: StringName) -> void:
	screen.control_of(key).grab_focus()
	await wait_process_frames(1)


func test_the_page_lists_the_menu_entries_and_hides_the_console_only_ones() -> void:
	for key: StringName in settings.schema.keys():
		if settings.schema.is_menu(key):
			assert_not_null(screen.control_of(key), "%s has a row" % key)
		else:
			assert_null(screen.control_of(key), "%s stays on the console" % key)
	assert_not_null(screen.control_of(&"master_volume"))
	assert_null(screen.control_of(&"physics_jitter_fix"))


func test_each_type_gets_its_control() -> void:
	assert_true(screen.control_of(&"invert_y") is CheckButton)
	assert_true(screen.control_of(&"stick_deadzone") is HSlider)
	assert_true(screen.control_of(&"camera_default") is OptionButton)


func test_the_pad_changes_a_value() -> void:
	await _focus(&"master_volume")
	assert_eq(screen.focused_key(), &"master_volume")
	await _pad(&"ui_left")
	assert_almost_eq(float(settings.get_value(&"master_volume")), 0.95, 1e-4)
	assert_eq(screen.value_text(&"master_volume"), "95%")
	await _pad(&"ui_right")
	await _pad(&"ui_right")
	assert_eq(float(settings.get_value(&"master_volume")), 1.0, "a slider stops at its end")


func test_a_flips_a_switch() -> void:
	var before: bool = bool(settings.get_value(&"invert_y"))
	await _focus(&"invert_y")
	await _pad(&"ui_accept")
	assert_eq(bool(settings.get_value(&"invert_y")), not before)
	assert_eq(screen.value_text(&"invert_y"), "On" if not before else "Off")


func test_the_bar_has_back_on_the_left_and_the_reset_well_away_on_every_page() -> void:
	for group: StringName in [&"", &"gameplay", &"controls", &"camera_hud", &"video", &"audio"]:
		var page: SettingsScreen = MenuScreens.settings_screen(group) as SettingsScreen
		page.settings = settings
		frame.push_screen(page)
		await wait_process_frames(2)
		var names: Array[String] = []
		var back: Button = page.action_button(&"back")
		var reset: Button = page.action_button(&"defaults")
		for child: Node in back.get_parent().get_children():
			if child is Button:
				names.append((child as Button).text)
		assert_eq(names, ["Back", "Reset %s to defaults" % ("all settings" if group.is_empty() else page.title)] as Array[String], "%s" % page.title)
		assert_not_null(back.icon, "an arrow stands before the word")
		assert_null(reset.icon)
		assert_gte(reset.global_position.x - back.get_global_rect().end.x, SettingsScreen.BAR_GAP, "neither is pressed for the other")
		page.action_button(&"back").pressed.emit()
		assert_eq(frame.current_page(), screen, "Back leaves %s" % page.title)


func test_a_change_is_in_the_file_by_itself() -> void:
	await _focus(&"sfx_volume")
	settings.set_value(&"comms_volume", 0.2)  # as the console does, for this run
	await _pad(&"ui_left")
	assert_false(FileAccess.file_exists(SCRATCH), "a drag is one write, a moment after its last step")
	await wait_seconds(SettingsScreen.SettingsScript.KEEP_DELAY_S + 0.2)
	assert_almost_eq(_in_file("sfx_volume"), 0.75, 1e-4)
	assert_almost_eq(_in_file("comms_volume"), float(settings.schema.get_default(&"comms_volume")), 1e-4, "the console's is not")


func test_leaving_the_page_writes_the_last_change_at_once() -> void:
	await _focus(&"sfx_volume")
	await _pad(&"ui_left")
	screen.action_button(&"back").pressed.emit()
	await wait_process_frames(3)
	assert_almost_eq(_in_file("sfx_volume"), 0.75, 1e-4)


func _in_file(key: String) -> float:
	var cfg := ConfigFile.new()
	return float(cfg.get_value("settings", key)) if cfg.load(SCRATCH) == OK else NAN


func test_the_reset_asks_first_and_puts_every_listed_setting_back() -> void:
	settings.set_value(&"ui_volume", 0.1)
	settings.set_value(&"stick_deadzone", 0.2)
	screen.action_button(&"defaults").pressed.emit()
	await wait_process_frames(2)
	assert_true(frame.current_page() is ConfirmScreen, "it asks")
	assert_eq((frame.current_page().focused_option() as Button).text, "No")
	frame.go_back()
	await wait_process_frames(2)
	assert_almost_eq(float(settings.get_value(&"ui_volume")), 0.1, 1e-4, "No changes nothing")
	await _reset(screen)
	assert_eq(frame.current_page(), screen, "back on the page")
	for key: StringName in screen.listed_keys():
		assert_eq(settings.get_value(key), settings.schema.get_default(key), "%s is its default" % key)
	assert_ne(screen.status(), "", "it says so")


func test_the_reset_of_a_page_changes_that_page_alone() -> void:
	for group: Dictionary in SettingsSchema.GROUPS:
		var page: SettingsScreen = MenuScreens.settings_screen(group["id"]) as SettingsScreen
		page.settings = settings
		frame.push_screen(page)
		await wait_process_frames(2)
		var changed: Dictionary[StringName, Variant] = {}
		for key: StringName in settings.schema.keys():
			if key != &"control_profile":
				settings.set_value(key, _another_value(key))
				changed[key] = settings.get_value(key)
		page.action_button(&"defaults").pressed.emit()
		await wait_process_frames(2)
		assert_eq(frame.current_page().title, "Reset %s to defaults?" % page.title)
		frame.go_back()
		await _reset(page)
		for key: StringName in changed:
			var own: bool = page.listed_keys().has(key) or page.listed_keys().has(StringName(settings.schema.get_entry(key).get("reset_with", &"")))
			assert_eq(settings.get_value(key), settings.schema.get_default(key) if own else changed[key], "%s: %s" % [page.title, key])
		frame.go_back()


# A value of the setting that is not its default.
func _another_value(key: StringName) -> Variant:
	var entry: Dictionary = settings.schema.get_entry(key)
	var usual: Variant = settings.schema.get_default(key)
	if usual is bool:
		return not usual
	if entry.has("choices"):
		for choice: Variant in entry["choices"]:
			if choice != usual:
				return choice
	return entry["max"] if entry.has("max") and usual != entry["max"] else entry.get("min", usual)


func _reset(page: SettingsScreen) -> void:
	page.action_button(&"defaults").pressed.emit()
	await wait_process_frames(2)
	(frame.current_page() as ConfirmScreen).confirmed.emit()
	await wait_process_frames(2)


func test_a_console_change_shows_on_the_open_page() -> void:
	settings.set_value(&"hud_targeting_grid", true)
	assert_eq(screen.value_text(&"hud_targeting_grid"), "On")


func test_up_from_the_first_row_reaches_the_buttons_and_back_leaves() -> void:
	screen.focus_first()
	await wait_process_frames(1)
	assert_eq(screen.focused_key(), screen.listed_keys()[0])
	await _pad(&"ui_up")
	assert_eq(screen.focused_option(), screen.action_button(&"back"))
	var depth: int = frame.depth()
	await _pad(&"ui_cancel")
	assert_eq(frame.depth(), depth - 1, "B goes back")


func test_the_right_panel_explains_the_focused_setting() -> void:
	await _focus(&"master_volume")
	var info: Dictionary = screen.info()
	assert_false(info.is_empty())
	assert_gt(frame.objectives_panel().shown_lines().size(), 0)


func test_changes_drive_the_audio_bus_volume() -> void:
	# The live Settings drives the bus; this checks the page's value reaches the same setting the director reads.
	assert_eq(AudioBuses.bus_of_setting(&"ui_volume"), AudioBuses.UI)
	assert_not_null(screen.control_of(&"ui_volume"))
	assert_not_null(screen.control_of(&"comms_volume"))


func test_a_group_page_lists_only_its_categories_and_is_titled() -> void:
	for group: Dictionary in SettingsSchema.GROUPS:
		var page: SettingsScreen = MenuScreens.settings_screen(group["id"]) as SettingsScreen
		page.settings = settings
		frame.push_screen(page)
		await wait_process_frames(1)
		assert_eq(page.title, group["title"])
		var wanted: Array[StringName] = SettingsMenuModel.new(null, SettingsSchema.categories_of_group(group["id"])).visible_keys()
		assert_eq(page.listed_keys(), wanted, "%s lists its own settings" % group["title"])
		assert_false(wanted.is_empty())
		assert_false(page.show_pad, "no controller diagram on a settings page")
		frame.go_back()


# --- The Controls page: the links to the mapping pages, the mouse and the two inversions ------------------------------


func _open_controls() -> SettingsScreen:
	var page: SettingsScreen = MenuScreens.settings_screen(&"controls") as SettingsScreen
	page.settings = settings
	frame.push_screen(page)
	await wait_process_frames(2)
	return page


# A key or a pad button, down and up, through the real input path.
func _tap(event: InputEvent) -> void:
	for pressed: bool in [true, false]:
		var sent: InputEvent = event.duplicate()
		sent.set(&"pressed", pressed)
		Input.parse_input_event(sent)
		Input.flush_buffered_events()
		await get_tree().process_frame


func _key(code: Key) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	return key


func _pad_button(index: JoyButton) -> InputEventJoypadButton:
	var button := InputEventJoypadButton.new()
	button.button_index = index
	return button


func _click(control: Control, at: Vector2 = Vector2(0.5, 0.5)) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.position = control.get_global_rect().position + control.get_global_rect().size * at
	click.global_position = click.position
	control.notification(Control.NOTIFICATION_MOUSE_ENTER)  # the headless window is too small for a real hover there
	for pressed: bool in [true, false]:
		var sent := click.duplicate() as InputEventMouseButton
		sent.pressed = pressed
		get_viewport().push_input(sent, true)
		await get_tree().process_frame


func test_the_controls_page_starts_with_the_mapping_pages_then_the_mouse_and_the_inversions() -> void:
	var page: SettingsScreen = await _open_controls()
	assert_eq(page.title, "Controls")
	assert_eq(page.focused_option(), page.page_button(ControlsModel.PAD), "the first row has the focus")
	assert_eq(page.listed_keys().slice(0, 3), [&"mouse_sensitivity", &"invert_y", &"invert_look_y"] as Array[StringName])
	assert_eq(page.value_text(&"mouse_sensitivity"), "100%")
	assert_string_contains(page.row_text(&"invert_y"), "the ship")
	assert_string_contains(page.row_text(&"invert_look_y"), "the camera")
	assert_string_contains(String(settings.schema.get_entry(&"mouse_sensitivity")["doc"]), "higher is more sensitive")


func test_every_row_of_the_controls_page_answers_to_the_pad_and_to_the_keyboard() -> void:
	var devices: Array[Dictionary] = [
		{"name": "keyboard", "down": _key(KEY_DOWN), "left": _key(KEY_LEFT), "right": _key(KEY_RIGHT),
			"accept": _key(KEY_ENTER), "back": _key(KEY_ESCAPE)},
		{"name": "pad", "down": _pad_button(JOY_BUTTON_DPAD_DOWN), "left": _pad_button(JOY_BUTTON_DPAD_LEFT),
			"right": _pad_button(JOY_BUTTON_DPAD_RIGHT), "accept": _pad_button(JOY_BUTTON_A), "back": _pad_button(JOY_BUTTON_B)}]
	for device: Dictionary in devices:
		var page: SettingsScreen = await _open_controls()
		for id: StringName in [ControlsModel.PAD, ControlsModel.KEYS]:
			assert_eq(page.focused_option(), page.page_button(id), "%s: on the row of %s" % [device["name"], id])
			await _tap(device["accept"])
			var mapping: ControlsScreen = frame.current_page() as ControlsScreen
			assert_not_null(mapping, "%s: it opens" % device["name"])
			if mapping == null:
				return
			assert_eq(mapping.device, id)
			await _tap(device["back"])
			assert_eq(frame.current_page(), page, "%s: and back" % device["name"])
			await _tap(device["down"])
		for key: StringName in page.listed_keys():
			assert_eq(page.focused_key(), key, "%s: down reaches %s" % [device["name"], key])
			var before: Variant = settings.get_value(key)
			await _tap(device["right"])
			assert_ne(settings.get_value(key), before, "%s: right raises %s" % [device["name"], key])
			await _tap(device["left"])
			assert_almost_eq(float(settings.get_value(key)), float(before), 1e-6, "%s: left puts %s back" % [device["name"], key])
			await _tap(device["down"])
		assert_eq(page.focused_option(), page.action_button(&"back"), "%s: past the last row are the buttons" % device["name"])
		await _tap(device["back"])


func test_the_mouse_works_every_row_of_the_controls_page() -> void:
	frame.set_anchors_preset(Control.PRESET_TOP_LEFT)
	frame.size = Vector2(1280.0, 720.0)
	frame.position = Vector2(2000.0, 0.0)  # clear of the test runner's own window, which would take the clicks
	var page: SettingsScreen = await _open_controls()
	var scroll: ScrollContainer = _scroll_of(page)
	for id: StringName in [ControlsModel.PAD, ControlsModel.KEYS]:
		await _show(scroll, page.page_button(id))
		await _click(page.page_button(id))
		var opened: bool = frame.current_page() is ControlsScreen
		assert_true(opened, "a click opens the %s page" % id)
		if not opened:
			return
		frame.go_back()
		await wait_process_frames(2)
	for key: StringName in page.listed_keys():
		var before: Variant = settings.get_value(key)
		await _show(scroll, page.control_of(key))
		await _click(page.control_of(key), Vector2(0.9, 0.5))
		assert_ne(settings.get_value(key), before, "a click changes %s" % key)


func _scroll_of(page: Control) -> ScrollContainer:
	var at: Node = page
	while at != null and not at is ScrollContainer:
		at = at.get_parent()
	return at as ScrollContainer


func _show(scroll: ScrollContainer, control: Control) -> void:
	scroll.ensure_control_visible(control)
	await wait_process_frames(2)


func test_the_sensitivitys_slider_travels_by_ratio() -> void:
	var page: SettingsScreen = await _open_controls()
	var slider: HSlider = page.control_of(&"mouse_sensitivity") as HSlider
	assert_true(slider.exp_edit)
	assert_between(slider.ratio, 0.4, 0.6, "the default sits near the middle of a range from a tenth to twelve times it")
	assert_false((page.control_of(&"stick_deadzone") as HSlider).exp_edit)


func test_defaults_also_puts_back_a_free_look_tuned_apart_by_an_older_file() -> void:
	settings.set_value(&"mouse_look_ratio", 3.0)
	settings.set_value(&"mouse_sensitivity", 2.0)
	var page: SettingsScreen = await _open_controls()
	await _reset(page)
	assert_eq(settings.get_value(&"mouse_sensitivity"), 1.0)
	assert_eq(settings.get_value(&"mouse_look_ratio"), 1.0)


# --- The menu text size by mouse, which moves the row under the pointer -----------------------------------------------


# The left button on the slider: down at `from` (its share of the width), a move to each of `through`, and up.
func _drag(slider: HSlider, from: float, through: Array[float], between: Callable) -> void:
	var at := func(share: float) -> Vector2: return slider.global_position + slider.size * Vector2(share, 0.5)
	var button := InputEventMouseButton.new()
	button.button_index = MOUSE_BUTTON_LEFT
	button.pressed = true
	button.position = at.call(from)
	get_viewport().push_input(button, true)
	for share: float in through:
		var motion := InputEventMouseMotion.new()
		motion.button_mask = MOUSE_BUTTON_MASK_LEFT
		motion.position = at.call(share)
		motion.relative = Vector2(5.0, 0.0)
		get_viewport().push_input(motion, true)
		await get_tree().process_frame
		between.call()
	button = button.duplicate()
	button.pressed = false
	get_viewport().push_input(button, true)
	await get_tree().process_frame


func test_the_menu_text_size_is_applied_when_the_mouse_lets_go() -> void:
	var page: SettingsScreen = await _video_in_the_window()
	var slider := page.control_of(MenuText.SETTING) as HSlider
	var shown: Array[String] = []
	await _drag(slider, 0.35, [0.5, 0.7, 0.8] as Array[float], func() -> void:
		assert_eq(settings.get_value(MenuText.SETTING), 24, "nothing changes under the pointer")
		shown.append(page.value_text(MenuText.SETTING)))
	assert_eq(shown.size(), 3)
	assert_true(shown[0] != shown[1] and shown[1] != shown[2], "the number follows the mouse: %s" % [shown])
	assert_eq(str(settings.get_value(MenuText.SETTING)), shown[2], "and is what letting go applies")
	await _focus_on(page, MenuText.SETTING)
	var before: int = settings.get_value(MenuText.SETTING)
	await _pad(&"ui_left")
	assert_eq(settings.get_value(MenuText.SETTING), before - 1, "a step by the pad or a key counts at once")


func test_another_slider_still_counts_while_the_mouse_moves_it() -> void:
	var page: SettingsScreen = await _video_in_the_window()
	var seen: Array[float] = []
	await _drag(page.control_of(&"particle_density") as HSlider, 0.9, [0.6, 0.3] as Array[float], func() -> void:
		seen.append(float(settings.get_value(&"particle_density"))))
	assert_gt(seen[0], seen[1])


func _video_in_the_window() -> SettingsScreen:
	frame.set_anchors_preset(Control.PRESET_TOP_LEFT)
	frame.size = Vector2(1280.0, 720.0)
	frame.position = Vector2(2000.0, 0.0)  # clear of the test runner's own window, which would take the clicks
	var page: SettingsScreen = MenuScreens.settings_screen(&"video") as SettingsScreen
	page.settings = settings
	frame.push_screen(page)
	await wait_process_frames(3)
	return page


func _focus_on(page: SettingsScreen, key: StringName) -> void:
	page.control_of(key).grab_focus()
	await wait_process_frames(1)


# --- How the pages look -----------------------------------------------------------------------------------------------


func test_a_page_with_one_section_has_no_heading() -> void:
	for case: Array in [[&"video", 0], [&"audio", 0], [&"controls", 2], [&"gameplay", 2], [&"camera_hud", 2]]:
		var page: SettingsScreen = MenuScreens.settings_screen(case[0]) as SettingsScreen
		page.settings = settings
		frame.push_screen(page)
		var headings: Array = page.get_children().filter(func(child: Node) -> bool: return child is Label and (child as Label).theme_type_variation == &"Heading")
		assert_eq(headings.size(), case[1], String(case[0]))
		frame.go_back()


func test_custom_resolution_is_in_the_list_only_while_it_is_the_saved_one() -> void:
	var list := screen.control_of(&"upscale_preset") as OptionButton
	var names := func() -> Array: return range(list.item_count).map(func(i: int) -> String: return list.get_item_text(i))
	assert_does_not_have(names.call(), "Custom")
	settings.set_value(&"upscale_preset", &"custom")
	assert_has(names.call(), "Custom")
	assert_eq(screen.value_text(&"upscale_preset"), "Custom")
	list.select(0)
	list.item_selected.emit(0)
	assert_eq(settings.get_value(&"upscale_preset"), &"native")
	assert_does_not_have(names.call(), "Custom")
	assert_eq(screen.value_text(&"upscale_preset"), "Full (100%)")


func test_the_settings_lists_diagram_shows_while_a_controller_is_connected() -> void:
	frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	frame.size = Vector2(1920.0, 1080.0)
	frame.push_screen(MenuScreens.settings())
	await wait_process_frames(2)
	var panel := frame.get_node(^"%PadPanel") as Control
	assert_false(panel.visible, "a test run knows no controller")
	Joypads.report.note_connected(91, "Pad", "0", true, 0.0)
	Joypads.changed.emit()
	await wait_process_frames(2)
	assert_true(panel.visible)
	Joypads.report.note_disconnected(91, 0.0)
	Joypads.changed.emit()
	await wait_process_frames(2)
	assert_false(panel.visible)


func test_a_switch_that_is_off_has_an_outlined_track() -> void:
	var switch := screen.control_of(&"invert_y") as CheckButton
	var off := switch.get_theme_icon(&"unchecked") as DPITexture
	var on := switch.get_theme_icon(&"checked") as DPITexture
	assert_not_null(off, "the menus' own")
	assert_eq(off.get_size(), on.get_size())
	assert_string_contains(off.get_source(), "fill='none' stroke='#fff' stroke-width='2'")
	assert_gte(switch.get_theme_color(&"button_unchecked_color").a, 0.8, "bright enough to see")


func test_the_names_of_the_settings_say_what_they_set() -> void:
	assert_eq(screen.row_text(&"encounter_max_ships"), "Encounter ship limit")
	assert_eq(screen.row_text(&"pause_backdrop"), "Moving camera while paused")
