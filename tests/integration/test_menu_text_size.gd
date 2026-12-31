extends GutTest
## The menus' type size (`menu_text_size`): every menu page at its smallest, default and largest step, in a small and a full HD
## window, shows all of its text inside its boxes.

const FrontEndScene: PackedScene = preload("res://src/frontend/front_end.tscn")
const PauseScene: PackedScene = preload("res://src/hud/pause_menu.tscn")
const DebriefScene: PackedScene = preload("res://src/frontend/debrief_screen.tscn")
const LoadingScene: PackedScene = preload("res://src/frontend/loading_screen.tscn")
const WINDOWS: Array[Vector2] = [Vector2(1280, 720), Vector2(1920, 1080)]
const OBJECTIVES: Array[Dictionary] = [
	{"id": &"a", "text": "Escort the freighter to the jump gate", "primary": true, "state": &"active"},
	{"id": &"b", "text": "Bring every wingman home", "primary": false, "state": &"active"}]
## A text that scrolls shows at least this many lines at once.
const LEAST_LINES: float = 3.0
## One of each kind and the ones with the longest text.
const SHIPS: Array[StringName] = [&"starfury_aurora", &"drakh_carrier", &"raider_fighter", &"ea_explorer", &"shadow_battlecrab"]

var game: RecordingGame
var _saved: Variant = null
var _problems: PackedStringArray = []
var _scrolled: int = 0  # pages whose right panel scrolled
var _bars: int = 0  # pages whose list has a scroll bar


func before_each() -> void:
	get_tree().paused = false
	_saved = Settings.get_value(MenuText.SETTING)
	_problems.clear()
	game = RecordingGame.new()
	autofree(game)


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(MenuText.SETTING, _saved)
	MenuText.apply(int(_saved))


func _sizes() -> Array[int]:
	var entry: Dictionary = SettingsSchema.ENTRIES[MenuText.SETTING]
	return [int(entry["min"]), int(entry["default"]), int(entry["max"])] as Array[int]


func _place(control: Control, window: Vector2) -> void:
	control.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
	control.size = window
	control.position = Vector2.ZERO  # 4.8 grows a center-growing control both ways when sized


func _front_end(window: Vector2) -> FrontEnd:
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	front.quit_game = func() -> void: pass
	add_child_autofree(front)
	_place(front, window)
	await wait_process_frames(2)
	return front


func _settle() -> void:
	await wait_process_frames(4)


# --- What is wrong with a page as it is laid out ----------------------------------------------------------------------


func _check(frame: MenuFrame, what: String) -> void:
	await _settle()
	var window := Rect2(frame.global_position, frame.size).grow_individual(-48.0, -40.0, -48.0, -40.0).grow(0.5)  # less the margins
	var boxes: Array[Control] = []
	for path: String in ["%OptionsPanel", "%PadPanel", "%RightPanel"]:
		var box := frame.get_node(path) as Control
		if box.is_visible_in_tree():
			boxes.append(box)
	for i: int in boxes.size():
		_expect(window.encloses(boxes[i].get_global_rect()), what, "%s leaves the window: %s%s" % [boxes[i].name, boxes[i].get_global_rect(), _widest(boxes[i])])
		for j: int in range(i + 1, boxes.size()):
			_expect(not boxes[i].get_global_rect().intersects(boxes[j].get_global_rect()), what, "%s and %s overlap" % [boxes[i].name, boxes[j].name])
		_check_texts(boxes[i], boxes[i], what)
	_check_scrolls(frame, what)
	_check_sizes(frame, what)
	var pad: PadDiagram = frame.pad_diagram()
	if pad.is_visible_in_tree():
		_expect(pad.legend_fits(), what, "the pad diagram's legend is cut")


# What makes `box` as wide as it is: the way down to the control that asks for the most.
func _widest(box: Control) -> String:
	var out: String = ""
	var at: Control = box
	while at != null:
		out += " > %s %d" % [at.get_class() if at.get(&"text") == null else String(at.get(&"text")).left(30), at.get_combined_minimum_size().x]
		var next: Control = null
		for child: Node in at.get_children():
			if child is Control and (child as Control).visible and (next == null or (child as Control).get_combined_minimum_size().x > next.get_combined_minimum_size().x):
				next = child
		at = next
	return out


