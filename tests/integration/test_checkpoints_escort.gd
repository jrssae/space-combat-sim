extends CivilianEscortCase
## The civilian escort restarted from each of its checkpoints: the world is as it was (ships, who was lost, the objectives, the
## time, the counters), and the mission plays on from there to its end. The checkpoint goes through its file each time, as it
## does when the game was closed in between.

const CHECKPOINTS: Dictionary = {&"breather_one": &"wave_one", &"breather_two": &"wave_two", &"last_leg": &"wave_three"}


# Flies to the checkpoint of `step`: a wingman and NAV ALPHA lost, the player and the civilian off the mission's own marks, some
# shots fired. Returns the checkpoint as the file has it.
func _reach(step: StringName) -> Dictionary:
	await _fly()
	DebugConsole.flags.invulnerable = true
	await goto(CHECKPOINTS[step])
	_wingman("ALPHA 3").damageable.kill()
	for buoy: NavBuoy in main.buoys:
		if buoy.display_name == "NAV ALPHA":
			buoy.damageable.kill()
	main.mission.recorder.tally.shots_fired = 40
	main.services.waves.credit.player_kills = 5
	api().world.time_s += 300.0
	await _ticks(3)
	assert_eq(api().objective_state(&"home"), ObjectiveBook.FAILED)
	main.wings.player_wing().order = AiContext.Order.FORM_ON_ME
	_civilian().damageable.invulnerable = true
	assert_true(run("mission skip").ok)
	assert_eq(api().step_name(), step)
	assert_eq(api().checkpoint_data["step"], step, "saved as the wave is down")
	var checkpoint: Dictionary = checkpoint_on_disk()
	assert_at_kept(main.ship, checkpoint["world"]["ships"]["player"], 60.0, "the player as the checkpoint is saved")
	assert_at_kept(_civilian().ship, checkpoint["world"]["ships"][MissionWorld.key(_civilian_name())], 60.0, "the civilian")
	return checkpoint


func _wingman(ship_name: String) -> Combatant:
	return main.mission.stage.combatant_of(ship_name)


func test_a_restart_from_each_checkpoint_puts_the_world_right_and_plays_to_the_end(
		step: StringName = use_parameters(CHECKPOINTS.keys())) -> void:
	var checkpoint: Dictionary = await _reach(step)
	var kept: Dictionary = checkpoint["world"]
	# The player and the civilian stood off the marks a skip would put them at.
	kept["ships"]["player"] = [900.0, 250.0, -31000.0, 1.0, 0.0, 0.0]
	var civilian_key: String = MissionWorld.key(_civilian_name())
	kept["ships"][civilian_key][0] = float(kept["ships"][civilian_key][0]) + 400.0
	await refly(checkpoint)
	DebugConsole.flags.invulnerable = true
	assert_eq(api().step_name(), step)
	assert_at_kept(main.ship, kept["ships"]["player"], 30.0, "the player is back")
	assert_lt((main.ship.linear_velocity - main.world.rest_velocity()).length(), 5.0, "at rest, so no restart ends on a rock")
	var at: Array = kept["ships"][civilian_key]
	assert_almost_eq(place_of(_civilian().ship).distance_to(Vector3(at[0], at[1], at[2])), 0.0, 60.0, "the civilian too")
	assert_true(api().alive("ALPHA 2"))
	assert_false(api().alive("ALPHA 3"), "the wingman lost is not back")
	assert_eq(main.wings.player_wing().members().size(), 1)
	assert_eq(main.wings.player_wing().order, AiContext.Order.FORM_ON_ME, "the wing keeps its order")
	assert_false(api().alive("NAV ALPHA"), "nor the buoy")
	assert_true(api().alive("NAV BETA"))
	assert_eq(api().objective_state(&"home"), ObjectiveBook.FAILED)
	assert_eq(api().objective_state(&"escort"), ObjectiveBook.ACTIVE)
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.ACTIVE)
	assert_eq(int(api().fact(&"starfuries_lost")), 1)
	assert_between(api().time_s(), float(kept["time_s"]), float(kept["time_s"]) + 1.0, "the time counts on")
	assert_gt(api().time_s(), 300.0)
	assert_eq(_alive(WAVE_ONE + WAVE_TWO + WAVE_THREE), 0, "no raider of a wave that was beaten")
	assert_eq(main.mission.recorder.report({})["shots_fired"], 40, "and so do the debrief's numbers")
	assert_eq(main.mission.recorder.report({})["kills"], 5)
	await _play_on()
	assert_ended(true)
	assert_eq(api().objective_state(&"home"), ObjectiveBook.FAILED, "still lost at the end")
	assert_false(Game.checkpoints.has(String(SCENARIO_ID)), "a mission won leaves nothing to continue")


