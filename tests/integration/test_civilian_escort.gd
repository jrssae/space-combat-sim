extends CivilianEscortCase
## Civilian escort, the opening: the front end lists it and starts it, `play` loads it into its cinematic intro, holding
## the skip key passes the opening, the hull bar, and how the waves are spaced.


# --- from the menu ---------------------------------------------------------------------------------------------------------


func test_the_front_end_lists_the_escort_with_its_briefing_and_starts_it_on_a_fresh_seed() -> void:
	var game := RecordingGame.new()
	autofree(game)
	var front: FrontEnd = FrontEndScene.instantiate() as FrontEnd
	front.game = game
	add_child_autofree(front)
	await wait_process_frames(2)
	(front.frame().current_page() as ChoiceListScreen).button_of(&"new_game").pressed.emit()
	await wait_process_frames(2)
	var page: NewGameSelect = front.frame().current_page() as NewGameSelect
	assert_not_null(page)
	assert_has(page.option_ids(), SCENARIO_ID)
	assert_does_not_have(page.option_ids(), &"buoy_defense", "Buoy defense is gone (Q36)")
	page.button_of(SCENARIO_ID).grab_focus()
	await wait_process_frames(2)
	var shown: String = front.frame().detail_text()
	assert_true(shown.begins_with("Civilian escort"))
	assert_string_contains(shown, "NAV BETA", "the briefing shows under the list")
	page.button_of(SCENARIO_ID).pressed.emit()
	assert_eq(game.played.size(), 1)
	assert_eq(game.played[0]["scenario_id"], SCENARIO_ID)
	assert_gt(int(game.played[0]["seed"]), 0, "a seed of its own, so the civilian varies")


func test_play_loads_it_into_the_cinematic_intro_with_the_drawn_civilian() -> void:
	Game.main_scene_path = Game.MAIN_SCENE
	assert_true(run("play civilian_escort 11").ok)
	await wait_for("Main after the loading screen", func() -> bool: return holder.get_child_count() == 1 and holder.get_child(0) is Main, 1200)
	main = holder.get_child(0) as Main
	await _ticks(2)
	assert_eq(main.mission.state_name(), "running")
	assert_eq(api().step_name(), &"intro")
	assert_eq(main.camera_rig.mode, CameraRig.Mode.CINEMATIC)
	assert_eq(_shot_id(), &"departure", "it opens on the civilian at NAV ALPHA")
	assert_true(main.controls_locked())
	var civilian: Combatant = _civilian()
	assert_not_null(civilian)
	assert_eq(civilian.display_name, _civilian_name())
	assert_eq(main.ships.pool_size(main.ships.type_of(civilian)), 1, "only the drawn hull is pooled")
	for type: StringName in ShipCatalog.civilian_types():
		if type != main.ships.type_of(civilian):
			assert_eq(main.ships.pool_size(type), 0, "no %s pooled" % type)


## D89 (M8-T23): the escort flies in its own system, Gamma Leporis: its ships are spawned there, with no station, no nebula
## and no home dock for anyone, round the ice world rather than Epsilon III.
func test_it_runs_in_gamma_leporis_with_no_station_no_nebula_and_no_home_dock() -> void:
	await _fly()
	assert_eq(main.star_system.system.id, &"gamma_leporis")
	assert_true(main.star_system.system.is_valid(), "; ".join(main.star_system.system.errors))
	assert_false(main.star_system.system.has_id(&"babylon5"))
	assert_true(main.star_system.system.has_id(&"gamma_leporis_ii"))
	assert_eq(main.world.origin.system_id, &"gamma_leporis")
	assert_eq(main.world.to_universe(main.ship.global_position).system_id, &"gamma_leporis")
	assert_not_null(_civilian(), "the civilian is spawned in the new system")
	assert_eq(_at(_civilian()).system_id, &"gamma_leporis")
	assert_true(main.far_props.station == null or not is_instance_valid(main.far_props.station), "no Babylon 5 here")
	assert_false(main.space_environment._nebula_shown, "the sky has no nebula")
	var wing: Wing = main.wings.player_wing()
	assert_eq(wing.members().size(), 2, "ALPHA 2 and ALPHA 3 fly with the player")
	for c: Combatant in [main.combatant] + wing.members():
		assert_eq(c.home, &"", "%s has no home dock" % c.display_name)
		assert_null(main.docking.home_dock(c))


# --- the intro and the hand-over -----------------------------------------------------------------------------------------


