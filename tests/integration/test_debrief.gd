extends TestSteps
## The debrief (architecture §18, D56, AC9; M5-T09). Part one drives the screen alone with a recording stand-in for `Game`, the
## way a pad drives it (injected `ui_*` events). Part two plays the test mission in the real main scene under the real `Game`
## autoload (its scene parent pointed at a node of the test): it ends by `mission skip` and by the player's death, the debrief
## replaces Main after a short beat and shows the right content, and its choices leave it with nothing left behind.

const DebriefScene: PackedScene = preload("res://src/frontend/debrief_screen.tscn")
const MISSION_PATH: String = "res://tests/fixtures/missions/test_mission.json"
const RECORDING_MAIN: String = "res://tests/fixtures/recording_main.tscn"
## The beat before the debrief, shortened so the tests do not wait three seconds each.
const BEAT_S: float = 0.25

var game: RecordingGame
var holder: Node
var main: Main
var source: FakeInputSource
var _saved: Dictionary = {}


func before_each() -> void:
	get_tree().paused = false
	game = RecordingGame.new()
	autofree(game)
	source = FakeInputSource.new()
	_saved = {"flow": Game.flow, "parent": Game.scene_parent, "main_path": Game.main_scene_path}
	Game.flow = GameFlow.new()
	holder = Node.new()
	add_child_autofree(holder)
	Game.scene_parent = holder
	Game.main_scene_path = RECORDING_MAIN


func after_each() -> void:
	get_tree().paused = false
	Game.flow = _saved["flow"]
	Game.scene_parent = _saved["parent"]
	Game.main_scene_path = _saved["main_path"]


# --- Helpers ---------------------------------------------------------------------------------------------------------


func _result(overrides: Dictionary = {}) -> Dictionary:
	var result: Dictionary = {
		"success": true, "reason": "every primary objective done", "scenario_id": &"test_mission", "title": "Test Mission",
		"objectives": [
			{"id": &"reach", "text": "Fly to NAV ALPHA", "primary": true, "state": &"done"},
			{"id": &"protect", "text": "Keep NAV ALPHA in one piece", "primary": false, "state": &"failed"},
		] as Array[Dictionary],
		"time_s": 95.0, "kills": 2, "assists": 1, "wing_losses": 1, "shots_fired": 40, "shots_hit": 10,
	}
	result.merge(overrides, true)
	return result


# A screen on its own, with `game` the recording stand-in. The input guard is off unless a test wants it.
func _screen(result: Dictionary, guard_s: float = 0.0) -> DebriefScreen:
	var screen: DebriefScreen = DebriefScene.instantiate() as DebriefScreen
	screen.game = game
	screen.result = result
	screen.input_guard_s = guard_s
	add_child_autofree(screen)
	await wait_process_frames(2)
	return screen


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


func _focused_text(screen: DebriefScreen) -> String:
	var focused: Control = screen.frame().current_page().focused_option()
	return (focused as Button).text if focused is Button else ""


func _beat_ticks() -> int:
	return ceili(BEAT_S * Engine.physics_ticks_per_second) + 8


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


# The test mission in the real Main, started the way the flow starts a run (a mission request, then space).
func _fly_mission(seed_value: int = 7, pools: bool = false) -> void:
	Game.flow.enter_directly(GameFlow.make_request(&"mission", &"test_mission", false, seed_value))
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = source
	main.scenario_path = MISSION_PATH
	main.scenario_seed = seed_value
	if pools:
		main.ally_pool_size = 3
	holder.add_child(main)
	await _ticks(2)
	main.mission.debrief_delay_s = BEAT_S


# Skips to the last step and through it: the mission ends in success.
func _win() -> void:
	if main.mission.api.step_name() != &"report":
		assert_true(_run("mission goto report").ok)
	assert_true(_run("mission skip").ok)


func _screen_in_holder() -> DebriefScreen:
	return holder.get_child(0) as DebriefScreen if holder.get_child_count() == 1 else null


func _page(screen: DebriefScreen) -> DebriefPage:
	return screen.frame().current_page() as DebriefPage


