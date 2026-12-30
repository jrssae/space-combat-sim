extends CivilianEscortCase
## Civilian escort, the waves: the play-test band, the carriers that bring each wave, success and both failures by console,
## the civilian fleeing and resuming, a skipped wave, the pools and the buoys.


# --- what a play-test found ---------------------------------------------------------------------------------------------


func test_nav_beta_is_listed_with_the_escort_objective() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	assert_true(run("mission goto depart").ok)
	await _ticks(2)
	assert_eq(api().objective_state(&"escort"), ObjectiveBook.ACTIVE)
	assert_eq(api().book.subject(&"escort")["leads"], PackedStringArray([_civilian_name(), "NAV BETA"]),
			"the escort leads to the ship and to NAV BETA")
	var listed: Dictionary = {}
	for entry: Dictionary in main.services.objectives.targets():
		listed[String(entry["label"])] = entry
	assert_true(listed.has("NAV BETA"), "the target menu's objectives list NAV BETA from the hand-over: %s" % str(listed.keys()))
	assert_ne(int((listed.get("NAV BETA", {}) as Dictionary).get("target_id", 0)), 0, "as the buoy itself, to pick for a waypoint")


func test_a_civilian_taken_from_its_routes_end_flies_back_and_stops_there() -> void:
	# It arrived, a raid chased it off, and it idled where the chase ended, kilometres short, for the rest of the carrier_run. Its
	# route ends just past the 75 % mark until the last wave comes, so that is where it holds here.
	DebugConsole.flags.invulnerable = true
	await _fly()
	var civilian: Combatant = _civilian()
	civilian.damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_true(journal_has("hold_route_end %s" % _civilian_name()), "the script asks it to hold its route's end")
	# The wave stays up, out of the way, so no later one comes while this watches the civilian: one raider is left, far off
	# and pilotless, and its carrier does not call it home.
	var carrier_run: CarrierRun = _carriers().runs()[0]
	await _run_on(60.0, func() -> bool: return carrier_run.state == CarrierRun.State.STANDOFF)
	_park_the_wave(carrier_run, WAVE_ONE[0])
	var path := (civilian.driver.brain as AiPilot).behaviour(&"follow_path") as BehaviourFollowPath
	assert_eq(path.index, 1, "past the 25 % point, bound for the end of its route")
	var system: StringName = api().world.system_id
	var mark: Vector3 = MissionScriptClass.HOLD_AT
	var end := UniversePos.new(mark.x, mark.y, mark.z, system)
	main.mission.stage.place(_civilian_name(), UniversePos.new(mark.x, mark.y, mark.z + 300.0, system))
	await _run_on(120.0, func() -> bool: return api().world.route_done(_civilian_name()), LONG_FLIGHT_SPEED)
	assert_true(api().world.route_done(_civilian_name()), "it flies its route to the end")
	for away: Vector3 in [Vector3(300.0, 0.0, 4000.0), Vector3(-200.0, 100.0, -2500.0)]:
		main.mission.stage.place(_civilian_name(), UniversePos.new(mark.x + away.x, mark.y + away.y, mark.z + away.z, system))
		civilian.ship.linear_velocity = main.world.rest_velocity()
		var from_m: float = _at(civilian).distance_to(end)
		await _run_on(25.0, func() -> bool: return false, LONG_FLIGHT_SPEED)
		assert_lt(_at(civilian).distance_to(end), from_m - 150.0, "taken %.0f m away, it is on its way back" % from_m)
		assert_eq(_behaviour(civilian), "follow_path")
		await _run_on(400.0, func() -> bool: return _at(civilian).distance_to(end) < MissionStage.HOLD_END_M \
				and (civilian.ship.linear_velocity - main.world.rest_velocity()).length() < 2.0, LONG_FLIGHT_SPEED)
		assert_lt(_at(civilian).distance_to(end), MissionStage.HOLD_END_M, "and it stops at its route's end")
		await _run_on(30.0, func() -> bool: return false, LONG_FLIGHT_SPEED)
		assert_lt(_at(civilian).distance_to(end), MissionStage.HOLD_END_M, "where it stays")
	assert_eq(api().step_name(), &"wave_one", "the wave was up all the while")


# Leaves one raider of the wave `carrier_run` brought, far off and pilotless, and its carrier not calling it home: the wave stays up
# and out of the way, so no later wave comes while a test watches the civilian. Returns that raider.
func _park_the_wave(carrier_run: CarrierRun, keep: String) -> Combatant:
	carrier_run.options["recall_left"] = 0
	var kept: Combatant = null
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if c.display_name != keep:
			c.damageable.kill()
			continue
		c.driver.brain = null
		c.damageable.invulnerable = true
		c.ship.global_position += Vector3(0.0, 90000.0, 0.0)
		kept = c
	return kept