# The rest of the mission as it is played, each wave shot down as it is out and the civilian brought to the mark it flies to.
func _play_on() -> void:
	var civilian: Combatant = _civilian()
	civilian.damageable.invulnerable = true
	var system: StringName = api().world.system_id
	var marks: Dictionary = {&"breather_one": MissionScriptClass.POINT_50, &"breather_two": MissionScriptClass.POINT_75,
			&"last_leg": MissionScriptClass.BETA_AT + Vector3(0.0, 0.0, 1500.0)}
	while not api().has_ended():
		var now: StringName = api().step_name()
		if marks.has(now):
			var mark: Vector3 = marks[now]
			main.mission.stage.place(_civilian_name(), UniversePos.new(mark.x, mark.y, mark.z, system))
		elif now != &"arrive":
			await _run_on(12.0, func() -> bool: return false)
			assert_true(run("kill all").ok)
		await _run_on(200.0, func() -> bool: return api().has_ended() or api().step_name() != now)
		if not api().has_ended() and api().step_name() == now:
			fail_test("stuck in %s" % now)
			return


func test_the_civilian_flies_on_from_where_it_was_not_from_the_start_of_its_route() -> void:
	var checkpoint: Dictionary = await _reach(&"breather_one")
	await refly(checkpoint)
	DebugConsole.flags.invulnerable = true
	var beta: UniversePos = _buoy_at("NAV BETA")
	var from_m: float = _at(_civilian()).distance_to(beta)
	await _run_on(60.0, func() -> bool: return false)
	assert_lt(_at(_civilian()).distance_to(beta), from_m - 1000.0, "on toward NAV BETA")


# A raid's carrier outlives its raiders for a while: it is back where it was, with its damage and its drive as far as it was, and
# it can still be destroyed for the optional objective.
func test_a_carrier_still_in_play_is_back_and_can_still_be_destroyed(
		at: Array = use_parameters([[&"wave_one", "RAIDER CARRIER 1"], [&"wave_three", "RAIDER CARRIER 3"]])) -> void:
	await _fly()
	DebugConsole.flags.invulnerable = true
	await goto(at[0])
	_civilian().damageable.invulnerable = true
	var run_out: CarrierRun = _carriers().runs()[0]
	await _run_on(90.0, func() -> bool: return run_out.state == CarrierRun.State.STANDOFF)
	var cap := run_out.carrier as CapitalShip
	CarrierJumpsConsole.hurt(cap, 0.2 * cap.damage.hull_max)
	var hull: float = cap.damage.hull_fraction()
	assert_between(hull, 0.5, 0.95, "hurt, and in play")
	var spine: float = cap.damage.sections[CarrierJumpsConsole.HURT_SECTION].hp
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		c.damageable.kill()
	var wave: StringName = at[0]
	await wait_for("the wave down", func() -> bool: return api().step_name() != wave, 6000)
	assert_true(api().alive(at[1]), "the carrier is still there")
	var carriers: Array = checkpoint_on_disk()["world"]["carriers"]
	assert_eq(carriers.size(), 1)
	assert_at_kept(cap, carriers[0]["at"], 60.0, "the carrier as the checkpoint is saved")
	await refly(checkpoint_on_disk())
	DebugConsole.flags.invulnerable = true
	assert_eq(_carriers().runs().size(), 1, "one carrier, not the one of a skipped wave beside it")
	var back := _carriers().runs()[0].carrier as CapitalShip
	assert_true(api().alive(at[1]), "it is an actor of the mission again")
	assert_eq(back.targetable.display_name, at[1])
	assert_at_kept(back, carriers[0]["at"], 60.0, "the carrier is back")
	assert_almost_eq(back.damage.hull_fraction(), hull, 0.01, "with its damage")
	assert_almost_eq(back.damageable.hull.fraction(), hull, 0.01)
	assert_almost_eq(back.damage.sections[CarrierJumpsConsole.HURT_SECTION].hp, spine, 1.0)
	assert_almost_eq(JumpCapability.recharge_left_s(back, SimClock.now()), float(carriers[0]["drive_left_s"]), 2.0, "its drive no fuller")
	assert_gt(float(carriers[0]["drive_left_s"]), 0.0)
	await _ticks(120)
	assert_eq(_carriers().runs()[0].state, CarrierRun.State.FLEEING)
	assert_gt(back.linear_velocity.length(), 0.5, "and it runs")
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.ACTIVE)
	assert_true(back.damageable.kill())
	await _ticks(5)
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.DONE, "destroyed after all")