## The page's texts: a table's two cells joined ("Kills: 2"), and an objective's with its state ("Done: Fly to NAV ALPHA").
func _shown_lines(screen: DebriefScreen) -> PackedStringArray:
	var out := PackedStringArray()
	for node: Node in _page(screen).find_children("*", "Label", true, false):
		var label := node as Label
		var row: Node = label.get_parent().get_parent()
		if label.get_parent() is GridContainer:
			if label.get_index() % 2 == 1:
				out.append("%s: %s" % [(label.get_parent().get_child(label.get_index() - 1) as Label).text, label.text])
		elif row is HBoxContainer and row.get_child(0) is StateMark:
			if label.get_index() == 1:
				out.append("%s: %s" % [label.text, (label.get_parent().get_child(0) as Label).text])
		else:
			out.append(label.text)
	return out


# --- The screen (pad-first) --------------------------------------------------------------------------------------------


func test_a_won_mission_leads_on_to_the_mission_list() -> void:
	var screen: DebriefScreen = await _screen(_result())
	var page: DebriefPage = _page(screen)
	assert_eq(page.title, "MISSION COMPLETE")
	assert_eq(page.option_ids(), [&"mission_list", &"retry", &"front_end"] as Array[StringName])
	assert_eq(_focused_text(screen), "Mission list", "the pad's A works without pointing first")
	await _pad(&"ui_accept")
	assert_eq([game.menus_shown, game.menu_page, game.menu_focus], [1, &"new_game", &"test_mission"], "on the mission just flown")
	assert_eq(game.retries, 0)


func test_a_lost_mission_offers_another_try_first() -> void:
	var screen: DebriefScreen = await _screen(_result({"success": false, "reason": "player destroyed"}))
	assert_eq(_page(screen).title, "MISSION FAILED")
	assert_has(_shown_lines(screen), "Your ship was destroyed")
	assert_eq(_page(screen).option_ids(), [&"retry", &"mission_list"] as Array[StringName])
	assert_eq(_focused_text(screen), "Restart mission")
	await _pad(&"ui_accept")
	assert_eq([game.retries, game.checkpoint_retries, game.menus_shown], [1, 0, 0])


func test_a_checkpoint_is_the_first_choice_after_a_loss() -> void:
	var screen: DebriefScreen = await _screen(_result({"success": false, "checkpoint": {"step": &"raid", "label": "the raid's start"}}))
	assert_eq(_focused_text(screen), "Restart from the raid's start")
	await _pad(&"ui_accept")
	assert_eq(game.checkpoint_retries, 1)


func test_the_page_has_every_part_of_the_debrief() -> void:
	var screen: DebriefScreen = await _screen(_result({"debrief_lines": PackedStringArray(["Buoy course: par"])}))
	var lines: PackedStringArray = _shown_lines(screen)
	for expected: String in ["Test Mission", "Every main objective done", "Done: Fly to NAV ALPHA",
			"Failed, optional: Keep NAV ALPHA in one piece", "Buoy course: par", "Time: 1:35", "Kills: 2", "Assists: 1", "Wing losses: 1",
			"Accuracy: 25%", "10 of 40 shots hit"]:
		assert_has(lines, expected)


func test_every_objective_has_a_mark_of_its_state() -> void:
	var objectives: Array[Dictionary] = []
	for state: StringName in DebriefModel.STATE_TEXTS:
		objectives.append({"id": state, "text": "An objective", "primary": true, "state": state})
	var screen: DebriefScreen = await _screen(_result({"objectives": objectives}))
	var states: Array = _page(screen).find_children("*", "StateMark", true, false).map(func(mark: StateMark) -> StringName: return mark.state)
	assert_eq(states, [&"done", &"failed", &"active", &"hidden"])


# The debrief in a window of 1920x1080 or `window`.
func _box_in(screen: DebriefScreen, window: Vector2) -> Rect2:
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.size = window
	screen.position = Vector2.ZERO
	await wait_process_frames(4)
	return (screen.frame().get_node(^"%OptionsPanel") as Control).get_global_rect()