# No text under `root`, shown or not, has a size of its own: the setting's, or one of the headings' and captions' that go with it.
func _check_sizes(root: Node, what: String) -> void:
	var common: Array = [MenuText.body_px()] + MenuText.STEPS.values().map(func(step: int) -> int: return MenuText.body_px() + step)
	for node: Node in root.find_children("*", "Control", true, false):
		var control := node as Control
		if not (control is Label or control is Button or control is LineEdit):
			continue
		var px: int = control.get_theme_font_size(&"font_size")
		_expect(common.has(px) and not control.has_theme_font_size_override(&"font_size"), what, "\"%s\" is %d px" % [String(control.get(&"text")).left(40), px])
		_expect(control is Label or px == MenuText.body_px(), what, "the button \"%s\" is not the common size" % String(control.get(&"text")).left(40))
		if control is Button and (control as Button).icon != null and not control is OptionButton:
			_expect(control.get_theme_constant(&"icon_max_width") == px, what, "the mark of \"%s\" is not as tall as the text" % String(control.get(&"text")).left(40))


# Every text control inside `at` is as large as its text and lies inside `box` from side to side.
func _check_texts(at: Node, box: Control, what: String) -> void:
	for child: Node in at.get_children():
		var control := child as Control
		if control == null or not control.is_visible_in_tree():
			continue
		if (control is Label or control is Button or control is LineEdit) and not String(control.get(&"text")).is_empty():
			var rect: Rect2 = control.get_global_rect()
			var said: String = "\"%s\"" % String(control.get(&"text")).left(40)
			var least: Vector2 = control.get_combined_minimum_size()
			_expect(rect.size.x >= least.x - 0.5 and rect.size.y >= least.y - 0.5, what, "%s is smaller than its text" % said)
			_expect(rect.position.x >= box.global_position.x and rect.end.x <= box.global_position.x + box.size.x, what, "%s leaves its box" % said)
			if control is Label and (control as Label).autowrap_mode != TextServer.AUTOWRAP_OFF:
				_expect(rect.size.x >= 100.0, what, "%s has no width to wrap in" % said)
		_check_texts(control, box, what)


# The right panel shows all of its text in the size that was set, or scrolls it under what stands still, with a bar and a line that
# says how; the options may scroll, with the focused one in full view.
func _check_scrolls(frame: MenuFrame, what: String) -> void:
	var panel: ObjectivesPanel = frame.objectives_panel()
	if panel.is_visible_in_tree():
		var area: Rect2 = panel.scroll_container().get_global_rect()
		var box: Rect2 = (panel.get_parent() as Control).get_global_rect()
		var longer: bool = panel.content_height() > area.size.y + 1.0
		_expect(longer == panel.can_scroll(), what, "%d px of text in %d px, scrolls: %s" % [panel.content_height(), area.size.y, panel.can_scroll()])
		_expect(panel.can_scroll() == panel.hint().visible and panel.can_scroll() == panel.bar().visible, what, "the bar and the hint show with it")
		for part: Control in [panel.pinned(), panel.scroll_container(), panel.hint(), panel.bar()] as Array[Control]:
			if part.is_visible_in_tree():
				_expect(box.encloses(part.get_global_rect()), what, "%s leaves the right box: %s in %s" % [part, part.get_global_rect(), box])
		if longer:
			_scrolled += 1
			_expect(area.size.y >= LEAST_LINES * _line_height(panel), what, "only %d px of the text show" % area.size.y)
		for label: Node in panel.scroll_container().find_children("*", "Label", true, false):
			var variation: StringName = (label as Label).theme_type_variation
			_expect((label as Label).get_theme_font_size(&"font_size") == MenuText.body_px() + int(MenuText.STEPS.get(variation, 0)), what,
					"\"%s\" is %d px" % [(label as Label).text.left(30), (label as Label).get_theme_font_size(&"font_size")])
	_check_list_bar(frame, what)
	var scroll := frame.get_node("%Scroll") as Control
	var focused: Control = frame.current_page().focused_option()
	if focused != null and scroll.is_ancestor_of(focused):
		_expect(scroll.get_global_rect().grow(1.0).encloses(focused.get_global_rect()), what, "the focused option is cut")


