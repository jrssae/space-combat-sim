extends TutorialSteps
## The tutorial's lessons after the maintainer's play-test of 2026-11-21 (M8-T33): the launch is the opening cinematic and
## cuts to the two ships at rest in clear space, where the turns are taught before thrust and before anything is flown behind
## the instructor; auto-track is switched off first when it is on, and nothing is said when it is off; the view lesson asks
## for the view the pilot is not in; at the gate the pilot is told to target it, and the hold of X is called only once the
## gate takes the request. A line names a control as it is bound now, on the device the pilot is using.


func after_each() -> void:
	super.after_each()
	ControlProfiles.store.default_profile().apply_to_input_map()  # a test here rebinds


# --- the start in space ----------------------------------------------------------------------------------------------------


func test_the_launch_cuts_to_both_ships_at_rest_in_clear_space_and_the_turns_come_before_thrust() -> void:
	assert_eq(Script_.new().steps().slice(0, 3), [&"launch", &"flight_checks", &"camera_lights"] as Array[StringName],
			"the lessons follow the launch at once: no leg behind the instructor first")
	assert_eq(Script_.new().opening_until(), &"flight_checks")
	await _fly()
	assert_eq(api().step_name(), &"launch")
	assert_true(main.launches.locks_controls(), "the opening is the two-ship launch, a cinematic")
	await goto(&"flight_checks")
	assert_lt(_distance_to(Script_.LESSON_AT), 5.0, "the player is where the lessons start")
	assert_gt(_distance_to(Vector3.ZERO), 7000.0, "clear of the station")
	var instructor: Combatant = _ship("INSTRUCTOR")
	assert_almost_eq(instructor.ship.global_position.distance_to(main.ship.global_position), Script_.INSTRUCTOR_OFF.length(), 5.0,
			"the instructor is ahead where the cockpit shows it")
	assert_gt((-main.ship.global_basis.z).dot((instructor.ship.global_position - main.ship.global_position).normalized()), 0.9,
			"in front of the nose")
	assert_false(main.controls_locked(), "the controls are the pilot's")
	assert_null(main.camera_rig.playing_shot(), "no shot follows the ship across the cut")
	assert_eq(_starfuries(), ["INSTRUCTOR"])
	await _ticks(120)
	assert_lt(_speed(), 1.0, "at rest, hands off")
	assert_lt(_distance_to(Script_.LESSON_AT), 60.0, "and staying there")
	assert_lt((instructor.ship.linear_velocity - main.world.rest_velocity()).length(), 2.0, "the instructor holds too")
	await wait_for("the first lesson", func() -> bool: return api().checks.is_active(), 1800)
	assert_eq(api().checks.current.id, &"pitch", "a turn in place is the first lesson")
	assert_false(journal_has("fly INSTRUCTOR"), "nothing is flown behind the instructor before the controls are taught")
	var order: Array[StringName] = []
	order.append_array(Script_.ATTITUDE_CHECKS)
	order.append_array(Script_.THRUST_CHECKS)
	order.append_array(Script_.ASSIST_CHECKS)
	assert_eq(order.slice(0, 5), [&"pitch", &"yaw", &"roll", &"main_pods", &"retros"] as Array[StringName])
	for id: StringName in order:
		assert_true(_check_open(id), "%s is the lesson now" % id)
		assert_true(run("checks pass").ok)
		await wait_for("the lesson after %s" % id, func() -> bool: return not _check_open(id), 1200)
		if id != order[-1]:
			await wait_for("the next lesson", func() -> bool: return api().checks.is_active(), 1200)
	await wait_for("the views", func() -> bool: return api().step_name() == &"camera_lights", 1200)


func test_a_launch_played_through_also_ends_at_rest_where_the_lessons_start() -> void:
	await _fly()
	await wait_for("the launch's end", func() -> bool: return api().step_name() == &"flight_checks", 9000)
	assert_true(journal_has("put player"), "the cut is a world change of the script")
	assert_lt(_distance_to(Script_.LESSON_AT), 30.0)
	assert_false(main.controls_locked())
	assert_null(main.camera_rig.playing_shot())
	await _ticks(180)
	assert_lt(_speed(), 1.0, "no launch burn carries on after the cut")