func test_the_page_is_one_box_in_the_middle_as_tall_as_its_content() -> void:
	var screen: DebriefScreen = await _screen(_result())
	var box: Rect2 = await _box_in(screen, Vector2(1920.0, 1080.0))
	assert_almost_eq(box.size.x, MenuText.scaled(MenuFrame.FULL_PAGE_WIDTH), 1.0)
	assert_almost_eq(box.get_center(), Vector2(960.0, 540.0), Vector2(1.0, 1.0))
	assert_between(box.size.y, 300.0, 800.0, "no empty half")
	assert_false(_page(screen).text_area().can_scroll())
	var low: Rect2 = await _box_in(screen, Vector2(1280.0, 420.0))
	assert_true(_page(screen).text_area().can_scroll(), "a low window scrolls its middle")
	assert_true(Rect2(0.0, 0.0, 1280.0, 420.0).encloses(low))
	assert_true(low.encloses(_page(screen).button_of(&"retry").get_global_rect()), "over the choices")
	assert_eq((await _box_in(screen, Vector2(1920.0, 1080.0))).size, box.size, "and goes back")
	assert_false(screen.frame().pad_diagram().is_visible_in_tree(), "no pad diagram")
	assert_false(screen.frame().objectives_panel().is_visible_in_tree(), "and no right panel")


func test_the_verdict_is_a_banner_over_the_whole_width_that_always_fits() -> void:
	var saved: Variant = Settings.get_value(MenuText.SETTING)
	for won: bool in [true, false]:
		var screen: DebriefScreen = await _screen(_result({"success": won}))
		var banner: VerdictBanner = _page(screen).banner()
		assert_eq(banner.text, "MISSION COMPLETE" if won else "MISSION FAILED")
		assert_eq([banner.color.g > banner.color.r, banner.band.g > banner.band.r], [won, won], "green or red")
		assert_false((screen.frame().get_node(^"%Title") as Label).is_visible_in_tree(), "said once")
		for px: int in [24, 36]:
			Settings.set_value(MenuText.SETTING, px)
			for window: Vector2 in [Vector2(1920.0, 1080.0), Vector2(1280.0, 720.0), Vector2(640.0, 720.0)]:
				var box: Rect2 = await _box_in(screen, window)
				var what: String = "%s, %d px in %s" % [banner.text, px, window]
				assert_almost_eq(banner.size.x, _page(screen).size.x, 0.5, what)
				assert_true(Rect2(Vector2.ZERO, banner.size).encloses(banner.text_rect()), "%s: all of its words" % what)
				assert_lt(banner.global_position.y - box.position.y, 40.0, "%s: at the top" % what)
				if window.x > 1000.0:
					assert_gt(banner.text_px(), 2 * (MenuText.body_px() + MenuText.STEPS[&"Title"]) - 1, "%s: larger than any title" % what)
					assert_true(box.encloses(_page(screen).button_of(_page(screen).option_ids()[-1]).get_global_rect()), "%s: the choices show" % what)
		screen.queue_free()
	Settings.set_value(MenuText.SETTING, saved)


func test_the_results_numbers_end_level_with_the_shots_under_them() -> void:
	var screen: DebriefScreen = await _screen(_result({"shots_fired": 1240, "shots_hit": 310}))
	await _box_in(screen, Vector2(1920.0, 1080.0))
	var shots: Label = null
	var values: Array[Label] = []
	for node: Node in _page(screen).find_children("*", "Label", true, false):
		if (node as Label).text == "310 of 1240 shots hit":
			shots = node
		elif node.get_parent() is GridContainer and node.get_index() % 2 == 1:
			values.append(node)
	assert_gt(values.size(), 3)
	for value: Label in values:
		assert_eq(value.horizontal_alignment, HORIZONTAL_ALIGNMENT_RIGHT)
		assert_almost_eq(value.get_global_rect().end.x, shots.get_global_rect().end.x, 1.0, value.text)


func test_the_hint_names_the_device_in_hand_as_it_changes() -> void:
	DeviceInUse.note(InputEventKey.new())
	var screen: DebriefScreen = await _screen(_result())
	await _box_in(screen, Vector2(1280.0, 420.0))
	assert_true(_page(screen)._hint.is_visible_in_tree(), "the middle scrolls")
	assert_string_contains(_page(screen)._hint.text, "More: Mouse wheel or Page Up")
	var press := InputEventJoypadButton.new()
	press.button_index = JOY_BUTTON_MISC1
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	assert_string_contains(_page(screen)._hint.text, "R stick up/down", "with the event, not a frame later")
	await _box_in(screen, Vector2(1920.0, 1080.0))
	assert_false(_page(screen)._hint.visible, "and goes where nothing scrolls")
	DeviceInUse.forget()