# Saved, or not said: the line is the player's word that he can come back here.
func test_the_hud_says_nothing_when_the_checkpoint_could_not_be_written() -> void:
	await _fly()
	await goto(&"wave_one")
	Game.checkpoints_path = "user://no_such_folder/checkpoints.json"
	assert_true(run("mission skip").ok)
	await _ticks(2)
	assert_eq(api().checkpoint_data["step"], &"breather_one")
	var input := HudInput.new()
	main.mission.fill_hud_input(input)
	assert_eq(input.status_line, "")


# Every checkpoint reached stays on offer, whatever the mission is started from.
func test_each_checkpoint_reached_is_kept_and_an_earlier_one_loses_none() -> void:
	var steps: Callable = func() -> Array: return checkpoints_on_disk().map(CheckpointStore.step_of)
	await _fly()
	await goto(&"breather_one")
	await goto(&"breather_two")
	assert_eq(steps.call(), [&"breather_one", &"breather_two"])
	assert_true(api().shortened, "the console brought the run here")
	var second: Dictionary = checkpoint_on_disk(&"breather_two")
	await refly(checkpoint_on_disk(&"breather_one"))
	assert_eq(steps.call(), [&"breather_one", &"breather_two"], "from the first, the second is still there")
	assert_true(api().shortened, "and what goes on from its checkpoints is no fair win either")
	await refly({})
	await goto(&"breather_one")
	assert_eq(steps.call(), [&"breather_one", &"breather_two"], "and after a fresh start")
	assert_eq(checkpoint_on_disk(&"breather_two"), second, "as it was")


func test_the_hud_says_so_and_the_pause_menu_restarts_from_it() -> void:
	await _fly()
	await goto(&"wave_one")
	assert_eq(main.mission.checkpoint(), {})
	var ids: Callable = func() -> Array: return main.pause_menu.entries().map(func(e: Dictionary) -> StringName: return e["id"])
	assert_false((ids.call() as Array).has(&"checkpoint"), "no checkpoint, no entry")
	assert_true(run("mission skip").ok)
	await _ticks(2)
	var input := HudInput.new()
	main.mission.fill_hud_input(input)
	assert_eq(input.status_line, "CHECKPOINT SAVED")
	assert_eq(str(DebugConsole.registry.read("mission.checkpoint")["value"]), "breather_one")
	await _ticks(60 * 5)
	input = HudInput.new()
	main.mission.fill_hud_input(input)
	assert_eq(input.status_line, "", "for a moment")
	assert_eq((ids.call() as Array).slice(0, 3), [&"resume", &"checkpoint", &"restart"])
	assert_eq(main.pause_menu.entries()[1]["text"], "Restart from the end of the first wave")
	assert_eq(main.pause_menu.entries()[2]["text"], "Restart whole mission")
	Game.main_scene_path = Game.MAIN_SCENE
	main.pause_menu.open()
	(main.pause_menu.frame().current_page() as ChoiceListScreen).button_of(&"checkpoint").pressed.emit()
	(main.pause_menu.frame().current_page() as ConfirmScreen).confirmed.emit()
	await _await_main(&"breather_one")
	assert_eq(int(Game.flow.request["seed"]), 3, "the same run")


func test_a_mission_left_for_the_menu_continues_from_its_page() -> void:
	await _fly()
	await goto(&"breather_two")
	var left_at: Array = Game.checkpoints[String(SCENARIO_ID)].back()["checkpoint"]["world"]["ships"]["player"]
	Game.main_scene_path = Game.MAIN_SCENE
	Game.show_front_end()
	await wait_for("the front end", func() -> bool: return holder.get_child_count() == 1 and holder.get_child(0) is FrontEnd, 600)
	Game.checkpoints = CheckpointStore.load_file(checkpoints_file)  # as after the game was closed
	var front := holder.get_child(0) as FrontEnd
	(front.frame().current_page() as ChoiceListScreen).button_of(&"new_game").pressed.emit()
	await _ticks(2)
	var page := front.frame().current_page() as NewGameSelect
	page.button_of(SCENARIO_ID).pressed.emit()
	await _ticks(2)
	var where := front.frame().current_page() as MissionStartSelect
	assert_eq(where.button_of(&"from_breather_two").text, "Continue from the end of the second wave")
	where.button_of(&"from_breather_two").pressed.emit()
	await _await_main(&"breather_two")
	assert_almost_eq(place_of(main.ship).distance_to(Vector3(left_at[0], left_at[1], left_at[2])), 0.0, 60.0)


func _await_main(step: StringName) -> void:
	await wait_for("Main after the loading screen", func() -> bool: return holder.get_child_count() == 1 and holder.get_child(0) is Main, 1800)
	main = holder.get_child(0) as Main
	await wait_for("step %s" % step, func() -> bool: return main.mission != null and main.mission.api != null \
			and api().step_name() == step and not api().is_skipping(), 900)
	await _ticks(2)
