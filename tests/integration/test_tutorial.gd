extends TutorialSteps
## The tutorial mission (M8 D79, AC4): the front end offers it first and starts it; console commands drive it from the menu
## to the debrief on a fresh seed; only the instructor and the player fly until the alarm (M8-T33): the two launch one after
## the other, and the instructor takes the wing orders as the player's wingman; the tour visits its stops; the raid comes out of the jumpgate's vortex and then off the
## strike carrier, and the whole wing launches at the alarm, in play, with nothing more at the raiders' first hit; a pilot lost before the alarm
## gets the full restart only, one lost after it also the restart from the raid's start, which keeps the course result; the
## buoy course gives its five remarks; the qualification makes a squadron leader or a squadron pilot, saved in the career.

# Flies the course step with the clock moved by hand: the player is put at each buoy, `leg_s` of sim time apart.
func _fly_course(leg_s: float, buoys: StringName = &"") -> void:
	await goto(&"course")
	await wait_for("the course's start", func() -> bool: return api().waypoint_name == "NAV 1" and journal_has("fly INSTRUCTOR"), 2400)
	await wait_for("the start call", func() -> bool: return api().dialog.current != null and api().dialog.current.id == &"instructor_course_go", 2400)
	for i: int in Script_.COURSE_AT.size():
		_put_player(Script_.COURSE_AT[i] + Vector3(0.0, 120.0, 0.0))  # a pass beside the buoy, not through it
		await _ticks(3)
		if i == 2 and buoys != &"":
			main.mission.stage.facts.counts[buoys] += 1
		if i < Script_.COURSE_AT.size() - 1:
			api().world.time_s += leg_s
	await _ticks(100)  # it is rated a moment after the last buoy


# --- the menu ------------------------------------------------------------------------------------------------------------


func test_the_front_end_offers_the_tutorial_first_as_a_qualification_flight_and_starts_it_on_a_fresh_seed() -> void:
	var game := RecordingGame.new()
	autofree(game)
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	add_child_autofree(front)
	await wait_process_frames(2)
	(front.frame().current_page() as ChoiceListScreen).button_of(&"new_game").pressed.emit()
	await wait_process_frames(2)
	var page: NewGameSelect = front.frame().current_page() as NewGameSelect
	assert_eq(page.option_ids()[0], SCENARIO_ID, "the tutorial leads the Campaign list")
	page.button_of(SCENARIO_ID).grab_focus()
	await wait_process_frames(2)
	var shown: String = front.frame().detail_text()
	assert_string_contains(shown, "qualif")
	assert_false(shown.to_lower().contains("raid"), "nothing before the alarm hints at a raid")
	page.button_of(SCENARIO_ID).pressed.emit()
	assert_eq(game.played.size(), 1)
	assert_eq(game.played[0]["scenario_id"], SCENARIO_ID)
	assert_gt(int(game.played[0]["seed"]), 0)


func test_no_line_before_the_alarm_names_a_raid_and_every_check_has_its_hint() -> void:
	var made: Dictionary = DialogBook.load_file("res://data/dialog/tutorial.json")
	assert_true(bool(made["ok"]), str(made.get("error", "")))
	var book: DialogBook = made["book"]
	var ids: Array[StringName] = book.line_ids()
	var alarm: int = ids.find(&"control_alarm")
	assert_gt(alarm, 0)
	for i: int in alarm:
		var text: String = book.line(ids[i]).text.to_lower()
		assert_false(text.contains("raid") or text.contains("pirate") or text.contains("attack on"), "%s: %s" % [ids[i], text])
	var checks: Dictionary = ControlCheckBook.load_file()
	assert_true(bool(checks["ok"]))
	var check_book: ControlCheckBook = checks["book"]
	assert_null(check_book.make(&"target_prev"), "not taught (D79 beat 8)")
	assert_null(check_book.make(&"target_ahead"))
	for id: StringName in check_book.ids():
		assert_true(book.has_line(check_book.make(id).hint_line), "a hint line for %s" % id)
	assert_ne(book.speaker(&"instructor").callsign, "")


# --- menu to debrief -------------------------------------------------------------------------------------------------------


