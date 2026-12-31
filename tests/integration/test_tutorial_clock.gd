extends TutorialSteps
## The buoy course's clock: it starts as the first buoy is passed and is nowhere else, its mark goes from the best to good to slow with the
## limits the course is rated by, a buoy touched, however gently, strikes it and the rating with it, and at the end it holds its time.

var clock: MissionClock


func _start_course() -> void:
	await _fly()
	clock = api().clock
	await goto(&"course")
	await wait_for("the course", func() -> bool: return api().waypoint_name == "NAV 1", 1200)
	await _ticks(60)
	assert_false(clock.is_showing(), "not before the first buoy")
	assert_eq(_clock_text(), "")
	_pass_buoy(0)
	await _ticks(3)
	assert_true(clock.is_showing())


func _pass_buoy(i: int) -> void:
	_put_player(Script_.COURSE_AT[i] + Vector3(0.0, 120.0, 0.0))


# What the HUD is given for the clock.
func _clock_text() -> String:
	var hud: Hud = main.services.hud
	var input: HudInput = hud.input_provider.call() as HudInput
	if hud.extra_input.is_valid():
		hud.extra_input.call(input)
	hud.final_input.call(input)
	assert_eq(input.clock_mark, clock.mark() if input.clock_text != "" else &"")
	return input.clock_text


func test_it_runs_from_the_first_buoy_to_the_last_and_its_mark_follows_the_rating() -> void:
	await _start_course()
	var rules: TutorialRules = _grading()
	assert_eq(clock.mark(), MissionClock.BEST)
	assert_eq(_clock_text(), clock.text())
	api().world.time_s += rules.exemplary_time_s()
	await _ticks(1)
	assert_eq(clock.mark(), MissionClock.GOOD)
	api().world.time_s += rules.par_time_s() - rules.exemplary_time_s()
	await _ticks(1)
	assert_eq(clock.mark(), MissionClock.SLOW)
	for i: int in range(1, Script_.COURSE_AT.size()):
		_pass_buoy(i)
		await _ticks(3)
	var end: String = clock.text()
	await _ticks(60)
	assert_eq(clock.text(), end, "the time stands")
	assert_eq(_clock_text(), end)
	assert_eq(clock.mark(), MissionClock.SLOW)
	await wait_for("the rating", func() -> bool: return api().noted(&"course") != null, 300)
	assert_eq(api().noted(&"course"), TutorialRules.BELOW_PAR)
	assert_almost_eq(float(api().noted(&"course_time_s")), clock.time_s(), 0.06, "the time rated is the time shown")
	await _ticks(roundi(MissionClock.HOLD_S * 60.0))
	assert_eq(_clock_text(), "", "gone a few seconds later")


func test_a_buoy_touched_and_left_whole_strikes_the_clock_and_the_rating() -> void:
	await _start_course()
	var buoy: NavBuoy = main.services.buoys[1]
	var hull: float = main.combatant.damageable.hull.fraction()
	main.ship.linear_velocity = main.world.rest_velocity()
	main.ship.global_position = buoy.global_position + Vector3(0.0, 0.0, 30.0)
	for _i: int in 600:
		if clock.struck:
			break
		main.ship.linear_velocity = buoy.velocity + Vector3(0.0, 0.0, -4.0)  # a nudge
		await _ticks(1)
	assert_true(clock.struck, "the touch counts")
	assert_eq(clock.mark(), MissionClock.STRUCK)
	assert_true(buoy.visible and buoy.damageable.hull.fraction() > 0.0, "the buoy is still there")
	assert_almost_eq(main.combatant.damageable.hull.fraction(), hull, 0.05)
	assert_eq(api().fact(&"buoys_lost"), 0.0)
	for i: int in range(1, Script_.COURSE_AT.size()):
		_pass_buoy(i)
		await _ticks(3)
		api().world.time_s += 5.0
	await wait_for("the rating", func() -> bool: return api().noted(&"course") != null, 300)
	assert_eq(api().noted(&"course"), TutorialRules.BUOY_STRUCK, "fast, but it says what the mark says")


func test_a_buoy_shot_strikes_it_as_well_and_a_skip_takes_it_off() -> void:
	await _start_course()
	api().world.time_s += 1.0
	main.mission.stage.facts.counts[&"buoys_lost"] += 1
	await _ticks(2)
	assert_eq(clock.mark(), MissionClock.STRUCK)
	assert_true(run("mission skip").ok)
	await _ticks(3)
	assert_false(clock.is_showing(), "nothing of it in the next step")