func test_the_civilian_waits_in_the_third_field_until_the_last_wave_comes() -> void:
	# A play-test found it at NAV BETA before the second wave was beaten. Its route now ends at the
	# 75 % mark; the last leg is flown only once the third wave has jumped in, however slow the player or fast the civilian.
	DebugConsole.flags.invulnerable = true
	await _fly()
	var civilian: Combatant = _civilian()
	civilian.damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	var path := (civilian.driver.brain as AiPilot).behaviour(&"follow_path") as BehaviourFollowPath
	await _run_on(20.0, func() -> bool: return path.index >= 1)  # past its route's first point before the next skip moves it
	assert_true(run("mission goto wave_two").ok)
	await _ticks(2)
	var carrier_run: CarrierRun = _carriers().runs()[-1]
	await _run_on(60.0, func() -> bool: return carrier_run.state == CarrierRun.State.STANDOFF)
	var last: Combatant = _park_the_wave(carrier_run, WAVE_TWO[0])
	var system: StringName = api().world.system_id
	var mark: Vector3 = MissionScriptClass.HOLD_AT
	var hold := UniversePos.new(mark.x, mark.y, mark.z, system)
	main.mission.stage.place(_civilian_name(), UniversePos.new(mark.x, mark.y, mark.z + 400.0, system))
	await _run_on(60.0, func() -> bool: return api().world.route_done(_civilian_name()))
	await _run_on(240.0, func() -> bool: return _at(civilian).distance_to(hold) < MissionStage.HOLD_END_M \
			and (civilian.ship.linear_velocity - main.world.rest_velocity()).length() < 2.0)
	await _run_on(30.0, func() -> bool: return false)
	assert_eq(api().step_name(), &"wave_two", "the second wave is still up")
	assert_lt(_at(civilian).distance_to(hold), MissionStage.HOLD_END_M, "it waits just past the 75 % mark, in the third field")
	assert_gt(_at(civilian).distance_to(_buoy_at("NAV BETA")), 10000.0, "a long way short of NAV BETA")
	assert_false(journal_has("fly_route %s %s" % [_civilian_name(), MissionScriptClass.LAST_LEG]))
	last.damageable.invulnerable = false
	last.damageable.kill()
	await _run_on(MissionScriptClass.BREATHER_S + 20.0, func() -> bool: return api().step_name() == &"wave_three")
	assert_eq(api().step_name(), &"wave_three", "the second wave down, the third jumps in")
	assert_true(journal_has("fly_route %s %s" % [_civilian_name(), MissionScriptClass.LAST_LEG]), "and only now it is sent on")
	await _ticks(2)
	assert_true(run("kill all").ok)
	var from_m: float = _at(civilian).distance_to(_buoy_at("NAV BETA"))
	await _run_on(60.0, func() -> bool: return false)
	assert_lt(_at(civilian).distance_to(_buoy_at("NAV BETA")), from_m - 1500.0, "it runs the last leg for NAV BETA")
	assert_false(api().has_ended(), "not there yet")


func test_every_actor_a_shot_names_is_in_play_from_the_start() -> void:
	await _fly()
	for shot_id: StringName in api().cinematics:
		var shot: CinematicShot = api().cinematics[shot_id]
		for key: CinematicShot.Frame in shot.keys:
			for point: CinematicShot.Point in [key.position, key.look_at]:
				if not point.actor.is_empty():
					assert_not_null(main.mission.stage.actor_pose(point.actor), "%s names %s" % [shot_id, point.actor])


func test_a_wave_rides_in_docked_on_a_strike_carrier_and_is_launched() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	_civilian().damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_eq(_carriers().runs().size(), 1, "one carrier brings the wave")
	var carrier_run: CarrierRun = _carriers().runs()[0]
	var cap := carrier_run.carrier as CapitalShip
	assert_eq(cap.carrier_class(), CarrierPool.STRIKE_CARRIER)
	assert_eq(cap.targetable.display_name, "RAIDER CARRIER 1", "named by the wave's data")
	assert_eq(cap.pads.docked_count(), 6, "its six raiders ride in on its cradles (Q6)")
	assert_eq(_alive(WAVE_ONE), 6, "and count as in play while they do")
	assert_true(api().alive("RAIDER CARRIER 1"), "the carrier is an actor of the mission")
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.ACTIVE, "destroying a carrier is offered")
	await _run_on(60.0, func() -> bool: return carrier_run.state == CarrierRun.State.STANDOFF)
	assert_eq(carrier_run.state, CarrierRun.State.STANDOFF, "clear of its point it launches them and hangs back")
	assert_eq(cap.pads.launches, 6)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		assert_true(c.ship.is_visible_in_tree(), "%s is launched" % c.display_name)
		assert_false(c.ship.has_meta(CarrierJumps.RIDING_META))
	assert_eq(_alive(WAVE_ONE), 6)
	assert_gt(_at(_civilian()).distance_to(main.world.to_universe(cap.global_position)), 5000.0, "the carrier stays well back")
	await _run_on(60.0, func() -> bool: return journal_has("say control_carrier"))
	assert_true(journal_has("say control_carrier"), "Control's line for the carrier")


