extends FighterSupportCase
## Fighter support from Babylon 5 for a player in a capital ship: a called wing comes, fights, and goes home in each of its three ways,
## also from beyond the docking range.

const OMEGA: StringName = &"ea_omega"


func test_it_fights_and_leaves_once_the_enemy_is_gone() -> void:
	if await _start(OMEGA):
		await _check_fight_and_leave()


func test_it_goes_home_when_sent() -> void:
	if await _start(OMEGA):
		await _check_sent_home()


func test_it_goes_home_when_the_ship_jumps() -> void:
	if not await _start(OMEGA, 32000.0) or not await _bring():
		return
	assert_true(main.own_ship.order_jump(CapitalPage.JUMP_OPEN), main.own_ship.notice_text())
	await _ticks(5)
	assert_false(support.is_with(WING))
	assert_eq(main.station_commands.last_line, "Beta Wing, return to Babylon 5. Your charge is jumping.")
	await _goes_home()


func test_it_comes_and_goes_from_beyond_the_docking_range() -> void:
	if not await _start(OMEGA, 80000.0) or not await _bring():
		return
	assert_true(_call_wing())
	await _ticks(60)
	assert_eq(_row(), "GOING HOME", "too far off to dock yet")
	assert_true(await _until(func() -> bool: return _flying().is_empty(), 200.0), "near enough in the end")
	assert_true(await _until(func() -> bool: return _row().begins_with("RECALLED "), 1.0), _row())


# A fight far out: the way home is flown fast, and every one of the twelve docks.
func test_the_whole_wing_docks_from_far_out() -> void:
	if not await _start(OMEGA, 45000.0) or not await _bring():
		return
	assert_true(_call_wing())
	var called_s: float = SimClock.now()
	await _all_dock(LaunchDirector.WING_SIZE, 360.0)
	gut.p("all home %.0f s after the call from 45 km" % (SimClock.now() - called_s))


# One that is beyond the docking range keeps nobody else from docking, and docks itself once it is back.
func test_a_straggler_holds_nobody_up() -> void:
	if not await _start(OMEGA) or not await _bring():
		return
	var late: Combatant = _flying()[5]
	var bay: Vector3 = main.station_commands.station().docking_bay.global_position
	late.ship.reset_to(Transform3D(late.ship.global_basis, bay + bay.direction_to(late.ship.global_position) * 75000.0))
	await _ticks(2)
	assert_true(_call_wing())
	assert_true(await _until(func() -> bool: return _flying().size() == 1, 5.0), "%d do not dock yet" % _flying().size())
	assert_same(_flying()[0], late)
	assert_true(await _until(func() -> bool: return _row() == "RECALLED 0 OF 11", 2.0), _row())
	await _all_dock(LaunchDirector.WING_SIZE, 420.0)