func test_console_commands_take_it_from_the_menu_to_the_debrief_on_a_fresh_seed() -> void:
	Game.main_scene_path = Game.MAIN_SCENE
	assert_true(run("play tutorial 4711").ok)
	await wait_for("Main after the loading screen", func() -> bool: return holder.get_child_count() == 1 and holder.get_child(0) is Main, 1800)
	main = holder.get_child(0) as Main
	await _ticks(2)
	main.mission.debrief_delay_s = BEAT_S
	assert_eq(main.mission.state_name(), "running")
	assert_eq(api().step_name(), &"launch")
	assert_true(main.controls_locked(), "the launch has the ship")
	assert_true(main.launches.locks_controls(), "the squadron launch runs")
	assert_true(run("mission goto flight_checks").ok)
	await wait_for("the hand-over", func() -> bool: return api().step_name() == &"flight_checks" and not main.controls_locked(), 600)
	assert_eq(_starfuries(), ["INSTRUCTOR"], "two ships until the alarm: the instructor and the player")
	assert_eq(main.wings.player_wing().members().size(), 0, "the instructor left the flight it launched in")
	assert_true(journal_has("launch_squadron alpha 0"), "the two-ship launch: the instructor, then the player")
	assert_true(main.traffic.auto, "the station's run of traffic is on")
	assert_eq(api().objective_state(&"qualify"), ObjectiveBook.ACTIVE)
	assert_eq(api().objective_state(&"defend"), ObjectiveBook.HIDDEN, "nothing shows the raid coming")
	assert_true(run("mission goto debrief").ok)
	await wait_for("the debrief step", func() -> bool: return api().step_name() == &"debrief" and not api().is_skipping(), 900)
	assert_true(journal_has("tour cobra_arm") and journal_has("tour heavy_cannons"), "the skipped tour is journaled")
	assert_true(run("mission skip").ok)
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, 1200)
	assert_eq(Game.flow.state, GameFlow.State.DEBRIEF)
	assert_true(bool(Game.flow.last_result["success"]))
	var model: DebriefModel = debrief().model
	assert_eq(model.headline(), DebriefModel.HEADLINE_SUCCESS)
	var notes: String = " | ".join(model.extra_lines)
	assert_string_contains(notes, "Buoy course: par", "a skipped course counts as a par time")
	assert_string_contains(notes, "Starfuries lost: 0   PERFECT SCORE")
	assert_string_contains(notes, "Assignment: Squadron pilot", "par is not exemplary: no squadron leader at once, even with a perfect raid")
	assert_eq(Game.career.course, TutorialRules.PAR)
	assert_false(model.options().any(func(o: Dictionary) -> bool: return o["id"] == &"checkpoint"), "a mission won offers no checkpoint")
	assert_eq(Game.career.rank, Career.SQUADRON_PILOT)
	assert_eq(CareerStore.load_file(career_file).rank, Career.SQUADRON_PILOT, "the rank is on disk: it survives a restart")
	assert_string_contains(run("career").text(), "Squadron pilot")


# --- the training ----------------------------------------------------------------------------------------------------------


func test_the_instructor_flies_a_demo_on_request_and_the_drones_are_unarmed_and_left_alone() -> void:
	await _fly()
	await goto(&"flight_checks")
	var instructor: Combatant = _ship("INSTRUCTOR")
	assert_not_null(instructor)
	assert_true(instructor.damageable.invulnerable)
	var pilot := instructor.driver.brain as AiPilot
	api().demo_requested.emit(&"roll", &"roll")
	assert_true(journal_has("demo INSTRUCTOR roll"))
	assert_eq(pilot.context.route.waypoint(0).demo, &"roll", "the instructor flies the move where it is")
	assert_false(AiProfile.load_named(&"training_drone").fires, "the drones never pull the trigger")
	await goto(&"combat")
	await wait_for("the drones", func() -> bool: return api().alive("DRONE 3"), 1200)
	assert_eq(_ship("DRONE 1").faction, Factions.RAIDERS, "a hostile to practise on")
	await _ticks(900)
	for drone: String in Script_.GUNNERY_DRONES:
		assert_true(api().alive(drone), "%s is left for the pilot: the grid holds its fire out here" % drone)
		assert_almost_eq(_ship(drone).damageable.hull.fraction(), 1.0, 0.001)