func test_left_right_up_and_down_walk_the_row_of_choices() -> void:
	var screen: DebriefScreen = await _screen(_result())
	var before: PackedStringArray = _shown_lines(screen)
	for step: Array in [[&"ui_right", "Play again"], [&"ui_down", "Main menu"], [&"ui_right", "Mission list"], [&"ui_left", "Main menu"],
			[&"ui_up", "Play again"]]:
		await _pad(step[0])
		assert_eq(_focused_text(screen), step[1], step[0])
	assert_eq(_shown_lines(screen), before, "the debrief does not change with the focus")


func test_main_menu_goes_to_the_main_menu() -> void:
	await _screen(_result())
	await _pad(&"ui_left")
	await _pad(&"ui_accept")
	assert_eq([game.menus_shown, game.menu_page], [1, &""])


func test_a_long_debrief_scrolls_and_keeps_its_choices_in_place() -> void:
	var many: Array[Dictionary] = []
	for i: int in 40:
		many.append({"id": StringName("o%d" % i), "text": "Objective number %d" % i, "primary": true, "state": &"done"})
	var screen: DebriefScreen = await _screen(_result({"objectives": many}))
	screen.set_anchors_preset(Control.PRESET_TOP_LEFT)
	screen.size = Vector2(1280.0, 720.0)
	await wait_process_frames(3)
	var text: ScrollText = _page(screen).text_area()
	assert_true(text.can_scroll())
	assert_true(text.get_v_scroll_bar().is_visible_in_tree(), "with a bar")
	var choice: Rect2 = _page(screen).button_of(&"retry").get_global_rect()
	assert_true(screen.get_global_rect().encloses(choice), "the choices are in the window")
	var press := InputEventKey.new()
	press.keycode = KEY_PAGEDOWN
	press.physical_keycode = KEY_PAGEDOWN
	press.pressed = true
	Input.parse_input_event(press)
	Input.flush_buffered_events()
	await wait_process_frames(2)
	assert_gt(text.scroll_vertical, 0, "Page Down moves it")
	assert_eq(_page(screen).button_of(&"retry").get_global_rect(), choice)


func test_b_does_nothing_so_the_debrief_is_not_skipped_by_accident() -> void:
	var screen: DebriefScreen = await _screen(_result())
	await _pad(&"ui_cancel")
	assert_eq([game.retries, game.menus_shown], [0, 0])
	assert_eq(screen.frame().depth(), 1)


func test_a_refused_retry_says_why_and_stays() -> void:
	game.refusal = "a scenario is already loading"
	var screen: DebriefScreen = await _screen(_result({"success": false}))
	await _pad(&"ui_accept")
	assert_eq(screen.frame().message(), "a scenario is already loading")


func test_a_press_that_was_meant_for_the_fight_does_nothing() -> void:
	var screen: DebriefScreen = await _screen(_result({"success": false}), 0.5)
	await _pad(&"ui_accept")  # A is fire in flight: a tap as the screen opens must not pick a choice
	assert_eq(game.retries, 0, "ignored while the guard runs")
	await wait_seconds(0.6)
	await _pad(&"ui_accept")
	assert_eq(game.retries, 1, "and taken once it is over")


func test_a_screen_with_nothing_to_show_goes_back_to_the_front_end() -> void:
	var screen: DebriefScreen = DebriefScene.instantiate() as DebriefScreen
	screen.game = game  # no result given, and the recording game's flow has none either
	add_child_autofree(screen)
	await wait_process_frames(2)
	assert_push_error("no mission result")
	assert_eq(game.menus_shown, 1, "a debrief with no mission does not happen")


func test_the_screen_reads_the_flows_last_result_when_given_none() -> void:
	game.flow.last_result = _result({"title": "From The Flow"})
	var screen: DebriefScreen = DebriefScene.instantiate() as DebriefScreen
	screen.game = game
	screen.input_guard_s = 0.0
	add_child_autofree(screen)
	await wait_process_frames(2)
	assert_has(_shown_lines(screen), "From The Flow")


# --- The flow in the real game ----------------------------------------------------------------------------------------------


