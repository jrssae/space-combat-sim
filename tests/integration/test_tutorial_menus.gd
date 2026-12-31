extends TutorialSteps
## The tutorial and the menus: what is picked under OBJECTIVES is marked as the objective, the same ship picked under ALLIES as an ally;
## every step that asks for a menu entry names each level on the way, and the way is there to be taken at that step, on the pad and on the
## keyboard; and Babylon 5's defense grid is off until the pilot switches it on in his lesson, only in this mission.

const STEP_OF: Dictionary = {&"target_menu": &"x_button", &"pick_objective": &"objective_menu", &"pick_ally": &"objective_menu",
		&"wing_form": &"wing_orders", &"wing_attack": &"wing_orders", &"wing_cover": &"wing_orders", &"target_station": &"station_orders",
		&"grid_on": &"station_orders", &"target_gate": &"jumpgate"}


func _hud_input() -> HudInput:
	var hud: Hud = main.services.hud
	var input: HudInput = hud.input_provider.call() as HudInput
	if hud.extra_input.is_valid():
		hud.extra_input.call(input)
	hud.final_input.call(input)
	return input


# Takes the way `levels` through the menu a check's label starts with, as a pilot who reads it does. An objective's slice has its words
# first and what it leads to on the line below.
func _walk(levels: PackedStringArray, comms: bool) -> void:
	assert_eq(main.services.comms.open() if comms else main.target_menu.open(), "", "the menu opens for %s" % [levels])
	for level: String in levels:
		if not comms and level != levels[0] and levels[0] == "OBJECTIVES":
			level = str(main.target_menu._slots().find_custom(func(slot: Dictionary) -> bool:
				return slot.has("source") and str(slot["source"]["label"]).to_upper() == level))
		var done: ConsoleResult = run("%s pick \"%s\"" % ["commsmenu" if comms else "targetmenu", level])
		assert_true(done.ok, "%s of %s: %s" % [level, levels, done.text()])
	main.services.comms.close()
	main.target_menu.close()
	await _ticks(3)


func _grid() -> bool:
	return main.services.station_commands.grid_on()


func test_an_objective_pick_is_marked_as_one_and_an_ally_pick_is_not() -> void:
	await _fly()
	await goto(&"objective_menu")
	await _await_check(&"pick_objective", 3000)
	await _walk(PackedStringArray(["OBJECTIVES", "INSTRUCTOR"]), false)
	assert_eq(main.ship.targeting.selected_name(), "INSTRUCTOR")
	assert_true(_hud_input().target_objective, "the friend is the objective here")
	assert_true(_check_open(&"pick_ally") or api().checks.current == null)
	await _await_check(&"pick_ally", 1200)
	await _ticks(60)
	assert_true(_check_open(&"pick_ally"), "the pick as the objective does not pass for the other")
	await _walk(PackedStringArray(["ALLIES", "INSTRUCTOR"]), false)
	assert_eq(main.ship.targeting.selected_name(), "INSTRUCTOR", "the same ship")
	assert_false(_hud_input().target_objective, "a friend, no more")
	await wait_for("the end of the lesson", func() -> bool: return _said(&"instructor_objectives_done"), 600)


func test_during_the_course_the_objectives_are_the_next_buoy() -> void:
	await _fly()
	await goto(&"course")
	await wait_for("the course", func() -> bool: return api().waypoint_name == "NAV 1", 1200)
	for i: int in 3:
		var rows: Array = main.services.objectives.targets().map(func(row: Dictionary) -> String: return row["label"])
		assert_eq(rows, [Script_.COURSE[i]], "the next buoy, never the instructor")
		_put_player(Script_.COURSE_AT[i] + Vector3(0.0, 120.0, 0.0))
		await _ticks(3)