func test_the_wing_orders_drill_runs_on_the_instructor_who_obeys_and_then_instructs_again() -> void:
	await _fly()
	await goto(&"wing_orders")
	var instructor: Combatant = _ship("INSTRUCTOR")
	var flight: Wing = main.wings.player_wing()
	await _await_check(&"wing_form", 1200)
	assert_eq(_starfuries(), ["INSTRUCTOR"], "still two ships")
	assert_eq(flight.members(), [instructor] as Array[Combatant], "the instructor is the player's wingman for the drill")
	var wingman := instructor.driver.brain as AiPilot
	assert_true(wingman.profile.fires, "under a pilot that fights")
	assert_true(bool(main.wings.give_order(AiContext.Order.FORM_ON_ME)["ok"]))
	await _await_check(&"wing_attack", 300)
	assert_eq(wingman.context.order, AiContext.Order.FORM_ON_ME, "the instructor took the order")
	assert_true(api().alive("DRONE 5"), "two drones for the attack order")
	assert_true(main.ship.targeting.select_by_name("DRONE 4"))
	var drone_id: int = main.ship.targeting.selected_id()
	assert_true(bool(main.wings.give_order(AiContext.Order.ATTACK_MY_TARGET)["ok"]))
	await _ticks(90)
	assert_eq(wingman.context.leader_target_id, drone_id, "the instructor attacks the player's target")
	await wait_for("the instructor's kill", func() -> bool: return not api().alive("DRONE 4"), 9000)
	await wait_for("the instructor's word on it", func() -> bool: return _said(&"instructor_wing_kill"), 300)
	assert_true(api().alive("DRONE 5"), "the beat ends on the ordered drone: the other is left to practise on")
	assert_string_contains(api().dialog_book.line(&"instructor_wing_kill").text, "other drone", "and the line says so")
	await _await_check(&"wing_cover", 900)
	assert_true(bool(main.wings.give_order(AiContext.Order.COVER_ME)["ok"]))
	assert_eq(wingman.context.order, AiContext.Order.COVER_ME, "the instructor took the order")
	await wait_for("the drill's end", func() -> bool: return journal_has("pilot INSTRUCTOR own"), 300)
	assert_eq(flight.members().size(), 0, "out of the flight: its two slots wait for the wingmen")
	assert_false((instructor.driver.brain as AiPilot).profile.fires, "the instructor's own pilot again")
	await wait_for("the instructor's word that the drill is over", func() -> bool: return api().dialog.current != null \
			and api().dialog.current.id == &"instructor_wing_done", 900)
	for id: StringName in [&"check_wing_form", &"check_wing_attack", &"check_wing_cover"]:
		assert_string_contains(api().dialog_book.line(id).text, " me ", "%s is addressed to the instructor" % id)
	assert_true(api().alive("DRONE 5"), "still there to shoot at until the tour")
	for id: StringName in [&"target_station", &"grid_on"]:
		await _await_check(id, 1500)
		assert_true(run("checks pass").ok)
	await wait_for("the instructor's last word on it", func() -> bool: return _line() == &"instructor_station_done", 900)
	await wait_for("the tour", func() -> bool:
		main.ship.linear_velocity = main.world.rest_velocity() + Vector3(0.0, 0.0, -60.0)  # assist brakes a ship left alone
		return api().step_name() == &"tour", 1200)
	await wait_for("the tour's call to come to rest", func() -> bool: return _check_open(&"come_to_rest"), 1200)
	assert_true(run("checks pass").ok)
	await wait_for("the first stop", func() -> bool: return main.tours.playing, 600)
	assert_false(api().alive("DRONE 5"), "Control recalls it while the camera is at the station")
	assert_eq(main.waves.credit.player_kills, 0, "a recall, not a kill")


func test_the_pause_menu_skips_the_training_block_to_the_tour() -> void:
	await _fly()
	assert_eq(main.mission.skip_label(), "", "not offered during the launch")
	await goto(&"flight_checks")
	assert_eq(main.mission.skip_label(), "Skip training")
	var ids: Array = main.pause_menu.entries().map(func(e: Dictionary) -> StringName: return e["id"])
	assert_eq(ids[1], &"skip", "after Resume")
	assert_eq(main.mission.take_skip(), "")
	await wait_for("the tour", func() -> bool: return api().step_name() == &"tour" and not api().is_skipping(), 600)
	assert_eq(main.mission.skip_label(), "", "gone once the block is behind")
	assert_eq(api().noted(&"course"), TutorialRules.PAR, "a skipped course counts as a par time")
	await wait_for("the par remark as the skip lands", func() -> bool: return api().dialog.current != null \
			and api().dialog.current.id == &"course_par", 120)
	assert_eq(api().noted(&"course_remark"), &"said", "said once")
	assert_eq(_grading().rank(TutorialRules.PAR, 0, 0), Career.SQUADRON_PILOT, "so no squadron leader at once")