func test_the_objectives_carriers_are_the_waves_carriers() -> void:
	var listed: Array = []
	for objective: Dictionary in (JSON.parse_string(FileAccess.get_file_as_string(MISSION_PATH)) as Dictionary)["mission"]["objectives"]:
		if String(objective["id"]) == String(MissionScriptClass.CARRIER_OBJECTIVE):
			listed = objective["success"]["names"]
			assert_false(bool(objective["primary"]), "optional")
			assert_false(bool(objective["success"]["all"]), "any one of them")
	var named: Array = []
	for wave: Dictionary in MissionScriptClass.WAVES:
		named.append(wave["carrier"]["name"])
		assert_eq(wave["carrier"]["arrival"], "docked", "every wave rides in docked (Q6)")
	assert_eq(listed, named)


func test_destroying_a_carrier_is_the_optional_objective() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	_civilian().damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	var carrier_run: CarrierRun = _carriers().runs()[0]
	await _run_on(60.0, func() -> bool: return carrier_run.state == CarrierRun.State.STANDOFF)
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.ACTIVE)
	# Its death blast (a modest one, scaled to the strike carrier) takes the raiders near it; those out of its reach
	# fight on, and the blast is small enough that some always are.
	var blast: BlastSpec = DestructionDirector.capital_blast(carrier_run.carrier, carrier_run.carrier.global_transform)[0]
	# A raider is only 60 points: a launched wave still hovering within 100 m of its carrier dies with it, so the carrier
	# is killed once the raiders have headed for the civilian and most are clear of the blast.
	var clear_m: float = blast.radius_m + 100.0
	await _run_on(60.0, func() -> bool:
		var clear: int = 0
		for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
			if WAVE_ONE.has(c.display_name) and c.ship.global_position.distance_to(carrier_run.carrier.global_position) > clear_m:
				clear += 1
		return clear >= 4)
	var raider_hp: float = float(CapitalData.hull_entry("raider_fighter").get("hull", 60.0))
	var out_of_reach: Array[Combatant] = []
	var at_risk: int = 0
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if not WAVE_ONE.has(c.display_name):
			continue
		var d: float = c.ship.global_position.distance_to(carrier_run.carrier.global_position)
		if blast.damage_at(maxf(d - 30.0, 0.0)) < raider_hp * 0.8:
			out_of_reach.append(c)
		else:
			at_risk += 1
	assert_true(run("carrier kill").ok)
	await _ticks(4)
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.DONE, "a carrier destroyed")
	assert_false(api().has_ended(), "an optional objective ends nothing")
	for c: Combatant in out_of_reach:
		assert_true(api().alive(c.display_name), "%s, out of its blast, fights on" % c.display_name)
	assert_gt(_alive(WAVE_ONE), 0, "some of wave one outlive the carrier's blast (%d were in it)" % at_risk)
	assert_gt(out_of_reach.size(), 2, "most of a launched wave is clear of a strike carrier's blast")
	gut.p("raiders alive after the carrier's blast: %d of 6 (%d were out of its reach)" % [_alive(WAVE_ONE), out_of_reach.size()])


func test_a_carrier_left_a_hulk_is_a_kill() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	_civilian().damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	var carrier_run: CarrierRun = _carriers().runs()[0]
	await _run_on(60.0, func() -> bool: return carrier_run.state == CarrierRun.State.STANDOFF)
	var cap := carrier_run.carrier as CapitalShip
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.ACTIVE)
	assert_true(cap.scuttle(), "its reactor shut down, its bridge gone: a hulk")
	await _run_on(2.0, func() -> bool: return _carriers().runs().is_empty())
	await _ticks(4)
	assert_true(cap.is_hulk() and cap.visible, "the wreck stays")
	assert_true(_carriers().runs().is_empty(), "its raid is over")
	assert_false(api().alive("RAIDER CARRIER 1"))
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.DONE, "a carrier left dead in space is a kill")
	assert_false(api().has_ended(), "an optional objective ends nothing")