func test_every_menu_entry_an_instruction_names_is_there_at_its_step() -> void:
	var book: ControlCheckBook = ControlCheckBook.load_file()["book"]
	var lines: DialogBook = DialogBook.load_file("res://data/dialog/tutorial.json")["book"]
	var asked: Array = Array(book.ids()).filter(func(id: StringName) -> bool: return MenuPath.has_any(book.make(id).label))
	asked.sort()
	var known: Array = STEP_OF.keys()
	known.sort()
	assert_eq(asked, known, "each check that names an entry is walked here")
	await _fly()
	for id: StringName in STEP_OF:
		if api().step_name() != STEP_OF[id]:
			await goto(STEP_OF[id])
		await _await_check(id, 3600)
		var check: ControlCheck = api().checks.current
		var said: String = lines.line(check.hint_line).text
		assert_eq(MenuPath.named(said), MenuPath.named(check.label), "%s: the voice and the title name the same entry" % id)
		var entry: Dictionary = MenuPath.named(check.label)[0]
		var comms: bool = entry["kind"] in [MenuPath.ORDER, MenuPath.COMMAND]
		if id == &"wing_attack":
			assert_true(main.ship.targeting.select_by_name("DRONE 4"))
		var levels: PackedStringArray = main.services.menu_path(entry["kind"], entry["name"])
		assert_gt(levels.size(), 0 if comms else 1, "%s: the section and the entry" % id)
		assert_string_contains(main.mission.hint.label, " > ".join(levels), "the title has the whole way")
		for keys: bool in [true, false]:
			_use(keys)
			await _ticks(2)
			assert_string_contains(ControlText.resolve(MenuPath.resolve(said, MenuPath.SAID, main.services.menu_path),
					InputSource.Device.KEYS if keys else InputSource.Device.PAD), ", then ".join(levels))
		await _walk(levels, comms)
		assert_false(_check_open(id), "%s: passed by the way it names" % id)
		if id == &"wing_attack":
			main.mission.stage.release("DRONE 4")
	assert_true(main.services.menu_path(MenuPath.TARGET, Script_.GATE).has("NAVIGATION"))


func test_controls_offer_of_the_docking_bay_names_the_way_to_it_in_the_raid() -> void:
	await _fly()
	await goto(&"raid")
	await _ticks(5)
	var entry: Dictionary = MenuPath.named(api().dialog_book.line(&"control_dock_offer").text)[0]
	var levels: PackedStringArray = main.services.menu_path(entry["kind"], entry["name"])
	assert_gt(levels.size(), 1, "the bay is in the menu: %s" % [levels])
	await _walk(levels, false)
	assert_eq(main.ship.targeting.selected_name(), Station.DOCKING_BAY_NAME)


# --- the station's grid -----------------------------------------------------------------------------------------------------


func test_the_grid_is_off_until_the_pilot_switches_it_on() -> void:
	await _fly()
	await _ticks(3)
	assert_false(_grid(), "off from the launch")
	await goto(&"station_orders")
	assert_false(_grid(), "and still off after the skipped lessons before")
	await _await_check(&"target_station", 1800)
	await _walk(main.services.menu_path(MenuPath.TARGET, Script_.STATION), false)
	await _await_check(&"grid_on", 900)
	assert_false(_grid())
	await _walk(main.services.menu_path(MenuPath.COMMAND, "grid"), true)
	assert_true(_grid(), "by the game's own command")
	await wait_for("the lesson's end", func() -> bool: return _said(&"instructor_station_done"), 900)


func test_a_skipped_lesson_and_the_raid_leave_the_grid_on() -> void:
	await _fly()
	await goto(&"tour")
	assert_true(_grid(), "skipped: on for the tour, which shows it")
	main.services.station_commands.set_grid(false)
	await goto(&"raid")
	await _ticks(3)
	assert_true(_grid(), "the raid finds it on whatever the pilot did")


func test_a_restart_from_a_checkpoint_has_the_grid_as_its_step_needs_it() -> void:
	await _fly()
	await goto(&"wing_orders")
	await _ticks(3)
	var before: Dictionary = checkpoint_on_disk()
	await goto(&"station_orders")
	await _ticks(3)
	var at: Dictionary = checkpoint_on_disk()
	await goto(&"raid")
	await _ticks(3)
	var raid: Dictionary = checkpoint_on_disk()
	for case: Array in [[before, false], [at, false], [raid, true]]:
		await refly(case[0])
		assert_eq(_grid(), case[1], "from %s" % case[0]["step"])


func test_free_flight_starts_with_the_grid_on() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	holder.add_child(main)
	await _ticks(5)
	assert_true(_grid())
