extends FighterSupportCase
## Fighter support from Babylon 5 for a player in a Starfury: a called wing comes, fights, and goes home in each of its three ways.

const FURY: StringName = &"starfury_aurora"


func test_it_fights_and_leaves_once_the_enemy_is_gone() -> void:
	if await _start(FURY):
		await _check_fight_and_leave()


func test_it_goes_home_when_sent() -> void:
	if await _start(FURY):
		await _check_sent_home()


func test_it_goes_home_when_the_player_jumps() -> void:
	if not await _start(FURY):
		return
	var gate: Jumpgate = main.gates.gate()
	main.ship.reset_to(Transform3D(Basis.looking_at(gate.global_basis * gate.departure_forward, gate.global_basis.y),
			gate.global_transform * Vector3(0.0, 0.0, -1800.0)))
	await _ticks(3)
	if not await _bring():
		return
	assert_true(main.ship.targeting.select_id(gate.targetable.get_instance_id()))
	assert_eq(main.gates.start_jump(gate), "")
	await _ticks(3)
	assert_false(support.is_with(WING))
	assert_eq(main.station_commands.last_line, "Beta Wing, return to Babylon 5. Your charge is jumping.")
	assert_false(_call_wing("delta"), "no new call")
	assert_eq(main.station_commands.last_line, "Negative. You are about to jump.")
	await _goes_home()


func test_never_his_own_wing_and_one_on_guard_comes_over() -> void:
	if not await _start(FURY):
		return
	assert_false(_call_wing("alpha"), "Alpha is the player's")
	assert_eq(main.station_commands.last_line, "Negative. That wing cannot be sent to you.")
	assert_eq(main.launches.launch_wing(WING, 6), "", "out on guard")
	assert_true(await _until(func() -> bool: return main.launches.launches.is_empty(), 90.0))
	assert_true(_call_wing())
	assert_eq(main.station_commands.last_line, "Beta Wing is on the way to you.")
	assert_true(main.launches.is_launching(WING), "the rest of it launches")
	assert_ne(main.wings.player_wing().name, "BETA", "the player's wing is still theirs")
	for c: Combatant in _flying():
		assert_eq(main.wings.player_wing().slot_of(c), -1 if main.wings.player_wing().slot_of(c) < 0 else 0, "no wingman of the player's")
	assert_true(await _until(func() -> bool: return _row() == "COVERING YOU", 240.0), "%s, %s, %s" % [_row(), main.station_commands.last_line, main.launches.wings.state(WING)])
	# The player takes its livery: it is theirs now, and its pilots take the wing orders.
	_pick_ship(main, FURY, "beta")
	await _ticks(5)
	assert_eq(main.station_commands.own_wing(), WING)
	assert_false(support.is_with(WING))
	assert_false(main.wings.player_wing().members().any(func(c: Combatant) -> bool: return WingBriefing.pilot_of(c).context.carrier_wing))


func test_a_menu_that_stops_the_game_takes_nobody_out_of_the_wing() -> void:
	if not await _start(FURY):
		return
	assert_true(_call_wing())
	await _ticks(10)
	get_tree().paused = true
	await _ticks(3)
	assert_eq(int(main.station_commands.wing_states()[1]["left"]), LaunchDirector.WING_SIZE, "counted while the game stands still")
	get_tree().paused = false
	await _ticks(3)
	assert_eq(_flying().size(), LaunchDirector.WING_SIZE)
	assert_eq(main.wings.flights_of(WING).map(func(w: Wing) -> int: return w.members().size()), [2, 2, 2, 2])