# --- auto-track -------------------------------------------------------------------------------------------------------------


func test_with_auto_track_off_the_turns_start_with_nothing_said_about_it() -> void:
	await _fly()
	await goto(&"flight_checks")
	var seen: Array[StringName] = []
	await wait_for("the pitch lesson", func() -> bool:
		if api().checks.is_active() and not seen.has(api().checks.current.id):
			seen.append(api().checks.current.id)
		return _check_open(&"pitch"), 1800)
	assert_eq(seen, [&"pitch"] as Array[StringName], "auto-track is off: no word about it")
	assert_almost_eq(api().fact(&"auto_track"), 0.0, 1e-9)


func test_with_auto_track_on_the_instructor_has_it_switched_off_first_naming_its_control() -> void:
	await _fly()
	await goto(&"flight_checks")
	assert_true(main.ship.targeting.select_by_name("INSTRUCTOR"))
	await _press(InputAdapter.AUTOTRACK)
	await _ticks(5)
	assert_true(main.ship.get_flight_output().tracking, "auto-track holds the nose on the instructor")
	await wait_for("the instructor's call", func() -> bool: return _check_open(&"autotrack_off"), 1800)
	await wait_for("the instructor's words", func() -> bool: return _line() == &"check_autotrack_off", 300)
	assert_true(main.mission.hint.is_showing())
	assert_eq(main.mission.hint.label, "SWITCH AUTO-TRACK OFF")
	var check: ControlCheck = api().check_book.make(&"autotrack_off")
	_use(false)
	await _ticks(2)
	assert_eq(main.mission.hint.buttons, ControlSymbols.plain(ControlSymbols.for_check(check, InputSource.Device.PAD)), "on the pad: its live button, no key beside it")
	assert_string_contains(main.mission.hint.buttons, "X")
	_use(true)
	await _ticks(2)
	assert_eq(main.mission.hint.buttons, ControlSymbols.plain(ControlSymbols.for_check(check, InputSource.Device.KEYS)), "on the keyboard: its key and mouse button")
	assert_false(main.mission.hint.buttons.contains("X"), "and no pad button")
	await _ticks(180)
	assert_true(_check_open(&"autotrack_off"), "it waits until auto-track is off: no pitch lesson meanwhile")
	await _press(InputAdapter.AUTOTRACK)
	await wait_for("the pitch lesson", func() -> bool: return _check_open(&"pitch"), 600)
	assert_false(main.ship.get_flight_output().tracking)


# --- the target menu ----------------------------------------------------------------------------------------------------------


# Told to target the instructor, the pilot does so in the menu, with nothing targeted before, from the ring of allies or as
# the objective.
func test_the_instructor_picked_in_the_target_menu_counts_with_nothing_targeted_before() -> void:
	await _fly()
	await goto(&"x_button")
	var entries: Dictionary = {"allies": "INSTRUCTOR", "objectives": "0"}  # the ring's entry by its name, or the first
	for ring: String in entries:
		if ring == "objectives":
			api().checks.stop()
			main.ship.targeting.clear_selection()
			assert_true(run("checks start target_menu").ok)
		await _await_check(&"target_menu", 3600)
		assert_eq(main.ship.targeting.selected_id(), 0, "nothing is targeted")
		assert_eq(main.target_menu.open(), "")
		assert_true(run("targetmenu pick %s" % ring).ok)
		assert_true(run("targetmenu pick %s" % entries[ring]).ok, "the ring of %s has the instructor" % ring)
		await _ticks(3)
		assert_eq(main.ship.targeting.selected_name(), "INSTRUCTOR", "%s: the ship named is the target" % ring)
		assert_false(_check_open(&"target_menu"), "%s: and the check has passed" % ring)
	var words: String = api().dialog_book.line(&"check_target_menu").text + api().dialog_book.line(&"check_autotrack").text
	assert_false(words.contains("NAV ONE") or words.contains("buoy"), "no line sends the pilot to a buoy, which is never a target")