# A list longer than its box has a bar wide enough to see, a shorter one has none; so has a page's own text.
func _check_list_bar(frame: MenuFrame, what: String) -> void:
	var areas: Array[ScrollContainer] = [frame.get_node("%Scroll") as ScrollContainer]
	if frame.current_page().text_area() != null:
		areas.append(frame.current_page().text_area())
	for area: ScrollContainer in areas:
		var inside: float = 0.0
		for child: Node in area.get_children():
			if child is Control and (child as Control).visible:
				inside = maxf(inside, (child as Control).get_combined_minimum_size().y)
		var longer: bool = inside > area.size.y + 0.5
		var bar: VScrollBar = area.get_v_scroll_bar()
		_expect(longer == bar.is_visible_in_tree(), what, "%d px of rows in %d px, a bar: %s" % [inside, area.size.y, bar.is_visible_in_tree()])
		if longer:
			_bars += 1
			_expect(bar.size.x + bar.get_theme_stylebox(&"grabber").expand_margin_left >= 8.0, what, "a bar %s wide" % bar.size.x)


func _line_height(panel: ObjectivesPanel) -> float:
	return panel.get_theme_font(&"font", &"Label").get_height(panel.get_theme_font_size(&"font_size", &"Label"))


func _expect(holds: bool, what: String, problem: String) -> void:
	if not holds:
		_problems.append("%s: %s" % [what, problem])


func _report() -> void:
	assert_eq("\n".join(_problems), "", "every page shows all of its text")


# --- The pages --------------------------------------------------------------------------------------------------------


func _walk_front_end(window: Vector2) -> void:
	game.career.win(&"civilian_escort", PackedStringArray(["escort", "home"]))
	game.checkpoints = {"civilian_escort": [{"checkpoint": {"step": "breather_one", "label": "the end of the first wave"}},
			{"checkpoint": {"step": "breather_two", "label": "the end of the second wave"}}]}
	var front: FrontEnd = await _front_end(window)
	var frame: MenuFrame = front.frame()
	for px: int in _sizes():
		Settings.set_value(MenuText.SETTING, px)
		var at: String = "%d px in %dx%d, " % [px, window.x, window.y]
		await _check(frame, at + "main menu")
		_check_sizes(front, at + "main menu")
		var notice := front.find_child("JoypadNotice", true, false) as Label
		if notice != null and notice.is_visible_in_tree():
			_expect(Rect2(Vector2.ZERO, window).encloses(notice.get_global_rect()), at + "main menu", "the gamepad notice leaves the window")
			_expect(not notice.get_global_rect().intersects((frame.get_node("%OptionsPanel") as Control).get_global_rect()), at + "main menu", "the gamepad notice crosses the list")
		for id: StringName in [&"new_game", &"test_scenarios"]:
			front._on_main_chosen(id)
			var list: ChoiceListScreen = frame.current_page() as ChoiceListScreen
			for option: StringName in list.option_ids():
				if not list.button_of(option).disabled:
					list.button_of(option).grab_focus()
					await _check(frame, "%s%s on %s" % [at, id, option])
			if list is NewGameSelect:
				front._on_mission_chosen(list as NewGameSelect, &"civilian_escort")
				var start: ChoiceListScreen = frame.current_page() as MissionStartSelect
				for option: StringName in start.option_ids():
					start.button_of(option).grab_focus()
					await _check(frame, "%smission page on %s" % [at, option])
				frame.go_back()
			frame.go_back()
		front.open_fleet_sandbox()
		await _check(frame, at + "fleet sandbox")
		frame.go_back()
		var free: FreeFlightSelect = front.open_free_flight()
		await _check(frame, at + "free flight")
		var ships: ShipListScreen = free.open_ship_list()
		for ship: StringName in SHIPS:
			ships.button_of(ship).grab_focus()
			await _check(frame, "%sship list on %s" % [at, ship])
		frame.go_back()
		frame.go_back()
		front._on_main_chosen(&"settings")
		await _check(frame, at + "settings")
		for group: Dictionary in SettingsSchema.GROUPS:
			frame.push_screen(MenuScreens.settings_screen(group["id"]))
			await _check(frame, "%ssettings %s" % [at, group["id"]])
			frame.go_back()
		for device: StringName in [ControlsModel.PAD, ControlsModel.KEYS]:
			var page := MenuScreens.mapping(device) as ControlsScreen
			frame.push_screen(page)
			await _check(frame, "%s%s mapping" % [at, device])
			for view: Callable in [page._ask.bind("pad:button:0", [InputAdapter.FIRE] as Array[StringName]), page._open_profiles, page._open_save_as,
					page._ask_reset, page._ask_leave]:
				page._show_list()
				view.call()
				var over := frame.current_page() as ProfileNameScreen
				if over != null:
					over._show_problem(ControlsModel.name_problem("bad/name", [] as Array[Dictionary]))
				await _check(frame, "%s%s mapping, %s" % [at, device, view.get_method()])
				if frame.current_page() != page:
					frame.go_back()
			page._show_list()
			frame.go_back()
		frame.go_back()


