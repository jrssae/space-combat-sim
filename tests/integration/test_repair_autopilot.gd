extends RepairAutopilotCase
## The autopilot to the repair berth is offered from 2 km on the hold that stops the other autopilots, gives the helm back on it, and ends
## with whatever ends the repairs.


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func test_it_is_offered_from_two_kilometers_and_given_back_on_the_same_hold() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	var abort: AutopilotAbort = main.autopilot_abort
	_wreck()
	assert_eq(abort.offered(), &"", "nothing before the request")
	assert_true(bool(main.station_commands.run(&"repairs")["ok"]))
	assert_string_contains(main.station_commands.last_line, "two kilometers")
	await _put(Vector3(-2300.0, 0.0, 0.0))
	assert_eq(abort.offered(), &"")
	assert_eq(abort.prompt_line(), "")
	assert_eq(repairs.hud_line(), "REPAIR BERTH: 2.3 KM, AUTOPILOT FROM 2 KM")
	assert_ne(_autopilot().take_hold(), "")
	await _put(Vector3(-1900.0, 0.0, 0.0))
	assert_eq(abort.offered(), AutopilotAbort.BERTH)
	assert_string_ends_with(abort.prompt_line(), ": AUTOPILOT TO THE BERTH")
	assert_eq(repairs.hud_line(), "REPAIR BERTH: 1.9 KM, STOP THERE")
	assert_false(main.services.autopilot_notice.flies())
	var assist: bool = main.ship.assist_on
	var aborts: int = abort.aborts
	for keyboard: bool in [false, true]:
		await _hold_x(keyboard)
		assert_true(_autopilot().flies(), "a full hold engages it, keyboard %s" % keyboard)
		assert_eq(abort.offered(), AutopilotAbort.BERTH_WAY)
		assert_string_ends_with(abort.prompt_line(), ": ABORT")
		assert_eq(main.services.autopilot_notice.text, AutopilotNotice.ENGAGED)
		assert_false(main.services.controls_locked(), "only the helm is taken")
		await _fly(5.0)
		assert_gt(_speed(), 5.0, "she is on her way")
		var fast: float = _speed()
		await _hold_x(keyboard)
		assert_false(_autopilot().flies(), "the hold gives the helm back")
		assert_eq(main.services.autopilot_notice.text, AutopilotNotice.RELEASED)
		assert_gt(_speed(), 0.3 * fast, "no stop from nowhere")
		await _fly(3.0)
		assert_false(_autopilot().flies(), "it does not engage again by itself")
		assert_eq(abort.offered(), AutopilotAbort.BERTH, "but is offered")
		await _put(Vector3(-1900.0, 0.0, 0.0))
	assert_eq(abort.aborts, aborts + 2, "starting it is no abort")
	assert_eq(main.ship.assist_on, assist)


func test_a_selected_jumpgate_goes_first() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	_wreck()
	assert_eq(repairs.ask(), &"repairs_come")
	await _put(Vector3(-1500.0, 0.0, 0.0))
	assert_eq(_autopilot().offered(), AutopilotAbort.BERTH)
	var mark: Targetable = repairs.mark.targetable
	mark.interaction = TargetInteraction.new(&"test", "JUMP", func() -> void: pass, func() -> bool: return true)
	await _ticks(2)
	assert_not_null(main.services.interactions.offer())
	assert_eq(_autopilot().offered(), &"")
	mark.interaction = null
	await _ticks(2)
	assert_eq(_autopilot().offered(), AutopilotAbort.BERTH)


func test_the_pilots_stick_does_nothing_until_the_helm_is_back() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _ask_and_come()
	assert_eq(_autopilot().take_hold(), "", "offered while they work too")
	assert_eq(main.autopilot_abort.offered(), AutopilotAbort.BERTH_HOLD)
	await _ticks(2)
	assert_string_ends_with(main.autopilot_abort.prompt_line(), ": RELEASE")
	_source().hold(InputAdapter.MAIN_LEFT)
	_source().hold(InputAdapter.MAIN_RIGHT)
	await _fly(6.0)
	assert_true(_working())
	assert_lt(_speed(), 1.0, "held still")
	await _hold_x()
	await _fly(6.0, _over)
	assert_eq(repairs.ended, &"repairs_left", "the pilot's own again")
	assert_eq(main.autopilot_abort.offered(), &"")


func test_each_end_of_the_repairs_ends_it() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _engaged()
	assert_eq(repairs.ask(), &"repairs_off")
	_assert_helm_is_back("called off")
	await _engaged()
	main.ship.reset_to(main.ship.global_transform.translated(Vector3(0.0, 30.0, 0.0)))
	await _ticks(60)
	assert_false(_autopilot().flies(), "moved by something else")
	assert_true(repairs.is_on())
	await _put(Vector3(-1500.0, 0.0, 0.0))
	assert_eq(_autopilot().take_hold(), "")
	_enemy()
	await _fly(2.0, _over)
	assert_eq(repairs.ended, &"repairs_aborted")
	_assert_helm_is_back("an enemy")


func test_a_lost_berth_and_another_ship_end_it() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _engaged()
	_pick_ship(main, &"starfury_aurora")
	await _ticks(3)
	_assert_helm_is_back("another ship")
	assert_true(_over())


func test_her_last_engine_lost_ends_it() -> void:
	if not await _start(&"isa_whitestar"):
		pending(NOT_BUILT)
		return
	_wreck()
	await _engaged()
	for engine: String in cap.damage.live_engines():
		cap.damage.hit_part(cap.damage.engine_sections[engine], 1e6)
	await _ticks(3)
	assert_eq(cap.damage.live_engines().size(), 0)
	_assert_helm_is_back("no engine")
	assert_eq(main.autopilot_abort.offered(), &"", "nor is it offered")
	if repairs.is_on():
		assert_eq(repairs.hud_line(), "AUTOPILOT OFF: NO ENGINE LEFT")


func _engaged() -> void:
	assert_eq(repairs.ask(), &"repairs_come")
	await _put(Vector3(-1500.0, 0.0, 0.0))
	assert_eq(_autopilot().take_hold(), "")
	await _ticks(5)
	assert_true(_autopilot().flies())


func _assert_helm_is_back(why: String) -> void:
	assert_false(_autopilot().flies(), why)
	assert_false(main.ship is FlownCapital and (main.ship as FlownCapital).helm_flies, why)