func test_after_the_auto_track_lesson_the_nose_is_free_for_the_course() -> void:
	await _fly()
	await goto(&"x_button")
	await _await_check(&"target_menu", 3600)
	assert_true(main.ship.targeting.select_by_name("INSTRUCTOR"))
	await _await_check(&"autotrack", 300)
	await _press(InputAdapter.AUTOTRACK)
	await _await_check(&"autotrack_off", 300)
	assert_true(main.ship.get_flight_output().tracking)
	await _press(InputAdapter.AUTOTRACK)
	await _await_check(&"pick_objective", 1500)
	assert_false(main.ship.get_flight_output().tracking)
	await goto(&"course")
	assert_false(main.ship.get_flight_output().tracking)


# --- done before it is asked for ------------------------------------------------------------------------------------------------


func test_a_target_and_an_auto_track_the_pilot_has_already_are_not_asked_for() -> void:
	await _fly()
	await goto(&"x_button")
	assert_true(main.ship.targeting.select_by_name("INSTRUCTOR"))
	await _press(InputAdapter.AUTOTRACK)
	await wait_for("both checks", func() -> bool: return journal_has("check autotrack already done"), 3600)
	assert_true(journal_has("check target_menu already done"))
	assert_false(journal_has("check target_menu hint") or journal_has("check autotrack hint"), "the instructor asks for neither")
	assert_false(_said(&"instructor_x_more"), "nor does he go on explaining it")
	assert_eq(api().remarks_said().size(), 1, "one remark for the two")
	assert_has(Script_.AHEAD, _line(), "in the place of what he was saying")


func test_a_move_shown_in_an_earlier_lesson_is_not_asked_for() -> void:
	await _fly()
	await goto(&"flight_checks")
	source.hold(InputAdapter.ROLL_RIGHT)
	await wait_for("half a roll", func() -> bool: return api().checks.has_shown(&"roll"), 1200)
	source.release_all()
	await wait_for("the pitch lesson", func() -> bool: return _check_open(&"pitch"), 1800)
	assert_true(run("checks pass").ok)
	await wait_for("the yaw lesson", func() -> bool: return _check_open(&"yaw"), 300)
	assert_true(run("checks pass").ok)
	await wait_for("the lesson after the roll", func() -> bool: return _check_open(&"main_pods"), 300)
	assert_true(journal_has("check roll already done"))
	assert_false(journal_has("check roll hint"))


func test_an_order_given_while_the_instructor_speaks_is_not_asked_for() -> void:
	await _fly()
	await goto(&"wing_orders")
	await _await_check(&"wing_form", 1200)
	assert_true(bool(main.wings.give_order(AiContext.Order.FORM_ON_ME)["ok"]))
	await _await_check(&"wing_attack", 300)
	assert_true(main.ship.targeting.select_by_name("DRONE 4"))
	assert_true(bool(main.wings.give_order(AiContext.Order.ATTACK_MY_TARGET)["ok"]))
	await _ticks(5)
	main.mission.stage.release("DRONE 4")
	assert_true(bool(main.wings.give_order(AiContext.Order.COVER_ME)["ok"]), "while the instructor still speaks of the kill")
	await wait_for("the drill's end", func() -> bool: return _said(&"instructor_wing_done"), 1800)
	assert_true(journal_has("check wing_cover already done"))
	assert_false(journal_has("check wing_cover hint"))


func test_a_gate_targeted_already_and_a_ship_at_rest_already_are_not_asked_for() -> void:
	await _fly()
	await goto(&"tour")
	assert_lt(_speed(), 1.0)
	await wait_for("the first stop", func() -> bool: return main.tours.playing, 1200)
	assert_true(journal_has("check come_to_rest already done"))
	assert_false(journal_has("check come_to_rest hint"), "at rest: nobody calls for the brake")
	await goto(&"jumpgate")
	assert_true(main.ship.targeting.select_by_name("JUMPGATE"))
	await wait_for("the run-in's call", func() -> bool: return _said(&"instructor_gate_cue"), 1500)
	assert_true(journal_has("check target_gate already done"))
	assert_false(journal_has("check target_gate hint"))


# --- the views --------------------------------------------------------------------------------------------------------------