func test_a_carrier_that_gets_away_is_not_a_kill_and_raiders_gone_home_are_down() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	_civilian().damageable.invulnerable = true
	assert_true(run("mission goto wave_two").ok)
	await _ticks(2)
	var carrier_run: CarrierRun = _carriers().runs()[-1]
	var cap: CapitalBody = carrier_run.carrier
	assert_eq(cap.targetable.display_name, "RAIDER CARRIER 2")
	assert_eq(_carriers().runs().size(), 1, "the skipped first wave's carrier is gone with it")
	await _run_on(60.0, func() -> bool: return carrier_run.state == CarrierRun.State.STANDOFF)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if WAVE_TWO.find(c.display_name) in [0, 1, 2, 3, 4]:
			c.damageable.kill()  # five of the eight, just launched: the others are still beside their carrier
	await _run_on(float(carrier_run.options["wait_s"]) + 5.0, func() -> bool: return carrier_run.state == CarrierRun.State.FLEEING)
	assert_eq(carrier_run.flee_reason, CarrierTactics.FLEE_ALL_DOCKED, "three left: they went home, and their carrier flees (D83)")
	assert_eq(cap.pads.docked_count(), 3)
	await _ticks(2)
	assert_eq(_alive(WAVE_TWO), 0, "raiders back on their cradles are out of the fight: the wave is down")
	assert_eq(carrier_run.move, CarrierTactics.MOVE_RUN, "no gate here and its drive recharging: it runs")
	assert_true(run("carrier charge").ok)
	await _run_on(120.0, func() -> bool: return _carriers().runs().is_empty())
	assert_true(_carriers().runs().is_empty(), "recharged, it jumped out")
	await _ticks(2)
	assert_false(api().alive("RAIDER CARRIER 2"))
	assert_eq(api().objective_state(&"carrier"), ObjectiveBook.ACTIVE, "a carrier that got away is no kill")
	assert_eq(main.ships.alive(ShipPool.DEFAULT_TYPE).size(), 0, "its docked raiders left with it")


# --- success and failure, driven by console commands ---------------------------------------------------------------------


func test_console_commands_drive_it_to_success_and_the_debrief() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	_civilian().damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_eq(_alive(WAVE_ONE), 6, "wave one jumped in")
	var first: Combatant = main.ships.alive(ShipPool.DEFAULT_TYPE)[0]
	var range_m: float = _at(first).distance_to(_at(_civilian()))
	assert_between(range_m, 6000.0, 12000.0, "6 to 12 km from the civilian")
	assert_eq(((first.driver.brain as AiPilot).context as AiContext).objective_name, _civilian_name(), "sent at the civilian")
	assert_true(run("kill all").ok)
	assert_true(run("mission goto wave_two").ok)
	await _ticks(2)
	assert_eq(_alive(WAVE_TWO), 8, "wave two")
	assert_true(run("kill all").ok)
	assert_true(run("mission goto wave_three").ok)
	await _ticks(2)
	assert_eq(_alive(WAVE_THREE), 10, "wave three")
	assert_true(run("kill all").ok)
	assert_true(run("mission goto arrive").ok)  # over the end of the wave and the last leg
	await wait_for("the end", func() -> bool: return api().has_ended(), 2400)
	assert_true(bool(api().result["success"]), str(api().result))
	assert_true(journal_has("say control_success"))
	assert_lt(_at(_civilian()).distance_to(_buoy_at("NAV BETA")), MissionScriptClass.ARRIVAL_M, "at NAV BETA")
	await wait_for("the debrief", func() -> bool: return debrief() != null, 600)
	assert_eq(Game.flow.state, GameFlow.State.DEBRIEF)
	assert_eq_deep(_objective_states(), {"escort": "done", "home": "done", "carrier": "active"})


func test_losing_the_civilian_fails_it_with_controls_last_line() -> void:
	await _fly()
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_true(_civilian().damageable.kill())
	await wait_for("the end", func() -> bool: return api().has_ended(), 30)
	assert_false(bool(api().result["success"]))
	assert_eq(api().result["reason"], "objective failed: escort")
	assert_eq(api().dialog.current.id, &"control_civilian_lost")
	assert_string_contains(api().dialog.current.text, _civilian_name())
	await wait_for("the debrief", func() -> bool: return debrief() != null, 600)
	assert_eq(_objective_states()["escort"], "failed")