func test_the_intro_hands_over_with_the_objectives_and_the_civilian_marked() -> void:
	await _fly()
	await wait_for("the wing's fly-past", func() -> bool: return _shot_id() == &"wing", 900)
	assert_true(main.mission.comms.is_showing(), "the civilian hails over the fly-past")
	assert_string_contains(api().dialog.current.text, _civilian_name(), "the line names the drawn ship")
	await wait_for("the hand-over", func() -> bool: return not api().controls_locked, 2400)
	assert_eq(api().objective_state(&"escort"), ObjectiveBook.ACTIVE)
	assert_eq(api().objective_state(&"home"), ObjectiveBook.ACTIVE)
	assert_eq(api().waypoint_name, _civilian_name())
	assert_true(main.hud.visible)


# --- skipping the opening and the civilian's hull bar (M7-T54) ----------------------------------------------------------


func test_holding_x_on_the_pad_skips_the_opening_and_a_tap_does_not() -> void:
	await _fly()
	await wait_for("the first shot", func() -> bool: return _shot_id() == &"departure", 120)
	await _ticks(2)
	assert_true(main.mission.opening_skip_offered(), "offered while the intro plays")
	assert_eq(main.mission.skip_prompt.text, SkipPrompt.prompt_text(main.services.control_mark(InputAdapter.AUTOTRACK)))
	assert_string_contains(main.mission.skip_prompt.text, "SKIP")
	assert_string_contains(DebugConsole.registry.execute("get mission.opening_skip")[0].lines[0], "true")
	source.hold(InputAdapter.AUTOTRACK)
	await _ticks(6)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_eq(api().step_name(), &"intro", "a tap skips nothing")
	source.hold(InputAdapter.AUTOTRACK)
	await wait_for("the hold's bar", func() -> bool: return main.mission.skip_prompt.progress > 0.0, 60)
	assert_true(api().controls_locked, "still the opening while the bar fills")
	await wait_for("the hand-over", func() -> bool: return not api().controls_locked, 150)
	source.release(InputAdapter.AUTOTRACK)
	assert_eq(api().step_name(), &"depart", "the intro and the briefing are skipped")
	assert_true(journal_has("skip opening to depart"))
	assert_eq(api().objective_state(&"escort"), ObjectiveBook.ACTIVE)
	assert_eq(api().waypoint_name, _civilian_name())
	await _ticks(2)
	assert_false(main.camera_rig.is_playing_shot(), "the shot is cut")
	assert_true(main.hud.visible, "the HUD is back")
	assert_eq(main.mission.skip_prompt.text, "", "the prompt goes")
	assert_false(main.mission.opening_skip_offered())
	assert_string_contains(DebugConsole.registry.execute("get mission.opening_skip")[0].lines[0], "false")


# Council round 1 (O5): the hold that skips the opening runs no interaction of a target that offers one.
func test_the_hold_that_skips_the_opening_runs_no_interaction() -> void:
	await _fly()
	await wait_for("the first shot", func() -> bool: return _shot_id() == &"departure", 120)
	var civilian: Combatant = _civilian()
	var ran: Array[int] = [0]
	civilian.targetable.interaction = TargetInteraction.new(&"dock", "DOCK", func() -> String:
		ran[0] += 1
		return "")
	assert_true(main.ship.targeting.select_id(civilian.targetable.get_instance_id()), "(a target that offers an interaction)")
	source.hold(InputAdapter.AUTOTRACK)
	await wait_for("the hand-over", func() -> bool: return not api().controls_locked, 150)
	await _ticks(2)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_eq(api().step_name(), &"depart", "(the opening is skipped)")
	assert_eq(ran[0], 0, "the same hold runs nothing")
	assert_eq(main.interactions.runs, 0)


func test_holding_the_keyboards_auto_track_key_skips_the_opening_too() -> void:
	var keys := GodotInputSource.new()
	keys.keyboard_mouse_enabled = true
	await _fly(3, keys)
	await wait_for("the first shot", func() -> bool: return _shot_id() == &"departure", 120)
	_shift(true)
	await wait_for("the hand-over", func() -> bool: return not api().controls_locked, 200)
	_shift(false)
	assert_eq(api().step_name(), &"depart", "Tab held skips it as X does (keyboard parity)")


func test_the_hud_shows_the_civilians_name_and_hull_as_a_bar() -> void:
	await _fly()
	assert_true(run("mission goto depart").ok)
	await _ticks(3)
	var civilian: Combatant = _civilian()
	civilian.damageable.hull.hp = civilian.damageable.hull.max_hp * 0.6
	await wait_for("the hull bar", func() -> bool: return main.hud.frame.escort_rows.size() == 1, 30)
	await _ticks(2)
	var row: HudLayout.RosterRow = main.hud.frame.escort_rows[0]
	assert_eq(row.text, "%s  60%%" % _civilian_name().to_upper())
	assert_almost_eq(row.hull, 0.6, 0.01)
	assert_has(main.hud.painted_items(), HudSurface.ESCORT)
	assert_string_contains(DebugConsole.registry.execute("get mission.hull_bars")[0].lines[0], "60%")
	assert_true(civilian.damageable.kill())
	await _ticks(3)
	assert_string_ends_with(main.hud.frame.escort_rows[0].text, "LOST")