func test_the_course_gives_its_five_remarks() -> void:
	var rules: TutorialRules = TutorialRules.load_file()["rules"]
	var legs: int = Script_.COURSE_AT.size() - 1
	var cases: Array[Dictionary] = [
		{"leg_s": rules.exemplary_time_s() * 0.9 / legs, "buoys": &"", "rating": &"exemplary", "line": &"course_exemplary"},
		{"leg_s": rules.par_time_s() * 0.95 / legs, "buoys": &"", "rating": &"par", "line": &"course_par"},
		{"leg_s": rules.par_time_s() * 1.5 / legs, "buoys": &"", "rating": &"below_par", "line": &"course_below_par"},
		{"leg_s": rules.exemplary_time_s() * 0.9 / legs, "buoys": &"buoys_lost", "rating": &"buoy_destroyed", "line": &"course_buoy_destroyed"},
		{"leg_s": rules.exemplary_time_s() * 0.9 / legs, "buoys": &"buoys_struck", "rating": &"buoy_struck", "line": &"course_buoy_struck"},
	]
	for case: Dictionary in cases:
		if main != null and is_instance_valid(main):
			main.queue_free()
			await _ticks(2)
			Game.flow = GameFlow.new()
		await _fly()
		await _fly_course(float(case["leg_s"]), case["buoys"])
		assert_eq(api().noted(&"course"), case["rating"], "rated %s" % case["rating"])
		await wait_for("the instructor's remark in flight: %s" % case["line"],
				func() -> bool: return api().dialog.current != null and api().dialog.current.id == case["line"], 1500)
		assert_eq(api().step_name(), &"course", "said in flight, before the next lesson")
		assert_string_contains(api().dialog_book.line(&"course_exemplary").text, "White Star")
		assert_string_contains(api().dialog_book.line(&"course_buoy_destroyed").text, "rusty cargo ship")


# --- the tour and the gate ---------------------------------------------------------------------------------------------------


func test_the_tour_visits_its_stops_in_order() -> void:
	await _fly()
	await goto(&"tour")
	var want: Array = Script_.TOUR.map(func(stop: Dictionary) -> String: return stop["stop"])
	await wait_for("the first stop", func() -> bool: return main.tours.playing, 600)
	assert_true(main.controls_locked())
	assert_eq(main.camera_rig.mode, CameraRig.Mode.CINEMATIC)
	assert_false(main.tours.captions, "the tour's own captions are off for the tutorial")
	main.tours.point_started.connect(func(_point: String, _caption: String) -> void:
		assert_false(main.tours._caption.visible, "no caption over Control's line"))
	assert_false(main.tours._caption.visible)
	await wait_for("the instructor's line, which is what reads", func() -> bool: return _line() == &"tour_cobra", 300)
	assert_false(main.tours._caption.visible)
	await wait_for("the whole tour", func() -> bool: return api().step_name() == &"jumpgate", 20000)
	var seen: Array = main.tours.played.map(func(p: Dictionary) -> String: return p["point"])
	assert_eq(seen, want, "the Cobra bays, the docking bay, the command section, the grid and its heavy cannons")
	assert_eq(int(api().fact(&"tour_stops")), want.size())
	assert_false(main.controls_locked(), "the controls are back for the flight to the gate")
	assert_eq(api().waypoint_name, "JUMPGATE", "the gate is the tour's last stop, flown")


# --- the raid ----------------------------------------------------------------------------------------------------------------