func test_the_front_ends_pages_show_all_their_text_in_a_small_window() -> void:
	await _walk_front_end(WINDOWS[0])
	assert_gt(_scrolled, 0, "some of them scroll")
	assert_gt(_bars, 0, "and some lists are longer than their box")
	_report()


func test_the_front_ends_pages_show_all_their_text_in_full_hd() -> void:
	await _walk_front_end(WINDOWS[1])
	_report()


func test_the_pause_menu_and_the_debrief_show_all_their_text() -> void:
	var pause: PauseMenu = PauseScene.instantiate() as PauseMenu
	pause.game = game
	add_child_autofree(pause)
	var debrief: DebriefScreen = DebriefScene.instantiate() as DebriefScreen
	debrief.game = game
	debrief.result = {"success": false, "reason": "objective failed: freighter", "scenario_id": &"civilian_escort", "title": "Civilian escort",
			"objectives": [{"id": &"freighter", "text": "Escort the freighter to the jump gate", "primary": true, "state": &"failed"},
				{"id": &"wing", "text": "Bring every wingman home", "primary": false, "state": &"active"}],
			"time_s": 512.0, "kills": 4, "assists": 2, "wing_losses": 1, "shots_fired": 812, "shots_hit": 203,
			"checkpoint": {"label": "the raid's start"}}
	add_child_autofree(debrief)
	for window: Vector2 in WINDOWS:
		_place(pause.frame(), window)
		_place(debrief, window)
		for px: int in _sizes():
			Settings.set_value(MenuText.SETTING, px)
			var at: String = "%d px in %dx%d, " % [px, window.x, window.y]
			await _check(debrief.get_node("%Frame") as MenuFrame, at + "debrief")
			game.flow.request = {"kind": &"free_flight", "scenario_id": &"free_flight", "encounters": true}
			pause.objectives_source = Callable()
			pause.ship_source = func() -> StringName: return &"starfury_aurora"
			pause.open()
			await _check(pause.frame(), at + "pause in free flight")
			pause.open_ship_change(&"drakh_carrier")
			await _check(pause.frame(), at + "change ship")
			pause.close()
			game.flow.request = {"kind": &"mission", "scenario_id": &"civilian_escort", "encounters": false}
			pause.ship_source = Callable()
			pause.objectives_source = func() -> Array[Dictionary]: return OBJECTIVES
			pause.open()
			await _check(pause.frame(), at + "pause in a mission")
			pause._on_chosen(&"quit_game")
			await _check(pause.frame(), at + "quit to desktop")
			pause.close()
	_report()