func test_a_civilian_left_stopped_among_raiders_is_lost_as_a_destroyed_one_is() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	var rule: StoppedShips = main.services.stopped_ships
	rule.rules["near_m"] = 1.0e6  # the wave is on its way: near enough
	rule.rules["lost_after_s"] = 3.0
	var civilian: Combatant = _civilian()
	civilian.parts.engine_hp = 1.0
	var stern: Vector3 = Vector3.ZERO
	for i: int in civilian.ship.get_layout().nozzle_count():
		if ThrusterLayout.is_main_group(civilian.ship.get_layout().nozzle_groups[i]):
			stern = civilian.ship.get_layout().nozzle_positions[i]
	civilian.damageable.apply_hit(HitInfo.new(0, 0, Factions.RAIDERS, 6.0, civilian.ship.global_transform * stern))
	assert_true(civilian.ship.adrift)
	await _ticks(60)
	assert_false(api().has_ended(), "there is time to free it")
	await wait_for("the end", func() -> bool: return api().has_ended(), 300)
	assert_eq(api().result["reason"], "objective failed: escort")
	assert_eq(api().dialog.current.id, &"control_civilian_lost")
	assert_false(civilian.damageable.hull.destroyed)
	assert_eq(api().fact(&"civilians_lost"), 1.0)


func test_losing_the_player_fails_it_with_alpha_twos_last_line() -> void:
	await _fly()
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_true(run("kill player").ok)
	await wait_for("the end", func() -> bool: return api().has_ended(), 30)
	assert_eq(api().result["reason"], "player destroyed")
	assert_eq(api().dialog.current.id, &"alpha_2_leader_down")
	await wait_for("the debrief", func() -> bool: return debrief() != null, 600)
	assert_false(bool(Game.flow.last_result["success"]))


# --- flee and resume -----------------------------------------------------------------------------------------------------


func test_the_civilian_flees_when_attacked_and_resumes_its_route() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	var civilian: Combatant = _civilian()
	civilian.damageable.invulnerable = true
	assert_true(run("mission goto wave_one").ok)
	await _ticks(2)
	assert_eq(_behaviour(civilian), "follow_path", "on its route before the raiders close")
	await wait_for("the civilian fleeing", func() -> bool: return _behaviour(civilian) == "retreat", 60 * 90)
	assert_true(run("kill all").ok)
	await wait_for("the civilian back on its route", func() -> bool: return _behaviour(civilian) == "follow_path", 60 * 30)
	var before: float = _at(civilian).distance_to(_buoy_at("NAV BETA"))
	await _ticks(60 * 10)
	assert_lt(_at(civilian).distance_to(_buoy_at("NAV BETA")), before - 200.0, "closing on NAV BETA again")


# --- skipping and pools --------------------------------------------------------------------------------------------------


func test_a_skipped_wave_leaves_no_raider_and_the_civilian_at_its_point() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	assert_true(run("mission goto wave_two").ok)
	await _ticks(2)
	for ship_name: String in WAVE_ONE:
		assert_true(journal_has("spawn %s raider_fighter" % ship_name), ship_name)
		assert_false(api().alive(ship_name), "%s released by the skip" % ship_name)
	assert_eq(_alive(WAVE_TWO), 8, "the step played now has its wave")
	var point: Vector3 = MissionScriptClass.POINT_50
	var fifty := UniversePos.new(point.x, point.y, point.z, api().world.system_id)
	assert_lt(_at(_civilian()).distance_to(fifty), 1.0, "at the 50 % point")


func test_a_skipped_run_spawns_every_ship_from_the_pools() -> void:
	DebugConsole.flags.invulnerable = true
	await _fly()
	assert_true(run("mission goto arrive").ok)
	for ship_name: String in WAVE_ONE + WAVE_TWO + WAVE_THREE:
		assert_true(journal_has("spawn %s raider_fighter" % ship_name), ship_name)
	assert_eq(main.ships.pool_size(ShipPool.DEFAULT_TYPE), 24, "twenty-four raiders, all the script spawns")
	assert_eq(main.ships.pool_size(ShipPool.ALLY_TYPE), 2, "ALPHA 2 and ALPHA 3")
	assert_true(run("mission skip").ok)
	assert_true(api().has_ended())
	assert_true(bool(api().result["success"]))


func test_buoys_broadcast_to_1000_km_and_no_ring_is_laid() -> void:
	await _fly()
	assert_eq(main.buoys.size(), 2, "NAV ALPHA and NAV BETA, no ring (Q41)")
	for buoy: NavBuoy in main.buoys:
		assert_eq(buoy.targetable.broadcast_range_m, 1.0e6)