func test_the_raid_comes_out_of_the_gate_then_off_the_carrier_and_the_whole_wing_launches_at_the_alarm() -> void:
	await _fly()
	await goto(&"raid")
	var gate: Jumpgate = main.gates.gate()
	assert_lt(main.ship.global_position.distance_to(gate.global_position), 9000.0, "the player came out of the gate")
	assert_lt(_ship("INSTRUCTOR").ship.global_position.distance_to(main.ship.global_position), 2000.0, "the instructor came too")
	assert_true((_ship("INSTRUCTOR").driver.brain as AiPilot).profile.fires, "and fights now")
	assert_eq(_starfuries(), ["INSTRUCTOR"], "two ships until the alarm")
	assert_true(journal_has("scramble alpha 11"), "the whole wing's launch is asked for as the alarm sounds")
	assert_false(main.controls_locked(), "in play: the player keeps the controls")
	assert_eq(api().checkpoint_data["step"], &"raid", "the checkpoint is taken as the alarm sounds")
	assert_eq(api().dialog.current.id, &"control_alarm")
	assert_eq(api().objective_state(&"defend"), ObjectiveBook.ACTIVE)
	await wait_for("six raiders through the vortex", func() -> bool: return api().alive("RAIDER 6"), 3000)
	await wait_for("the wing's launch", func() -> bool: return _starfuries().size() == 12, 7200)
	assert_eq(_starfuries(), ["ALPHA 10", "ALPHA 11", "ALPHA 12", "ALPHA 2", "ALPHA 3", "ALPHA 4", "ALPHA 5", "ALPHA 6", "ALPHA 7",
			"ALPHA 8", "ALPHA 9", "INSTRUCTOR"], "all eleven at the alarm: with the player, the wing of twelve")
	var own: Array = main.wings.player_wing().members().map(func(c: Combatant) -> String: return c.display_name)
	assert_eq(own, ["ALPHA 2", "ALPHA 3"], "the player's two wingmen take its flight's slots")
	assert_eq(main.wings.flights_of("ALPHA").size(), 4, "the other nine in three flights of their own")
	assert_false(main.controls_locked(), "the launch ran in play: the player kept the controls")
	assert_ne(main.camera_rig.mode, CameraRig.Mode.CINEMATIC, "and the view")
	assert_eq(api().step_name(), &"raid")
	assert_eq(api().dialog_book.line(&"alpha_2_launch").speaker, &"alpha_2", "the wingmen's first lines come at the alarm")
	for i: int in 6:
		var raider: Combatant = _ship("RAIDER %d" % (i + 1))
		assert_lt(raider.ship.global_position.distance_to(gate.global_position), 6000.0, "RAIDER %d came out of the gate" % (i + 1))
	assert_false(api().alive("RAIDER 7"), "the carrier's group is not here yet")
	await wait_for("the launch's end", func() -> bool: return not main.launches.is_launching("alpha"), 3600)
	var asked: int = _scrambles()
	main.mission.stage.facts._on_hit(_raider_bolt())
	await _ticks(600)
	assert_eq(_scrambles(), asked, "nothing launches at the raiders' first hit")
	assert_false(main.launches.is_launching("alpha"))
	assert_eq(_starfuries().size(), 12)
	assert_false(api().dialog_book.has_line(&"control_wing_launch"), "no line calls a later scramble")
	assert_true(run("mission skip").ok)
	await wait_for("the carrier's step", func() -> bool: return api().step_name() == &"defense" and not api().is_skipping(), 600)
	await wait_for("the strike carrier", func() -> bool: return api().fact(&"capitals_in_play") >= 1.0, 3000)
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.ACTIVE)
	var carrier: CapitalShip = main.mission.stage._actors["raider carrier"]
	assert_eq(carrier.carrier_class(), CarrierPool.STRIKE_CARRIER)
	assert_true(api().alive("RAIDER 14"), "eight more ride in on it")
	assert_gt(carrier.global_position.distance_to(gate.global_position), 20000.0, "on its own point, off the station")


# How many launches of the wing the script has asked for.
func _scrambles() -> int:
	return Array(api().journal).filter(func(entry: String) -> bool: return entry.begins_with("scramble")).size()


func _raider_bolt() -> HitInfo:
	var info := HitInfo.new()
	info.cause = HitInfo.CAUSE_BOLT
	info.faction = Factions.RAIDERS
	return info


# --- losing the player -------------------------------------------------------------------------------------------------------


func test_a_pilot_lost_before_the_first_checkpoint_gets_only_the_full_restart() -> void:
	await _fly()
	await goto(&"flight_checks")
	main.combatant.damageable.kill()
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, 2400)
	assert_false(bool(Game.flow.last_result["success"]))
	assert_eq(Game.flow.last_result["reason"], "player destroyed")
	var ids: Array = debrief().model.options().map(func(o: Dictionary) -> StringName: return o["id"])
	assert_eq(ids, [&"retry", &"mission_list"])
	assert_string_contains(run("retry checkpoint").text(), "no checkpoint")
	assert_eq(Game.career.rank, Career.UNASSIGNED, "a lost mission earns nothing")