func test_a_won_mission_opens_the_debrief_after_a_beat() -> void:
	await _fly_mission()
	_win()
	assert_eq(Game.flow.state, GameFlow.State.DEBRIEF, "the mission is over")
	assert_true(is_instance_valid(main) and main.get_parent() == holder, "Main stays in space for the beat")
	await _ticks(10)
	await get_tree().process_frame
	assert_eq(main.hud.frame.status_line, "MISSION COMPLETE", "with the result on the HUD")
	assert_null(_screen_in_holder(), "not yet")
	await _ticks(_beat_ticks())
	await wait_process_frames(2)
	var screen: DebriefScreen = _screen_in_holder()
	assert_not_null(screen, "the debrief replaced Main")
	assert_false(is_instance_valid(main), "Main is gone")
	assert_eq(screen.frame().current_page().title, "MISSION COMPLETE")
	var lines: PackedStringArray = _shown_lines(screen)
	assert_has(lines, "Test Mission")
	assert_has(lines, "Every main objective done")
	assert_has(lines, "Done: Fly to NAV ALPHA")
	assert_has(lines, "Done: Destroy the raiders")
	assert_has(lines, "Done: Report to Control")
	assert_has(lines, "Wing losses: 0")
	assert_has(lines, "Shots fired: 0")
	assert_eq(Game.flow.state, GameFlow.State.DEBRIEF)


func test_a_lost_mission_opens_a_failure_debrief() -> void:
	await _fly_mission()
	main.combatant.damageable.kill()
	await _ticks(2)
	assert_eq(Game.flow.state, GameFlow.State.DEBRIEF)
	await _ticks(_beat_ticks())
	await wait_process_frames(2)
	var screen: DebriefScreen = _screen_in_holder()
	assert_not_null(screen)
	assert_eq(screen.frame().current_page().title, "MISSION FAILED")
	var lines: PackedStringArray = _shown_lines(screen)
	assert_has(lines, "Your ship was destroyed")
	assert_has(lines, "Wing losses: 0", "the player's own death is not a wing loss")
	assert_has(lines, "Not finished: Fly to NAV ALPHA", "an objective still open reads as open")
	assert_has(lines, "Not reached: Destroy the raiders", "and one never shown as not reached")
	assert_false(lines.has("Done: Fly to NAV ALPHA"))


func test_the_time_is_the_missions_sim_time() -> void:
	await _fly_mission()
	await _ticks(150)
	_win()
	var ended_at_s: float = main.mission.api.result["time_s"]
	assert_gt(ended_at_s, 2.0, "two and a half seconds of ticks went by")
	assert_lt(ended_at_s, 10.0, "sim time, not the time the test took")
	await _ticks(_beat_ticks())
	await wait_process_frames(2)
	assert_has(_shown_lines(_screen_in_holder()), "Time: %s" % DebriefModel.format_time(ended_at_s))


func test_the_counters_reach_the_debrief() -> void:
	await _fly_mission(7, true)
	main.wings.replenish()  # three allied Starfuries in the player's wing
	await _ticks(2)
	var wing: Wing = main.wings.player_wing()
	assert_eq(wing.members().size(), 3, "a wing to lose ships from")
	# Shots: the player holds the trigger for a while.
	source.hold(InputAdapter.FIRE)
	await _ticks(90)
	source.release(InputAdapter.FIRE)
	var fired: int = main.mission.recorder.tally.shots_fired
	assert_gt(fired, 0, "bolts left the player's cannon")
	# One hit of the player's, one of an ally's.
	var hit_resolver := main.get_node(^"Combat/HitResolver") as HitResolver
	var player_id: int = main.ship.get_instance_id()
	hit_resolver.hit_resolved.emit(HitInfo.new(1, player_id, &"earth_alliance", 5.0))
	hit_resolver.hit_resolved.emit(HitInfo.new(1, wing.members()[0].ship.get_instance_id(), &"earth_alliance", 5.0))
	# A kill for the player, an assist, and a wingman lost.
	assert_true(_run("mission goto raid").ok)
	var raiders: Array[Combatant] = main.ships.alive(ShipPool.DEFAULT_TYPE)
	assert_eq(raiders.size(), 2)
	raiders[0].damageable.apply_hit(HitInfo.new(raiders[0].ship.get_instance_id(), player_id, &"earth_alliance", 99999.0))
	main.waves.credit.note_shot(raiders[1].targetable.get_instance_id())
	raiders[1].damageable.kill()  # the console's kill: someone else's
	wing.members()[0].damageable.kill()
	await _ticks(3)
	_win()
	await _ticks(_beat_ticks())
	await wait_process_frames(2)
	var screen: DebriefScreen = _screen_in_holder()
	assert_not_null(screen)
	var lines: PackedStringArray = _shown_lines(screen)
	assert_has(lines, "Kills: 1")
	assert_has(lines, "Assists: 1")
	assert_has(lines, "Wing losses: 1")
	assert_has(lines, "1 of %d shots hit" % fired)