func test_every_ships_text_fits_or_scrolls_in_the_size_that_was_set() -> void:
	Settings.set_value(MenuText.SETTING, 24)
	for window: Vector2 in WINDOWS:
		var frame: MenuFrame = (load("res://src/frontend/menu_frame.tscn") as PackedScene).instantiate() as MenuFrame
		add_child_autofree(frame)
		_place(frame, window)
		var page := FreeFlightSelect.new()
		page.setup_free_flight()
		frame.set_root(page)
		var list: ShipListScreen = page.open_ship_list()
		_scrolled = 0
		for ship: StringName in list.model.ships():
			list.button_of(ship).grab_focus()
			await wait_process_frames(3)
			_check_scrolls(frame, "%s in %s" % [ship, window])
		gut.p("%d of %d ships' texts scroll in %s" % [_scrolled, list.model.ships().size(), window])
		if window == WINDOWS[1]:
			assert_eq(_scrolled, 0, "none in full HD")
	_report()


# --- The setting ------------------------------------------------------------------------------------------------------


func test_the_size_changes_live_and_every_variation_keeps_its_step() -> void:
	var frame: MenuFrame = (load("res://src/frontend/menu_frame.tscn") as PackedScene).instantiate() as MenuFrame
	add_child_autofree(frame)
	var label := Label.new()
	frame.add_child(label)
	var title := frame.get_node("%Title") as Label
	for px: int in _sizes():
		Settings.set_value(MenuText.SETTING, px)
		await wait_process_frames(1)
		assert_eq(label.get_theme_font_size(&"font_size"), px, "a menu's body text")
		assert_eq(title.get_theme_font_size(&"font_size"), px + MenuText.STEPS[&"Title"], "its title")


func test_a_page_that_is_open_follows_the_setting_at_once() -> void:
	var front: FrontEnd = await _front_end(WINDOWS[0])
	var frame: MenuFrame = front.frame()
	var pages: Dictionary[String, Callable] = {
		"controller": func() -> MenuScreen: return MenuScreens.mapping(ControlsModel.PAD),
		"keyboard": func() -> MenuScreen: return MenuScreens.mapping(ControlsModel.KEYS),
		"video": func() -> MenuScreen: return MenuScreens.settings_screen(&"video"),
		"debrief": func() -> MenuScreen:
			var page := DebriefPage.new()
			page.setup_debrief(DebriefModel.from_result({"success": true, "title": "A mission", "shots_fired": 4, "shots_hit": 1}))
			return page,
	}
	for name: String in pages:
		Settings.set_value(MenuText.SETTING, 24)
		frame.push_screen(pages[name].call())
		await _settle()
		var before: Vector2 = (frame.get_node("%Host") as Control).get_combined_minimum_size()
		for px: int in _sizes():
			Settings.set_value(MenuText.SETTING, px)
			await _check(frame, "%s, open as the size becomes %d" % [name, px])
		Settings.set_value(MenuText.SETTING, 24)
		await _settle()
		assert_eq((frame.get_node("%Host") as Control).get_combined_minimum_size(), before, "%s is as it was" % name)
		frame.go_back()
	_report()


func test_the_loading_screen_follows_the_setting() -> void:
	var loading: Control = LoadingScene.instantiate() as Control
	loading.set(&"game", game)
	add_child_autofree(loading)
	loading.set_process(false)
	for px: int in _sizes():
		Settings.set_value(MenuText.SETTING, px)
		await wait_process_frames(1)
		_check_sizes(loading, "loading at %d px" % px)
	_report()


func test_no_caption_is_much_smaller_than_the_text() -> void:
	for variation: StringName in MenuText.STEPS:
		assert_gte(MenuText.STEPS[variation], -4, String(variation))
	assert_eq(PadDiagram.legend_px(), MenuText.body_px() - 4)


func test_the_setting_goes_to_36() -> void:
	assert_eq(_sizes(), [18, 24, 36] as Array[int])


func test_the_default_is_two_points_over_the_old_sizes() -> void:
	assert_eq(int(SettingsSchema.ENTRIES[MenuText.SETTING]["default"]), 24)
	assert_eq(int(SettingsSchema.ENTRIES[MenuText.SETTING]["default"]) + MenuText.STEPS[&"Title"], 36)


func test_the_hud_keeps_its_size() -> void:
	var toast := JoypadToast.new()
	add_child_autofree(toast)
	Settings.set_value(MenuText.SETTING, 36)
	assert_eq(toast._label.get_theme_font_size(&"font_size"), JoypadToast.TEXT_PX)