func test_the_view_lesson_asks_for_the_view_the_pilot_is_not_in_and_needs_the_change() -> void:
	for start_in_cockpit: bool in [true, false]:
		if main != null and is_instance_valid(main):
			main.queue_free()
			await _ticks(2)
			Game.flow = GameFlow.new()
		await _fly()
		await goto(&"flight_checks")
		if (main.camera_rig.mode == CameraRig.Mode.COCKPIT) != start_in_cockpit:
			await _press(InputAdapter.TOGGLE_CAMERA)
		assert_eq(main.camera_rig.mode == CameraRig.Mode.COCKPIT, start_in_cockpit)
		main.mission.stage.facts.set_count(&"view_switches", 0)  # as if the mission had begun in this view
		await goto(&"camera_lights")
		var first: StringName = &"camera_to_chase" if start_in_cockpit else &"camera_to_cockpit"
		var second: StringName = &"camera_to_cockpit" if start_in_cockpit else &"camera_to_chase"
		await _await_check(first, 1200)
		await wait_for("the call for the other view than the one on", func() -> bool: return _line() == StringName("check_%s" % first), 300)
		assert_eq(main.mission.hint.label, "SWITCH TO THE %s VIEW" % ("CHASE" if start_in_cockpit else "COCKPIT"))
		await _ticks(120)
		assert_true(_check_open(first), "hands off, the view is the same: not passed")
		await _press(InputAdapter.TOGGLE_CAMERA)
		assert_ne(main.camera_rig.mode == CameraRig.Mode.COCKPIT, start_in_cockpit, "the view changed")
		await _await_check(second, 600)
		await _press(InputAdapter.TOGGLE_CAMERA)
		await wait_for("the look lesson", func() -> bool: return _check_open(&"free_look"), 600)
		assert_eq(main.camera_rig.mode == CameraRig.Mode.COCKPIT, start_in_cockpit, "back in the view the pilot chose")


func test_the_view_lesson_is_flown_with_the_wheel() -> void:
	await _fly()
	await goto(&"flight_checks")
	if main.camera_rig.mode != CameraRig.Mode.COCKPIT:
		await _press(InputAdapter.TOGGLE_CAMERA)
	main.mission.stage.facts.set_count(&"view_switches", 0)
	await goto(&"camera_lights")
	await _await_check(&"camera_to_chase", 1200)
	assert_string_contains(main.mission.hint.buttons, "MOUSE WHEEL DOWN")
	source.push_wheel(1)
	await _await_check(&"camera_to_cockpit", 600)
	assert_eq(main.camera_rig.mode, CameraRig.Mode.CHASE, "a notch down left the cockpit")
	assert_string_contains(main.mission.hint.buttons, "MOUSE WHEEL UP")
	source.push_wheel(-1)
	await wait_for("the look lesson", func() -> bool: return _check_open(&"free_look"), 600)
	assert_eq(main.camera_rig.mode, CameraRig.Mode.COCKPIT, "and a notch up went back in")


# A pilot who has switched the view before is not taught to.
func test_a_view_switched_before_is_not_asked_for_again() -> void:
	await _fly()
	await goto(&"flight_checks")
	await _press(InputAdapter.TOGGLE_CAMERA)
	await goto(&"camera_lights")
	await _await_check(&"free_look", 1200)
	assert_false(journal_has("check camera_to_chase") or journal_has("check camera_to_cockpit"))
	assert_false(_said(&"instructor_camera_intro") and api().remarks_said().is_empty())


# --- the gate ---------------------------------------------------------------------------------------------------------------


func test_at_the_gate_the_pilot_is_told_to_target_it_and_to_hold_x_only_once_the_gate_takes_the_request() -> void:
	await _fly()
	await goto(&"jumpgate")
	var gate: Jumpgate = main.gates.gate()
	await wait_for("the instruction to target the gate", func() -> bool: return _line() == &"check_target_gate", 1500)
	assert_true(_check_open(&"target_gate"))
	await _ticks(600)
	assert_false(_said(&"instructor_gate_cue"), "the run-in waits for the gate to be targeted")
	assert_eq(api().waypoint_name, "JUMPGATE")
	assert_true(main.ship.targeting.select_by_name("JUMPGATE"))
	await wait_for("the run-in's call", func() -> bool: return _said(&"instructor_gate_cue"), 120)
	var pilot := _ship("INSTRUCTOR").driver.brain as AiPilot
	assert_eq(pilot.context.route.pace, Route.PACE_PLAYER, "the instructor leads at the pilot's pace")
	# Inside the old 9 km mark but outside the gate's reach, at rest: no offer, so no call to hold X.
	_put_player(_from_origin(api().gate_point(Script_.GATE_NEAR_M - 500.0)))
	await _ticks(600)
	assert_false(main.gates.can_request_jump(), "the gate does not take a request from here (%s)" % main.gates.jump_refusal())
	assert_almost_eq(api().fact(&"gate_offer"), 0.0, 1e-9)
	assert_false(_said(&"instructor_gate_hold"), "no hold-X call before the gate offers the jump")
	assert_false(api().checks.is_active(), "and no check's hint repeating it")
	_put_player(_from_origin(api().gate_point(1500.0)))
	await wait_for("the gate's offer", func() -> bool: return main.gates.can_request_jump(), 120)
	await wait_for("the call to hold X", func() -> bool: return _said(&"instructor_gate_hold"), 1200)
	assert_lt(main.ship.global_position.distance_to(gate.global_position), main.gates.request_range_m() + 1.0,
			"by the gate's own range check")