func test_pausing_during_the_beat_holds_the_debrief_back() -> void:
	await _fly_mission()
	_win()
	main.set_paused(true)
	await _ticks(_beat_ticks() + 10)
	await wait_process_frames(2)
	assert_null(_screen_in_holder(), "the beat is sim time: a paused game does not run it out")
	main.set_paused(false)
	await _ticks(_beat_ticks())
	await wait_process_frames(2)
	assert_not_null(_screen_in_holder())


func test_quitting_during_the_beat_leaves_no_debrief_behind() -> void:
	await _fly_mission()
	_win()
	Game.show_front_end()  # the pause menu's Quit to main menu
	await wait_process_frames(3)
	await _ticks(_beat_ticks())
	assert_eq(holder.get_child_count(), 1)
	assert_true(holder.get_child(0) is FrontEnd, "the front end, not a late debrief over it")
	assert_eq(Game.flow.state, GameFlow.State.FRONT_END)


# --- Play again and the menus -------------------------------------------------------------------------------------------------


func test_retry_plays_the_same_scenario_and_seed_through_loading() -> void:
	await _fly_mission(42)
	_win()
	await _ticks(_beat_ticks())
	await wait_process_frames(2)
	var screen: DebriefScreen = _screen_in_holder()
	screen.input_guard_s = 0.0
	await _pad(&"ui_right")
	await _pad(&"ui_accept")  # Play again
	assert_eq(Game.flow.state, GameFlow.State.LOADING)
	await wait_until(func() -> bool: return Game.flow.state == GameFlow.State.IN_SPACE, 10.0)
	assert_eq(Game.flow.state, GameFlow.State.IN_SPACE)
	assert_eq(Game.flow.request, GameFlow.make_request(&"mission", &"test_mission", false, 42), "the same request")
	var rebuilt: Node = holder.get_child(0) if holder.get_child_count() == 1 else null
	assert_not_null(rebuilt, "one scene: the new run")
	assert_eq(rebuilt.scenario_path, GameFlow.scenario_path(&"test_mission"))
	assert_eq(rebuilt.scenario_seed, 42, "the same seed")
	assert_false(is_instance_valid(screen), "the debrief is gone")


func test_main_menu_returns_to_the_front_end_and_leaves_nothing_behind() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	await _fly_mission()
	_win()
	await _ticks(_beat_ticks())
	await wait_process_frames(2)
	var screen: DebriefScreen = _screen_in_holder()
	screen.input_guard_s = 0.0
	await _pad(&"ui_left")
	await _pad(&"ui_accept")  # Main menu
	await wait_process_frames(3)
	assert_eq(Game.flow.state, GameFlow.State.FRONT_END)
	assert_eq(holder.get_child_count(), 1)
	assert_true(holder.get_child(0) is FrontEnd)
	assert_false(is_instance_valid(screen), "the debrief is gone")
	assert_false(is_instance_valid(main), "and Main with it")
	assert_lte(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), orphans_before, "no node left without a parent")


func test_mission_list_opens_the_menu_on_the_mission_just_flown() -> void:
	Game.flow.enter_directly(GameFlow.make_request(&"mission", &"civilian_escort", false, 3))
	assert_true(Game.end_mission(_result({"scenario_id": &"civilian_escort"})))
	assert_eq(Game.show_debrief(), "")
	await wait_process_frames(2)
	_screen_in_holder().input_guard_s = 0.0
	await _pad(&"ui_accept")  # Mission list
	await wait_process_frames(3)
	var front := holder.get_child(0) as FrontEnd
	assert_not_null(front)
	var list := front.frame().current_page() as NewGameSelect
	assert_not_null(list, "the Campaign page")
	assert_eq(list.focused_option(), list.button_of(&"civilian_escort"))
	assert_eq(front.frame().depth(), 2, "with the main menu behind it")
	Game.show_front_end()
	await wait_process_frames(3)
	assert_eq((holder.get_child(0) as FrontEnd).frame().depth(), 1, "the next menu opens on its first page")