func _shift(pressed: bool) -> void:
	var event := InputEventKey.new()
	event.physical_keycode = KEY_TAB
	event.keycode = KEY_TAB
	event.pressed = pressed
	Input.parse_input_event(event)
	Input.flush_buffered_events()


# --- the waves' spacing (M7-T54) -----------------------------------------------------------------------------------------


func test_a_wave_waits_for_the_last_to_be_down_and_then_a_breather() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	_civilian().damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	var past := UniversePos.new(MissionScriptClass.POINT_75.x, 0.0, MissionScriptClass.POINT_75.z, api().world.system_id)
	main.mission.stage.place(_civilian_name(), past)  # past the next wave's mark while wave one still flies
	var scale_backup: float = Engine.time_scale
	Engine.time_scale = 4.0
	await _ticks(60 * 5 / 4)
	assert_eq(api().step_name(), &"wave_one", "wave two waits while wave one is up")
	assert_true(run("kill all").ok)
	var down_s: float = api().time_s()
	await wait_for("wave two", func() -> bool: return journal_has("spawn %s raider_fighter" % WAVE_TWO[0]),
			roundi(60.0 * (MissionScriptClass.WAVE_TWO_BREATHER_S + 15.0) / 4.0))
	Engine.time_scale = scale_backup
	# The breather counts from when the step sees the wave down, after its lines.
	assert_between(api().time_s() - down_s, MissionScriptClass.WAVE_TWO_BREATHER_S, MissionScriptClass.WAVE_TWO_BREATHER_S + 10.0,
			"a breather after wave one is down")
	assert_eq(api().step_name(), &"wave_two")


func test_a_civilian_back_from_a_detour_still_brings_the_next_wave() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_true(run("kill all").ok)
	# Two kilometres off the line, level with the 50 % point: a point trigger of 1 km would never see it.
	var aside := UniversePos.new(2000.0, 0.0, MissionScriptClass.POINT_50.z - 200.0, api().world.system_id)
	main.mission.stage.place(_civilian_name(), aside)
	var scale_backup: float = Engine.time_scale
	Engine.time_scale = 4.0
	await wait_for("wave two", func() -> bool: return api().step_name() == &"wave_two",
			roundi(60.0 * (MissionScriptClass.WAVE_TWO_BREATHER_S + 15.0) / 4.0))
	Engine.time_scale = scale_backup


func test_the_waves_and_the_arrival_do_not_need_nav_beta_in_one_piece() -> void:
	# M8-T08: a stray bolt took the buoy in a long fight beside it, and the mission waited on the buoy for ever.
	DebugConsole.flags.invulnerable = true
	await _fly()
	_civilian().damageable.invulnerable = true
	for buoy: NavBuoy in main.buoys:
		if buoy.display_name == "NAV BETA":
			buoy.set_destroyed(true)
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_false(api().alive("NAV BETA"), "the buoy is gone")
	assert_true(run("kill all").ok)
	var beta: Vector3 = MissionScriptClass.BETA_AT
	main.mission.stage.place(_civilian_name(), UniversePos.new(beta.x + 600.0, beta.y, beta.z + 600.0, api().world.system_id))
	var limit_s: float = MissionScriptClass.WAVE_TWO_BREATHER_S + 20.0
	await _run_on(limit_s, func() -> bool: return api().step_name() == &"wave_two")
	assert_eq(api().step_name(), &"wave_two", "the next wave comes by the civilian's place")
	await _ticks(2)
	assert_true(run("kill all").ok)
	await _run_on(limit_s, func() -> bool: return api().step_name() == &"wave_three")
	assert_eq(api().step_name(), &"wave_three", "and the last")
	await _ticks(2)
	assert_true(run("kill all").ok)
	await _run_on(60.0, func() -> bool: return api().world.line_finished(&"civilian_nearly_there"))
	await _ticks(2)
	assert_true(api().world.line_finished(&"civilian_nearly_there"), "past the wave's lines, it waits for the arrival")
	assert_false(api().watched().has("nav beta"), "the arrival waits on the civilian's route, not on the buoy: %s" % str(api().watched()))