# Only a jump flown in this mission teaches the jump: one the scene counted before it began is no reason to skip the lesson.
func test_a_jump_from_before_the_mission_does_not_count_as_flown() -> void:
	await _fly()
	main.gates.jump.completed = 3
	var facts := MissionFacts.new()
	facts.setup(main.services)
	var world := MissionWorld.new()
	facts.refresh(world)
	assert_eq(facts.count_of(&"gate_jumps"), 0)
	assert_almost_eq(world.fact(&"gate_jumps"), 0.0, 1e-9)
	main.gates.jump.completed += 1
	facts.refresh(world)
	assert_almost_eq(world.fact(&"gate_jumps"), 1.0, 1e-9, "the pilot's own in this one does")


func _from_origin(at: UniversePos) -> Vector3:
	return UniversePos.new(0.0, 0.0, 0.0, main.world.origin.system_id).offset_to(at)


# --- controls named as bound ------------------------------------------------------------------------------------------------


func _rebind(action: StringName, event: InputEvent) -> void:
	InputMap.action_erase_events(action)
	InputMap.action_add_event(action, event)


func test_a_line_names_its_control_as_bound_now_and_follows_a_rebind_and_a_change_of_device() -> void:
	ControlProfiles.store.default_profile().apply_to_input_map()
	await _fly()
	await goto(&"x_button")
	await _await_check(&"target_menu", 3600)
	await wait_for("the instructor's call for the target menu", func() -> bool: return _line() == &"check_target_menu", 600)
	var comms: CommsPanel = main.mission.comms
	assert_string_contains(api().dialog.current.text, "{action:target_cycle,target_next}", "the line is written with a placeholder")
	_use(false)
	var pad_button: String = BindingNames.first(InputMap.action_get_events(&"target_cycle"), BindingNames.pad_name)
	assert_eq(comms.shown_text(), "Hold %s for the target menu, choose ALLIES, then INSTRUCTOR. That is me." % pad_button, "on the pad: its button")
	assert_false(comms.shown_text().contains("{"), "no placeholder reaches the screen")
	_use(true)
	var key: String = BindingNames.first(InputMap.action_get_events(&"target_next"), BindingNames.key_name)
	assert_string_contains(comms.shown_text(), "Hold %s" % key, "on the keyboard: its key, the line still up")
	assert_ne(key, pad_button + "?")
	var k := InputEventKey.new()
	k.physical_keycode = KEY_K
	_rebind(&"target_next", k)
	assert_eq(comms.shown_text(), "Hold K for the target menu, choose ALLIES, then INSTRUCTOR. That is me.", "a rebind made now shows now")
	assert_eq(String(run("get dialog.text").text()).contains("Hold K"), true, "the console reads the same words")
	var y := InputEventJoypadButton.new()
	y.button_index = JOY_BUTTON_Y
	_rebind(&"target_cycle", y)
	_use(false)
	assert_eq(comms.shown_text(), "Hold Y for the target menu, choose ALLIES, then INSTRUCTOR. That is me.", "back on the pad, with its new button")
	await _ticks(2)
	assert_eq(main.mission.hint.buttons, "HOLD Y", "the hint beside it follows too")
	_use(true)
	await _ticks(2)
	assert_eq(main.mission.hint.buttons, "HOLD K")