func test_retry_cycles_leave_the_tree_as_they_found_it() -> void:
	var orphans_before: int = int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for cycle: int in 2:
		Game.flow = GameFlow.new()
		Game.flow.enter_directly(GameFlow.make_request(&"mission", &"free_flight", false, cycle))
		assert_true(Game.end_mission(_result({"scenario_id": &"free_flight"})))
		assert_eq(Game.show_debrief(), "")
		await wait_process_frames(2)
		var screen: DebriefScreen = _screen_in_holder()
		assert_not_null(screen, "cycle %d: the debrief is up" % cycle)
		assert_eq(Game.retry(), "")
		await wait_until(func() -> bool: return Game.flow.state == GameFlow.State.IN_SPACE, 10.0)
		assert_eq(holder.get_child_count(), 1)
		assert_false(is_instance_valid(screen))
	assert_lte(int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)), orphans_before)


# --- Guards -------------------------------------------------------------------------------------------------------------------


func test_no_debrief_at_the_front_end() -> void:
	assert_string_contains(Game.show_debrief(), "not over")
	await wait_process_frames(2)
	assert_eq(holder.get_child_count(), 0, "nothing was shown")


func test_no_debrief_for_a_run_that_is_not_a_mission() -> void:
	Game.flow.enter_directly(GameFlow.make_request(&"free_flight", &"free_flight"))
	assert_false(Game.end_mission(_result()), "no debrief is due")
	assert_eq(Game.flow.state, GameFlow.State.IN_SPACE, "the flow stays in space")
	assert_eq(Game.flow.last_result["scenario_id"], &"test_mission", "the result is kept for the console")
	assert_string_contains(Game.show_debrief(), "not over")
	await wait_process_frames(2)
	assert_eq(holder.get_child_count(), 0)


func test_no_debrief_for_a_mission_with_no_result() -> void:
	Game.flow.enter_directly(GameFlow.make_request(&"mission", &"test_mission"))
	Game.flow.end_run({})
	assert_string_contains(Game.show_debrief(), "no result")
	await wait_process_frames(2)
	assert_eq(holder.get_child_count(), 0)


func test_retry_is_only_offered_in_the_debrief() -> void:
	assert_string_contains(Game.retry(), "only offered in the debrief")
	Game.flow.enter_directly(GameFlow.make_request(&"mission", &"test_mission"))
	assert_string_contains(Game.retry(), "only offered in the debrief")
	assert_eq(Game.flow.state, GameFlow.State.IN_SPACE, "a refusal changes nothing")


# --- Console -----------------------------------------------------------------------------------------------------------------


func test_the_retry_command_and_debrief_provider() -> void:
	var refused: ConsoleResult = _run("retry")
	assert_false(refused.ok)
	assert_string_contains(refused.error, "only offered in the debrief")
	assert_eq(DebugConsole.registry.read("debrief.result")["value"], "none", "nothing has ended")
	Game.flow.enter_directly(GameFlow.make_request(&"mission", &"test_mission", false, 5))
	assert_true(Game.end_mission(_result({"success": false, "reason": "player destroyed"})))
	assert_eq(DebugConsole.registry.read("debrief.result")["value"], "failure")
	assert_eq(DebugConsole.registry.read("debrief.reason")["value"], "player destroyed")
	assert_eq(DebugConsole.registry.read("debrief.kills")["value"], "2")
	assert_eq(DebugConsole.registry.read("debrief.accuracy")["value"], "25%")
	var retried: ConsoleResult = _run("retry")
	assert_true(retried.ok, retried.text())
	assert_eq(Game.flow.state, GameFlow.State.LOADING)
	await wait_until(func() -> bool: return Game.flow.state == GameFlow.State.IN_SPACE, 10.0)