func test_a_pilot_lost_after_the_alarm_may_restart_from_the_raid_with_the_course_result_kept() -> void:
	await _fly(9)
	api().note(&"course", TutorialRules.EXEMPLARY)
	await goto(&"raid")
	await _ticks(5)
	main.combatant.damageable.kill()
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, 2400)
	var options: Array[Dictionary] = debrief().model.options()
	var ids: Array = options.map(func(o: Dictionary) -> StringName: return o["id"])
	assert_eq(ids, [&"checkpoint", &"retry", &"mission_list"])
	assert_eq(options[0]["text"], "Restart from the raid's start")
	assert_eq(options[1]["text"], "Restart whole mission")
	Game.main_scene_path = Game.MAIN_SCENE
	assert_true(run("retry checkpoint").ok)
	assert_eq(int(Game.flow.request["seed"]), 9, "the same seed")
	await wait_for("Main after the loading screen", func() -> bool: return holder.get_child_count() == 1 and holder.get_child(0) is Main, 1800)
	main = holder.get_child(0) as Main
	await wait_for("the raid's start", func() -> bool: return main.mission != null and main.mission.api != null \
			and api().step_name() == &"raid" and not api().is_skipping(), 900)
	assert_eq(api().noted(&"course"), TutorialRules.EXEMPLARY, "the course result and its remark are kept")
	await wait_for("the alarm", func() -> bool: return api().dialog.current != null and api().dialog.current.id == &"control_alarm", 120)
	await wait_for("the controls", func() -> bool: return not main.controls_locked(), 900)
	assert_lt(main.ship.global_position.distance_to(main.gates.gate().global_position), 9000.0)
	assert_true(main.traffic.auto)
	assert_true(journal_has("scramble alpha 11"), "the wing launches again at the alarm")
	await wait_for("the wingmen", func() -> bool: return main.wings.player_wing().members().size() == 2, 3600)
	main.combatant.damageable.kill()
	await wait_for("the debrief again", func() -> bool: return debrief() != null, 2400)
	assert_true(run("retry").ok, "and the whole mission from the debrief")
	assert_false(Game.flow.request.has("checkpoint"), "a full restart carries no checkpoint")


# --- the qualification ---------------------------------------------------------------------------------------------------------


func test_an_exemplary_course_and_a_clean_raid_make_a_squadron_leader_at_once() -> void:
	await _fly()
	api().note(&"course", TutorialRules.EXEMPLARY)
	await goto(&"debrief")
	main.mission.stage.facts.counts[&"starfuries_lost"] = 1
	assert_true(run("mission skip").ok)
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, 1200)
	var notes: String = " | ".join(debrief().model.extra_lines)
	assert_string_contains(notes, "Assignment: Squadron leader")
	assert_string_contains(notes, "Raider carrier: escaped")
	assert_eq(Game.career.rank, Career.SQUADRON_LEADER)
	assert_eq(Game.career.course, TutorialRules.EXEMPLARY)
	assert_eq(CareerStore.load_file(career_file).rank, Career.SQUADRON_LEADER)


# --- a fought raid -----------------------------------------------------------------------------------------------------------


## The raid fought by the wing, the grid and an invulnerable player's flight until the raiders are down or gone and the
## carrier has left or died: it ends in the debrief by itself. A long fight, so a balance test (`run_tests.sh --balance`).
func test_a_fought_raid_ends_in_the_debrief() -> void:
	if BalanceTests.skip(self):
		return
	await _fly(21)
	DebugConsole.flags.invulnerable = true
	await goto(&"raid")
	await wait_for("the carrier's step", func() -> bool: return api().step_name() == &"defense", 6000)
	await wait_for("the debrief step", func() -> bool: return api().step_name() == &"debrief", 60000)
	assert_true(journal_has("scramble alpha 11"), "the wing launched at the alarm")
	var station: Station = main.far_props.station
	assert_true(station.has_power(), "Babylon 5 rides out the raid with power (M10-T65: it is destructible now)")
	var station_state: String = station.damage.describe()
	await wait_for("the debrief screen", func() -> bool: return debrief() != null, 6000)
	assert_true(bool(Game.flow.last_result["success"]))
	print("fought raid: %.0f s, %s; station %s" % [float(Game.flow.last_result["time_s"]), " | ".join(debrief().model.extra_lines),
			station_state])
