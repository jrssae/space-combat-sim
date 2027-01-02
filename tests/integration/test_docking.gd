extends DockingCase
## Docking for repair, the player's side: the bay offers DOCK only within its reach, a hold of X flies the ship in and
## repairs it, a fast ship is slowed, the skip and the cancel, a respawn, a rebase and a station that loses power.


func test_the_bay_offers_docking_only_within_its_reach() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	await _select_bay()
	assert_lt(main.ship.global_position.distance_to(station.docking_bay.global_position), Station.BAY_REACH_M, "the scenario starts in reach")
	var offer: TargetInteraction = main.interactions.offer()
	assert_not_null(offer, "within 2 km the bay offers its interaction")
	assert_eq(offer.kind, &"dock")
	assert_true(offer.is_available(), "and it does something now")
	assert_eq(main.interactions.prompt_line(), "HOLD X: DOCK")
	# 3 km off the bow: nothing is offered, the line says how close to come, and a hold runs nothing.
	var out: Vector3 = station.docking_bay.global_position + station.global_basis * Vector3(0.0, 0.0, -3000.0)
	main.ship.reset_to(Transform3D(main.ship.global_basis, out))
	await _ticks(2)
	assert_null(main.interactions.offer(), "out of reach nothing is offered")
	assert_string_contains(main.interactions.prompt_line(), "CLOSE TO 2.0 km TO DOCK")
	assert_eq(main.interactions.run_offered(), "nothing to interact with")
	source.hold(InputAdapter.AUTOTRACK)
	await _ticks(140)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_null(main.docking.player_visit(), "a hold out of reach docks nobody")
	assert_false(main.controls_locked())


func test_the_console_names_the_homes_and_forgets_the_gate_with_the_scene() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var homes: Dictionary = DebugConsole.registry.read("dock.homes")
	assert_true(homes["ok"])
	assert_string_contains(str(homes["value"]), main.combatant.display_name)
	assert_true(DebugConsole.registry.has_provider(&"gate"))
	main.queue_free()
	await _ticks(2)
	for name_: StringName in [&"gate", &"vortex"]:
		assert_false(DebugConsole.registry.has_provider(name_), "%s reads a gate that is gone" % name_)


func test_the_player_docks_is_repaired_and_launches_again_from_a_cobra_bay() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var ship: Ship = main.ship
	var hull: HullHealth = main.combatant.damageable.hull
	_damage(main.combatant, 0.4)
	main.cannon.set_charge_fraction(0.1)
	ship.assist_on = false
	await _select_bay()
	var docked: Array[float] = []
	var relaunched: Array[bool] = []
	# What the ship is as it leaves play behind the doors: the hull it came in with, hidden, sheltered, touching nothing.
	var inside: Dictionary = {}
	main.docking.player_docked.connect(func() -> void:
		docked.append(hull.fraction())
		inside.merge({"at_s": SimClock.now(), "visible": ship.visible, "sheltered": ship.inside_station, "layer": ship.collision_layer,
				"active": main.combatant.damageable.is_active(), "doors_shut": station.airlock.doors.is_shut(),
				"repair_s": main.docking.player_visit().repair_s}))
	main.docking.player_relaunched.connect(func() -> void: relaunched.append(true))
	# The real path: X held for the hold time on the selected bay.
	source.hold(InputAdapter.AUTOTRACK)
	await _ticks(130)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)
	assert_eq(main.interactions.last_kind, &"dock")
	assert_eq(main.interactions.last_result, "", "the hold started the docking")
	assert_eq(_state(), "approach")
	assert_true(main.controls_locked(), "the controls are held")
	assert_null(main.interactions.offer(), "and nothing more is offered")
	assert_true(ship.assist_on, "the autopilot flies with the assist on")
	main.camera_rig.cuts.clear()
	_fast()
	var lock: StationAirlock = station.airlock
	var seen: Dictionary = {"off_axis": 0.0, "open_at_nose": -1.0, "fastest": 0.0, "roll_rate": INF, "shot_on_approach": 0,
			"free_look": 0, "first_shot_state": ""}
	var spin_axis: Vector3 = (station.global_basis * main.docking.plan.spin).normalized()
	var spin_rate: float = main.docking.plan.spin.length()
	var reach: Vector2 = StationAirlock.hull_reach(ship)
	var ok: bool = await _until(func() -> bool:
		if docked.is_empty():
			# Q135: the jog to the lane is the pilot's free look; the shots start as the ship takes the lane.
			var state: DockVisit.State = main.docking.player_visit().state
			var filming: bool = main.camera_rig.is_playing_shot()
			if filming and String(seen["first_shot_state"]).is_empty():
				seen["first_shot_state"] = main.docking.player_visit().state_name()
			if state == DockVisit.State.APPROACH:
				seen["shot_on_approach"] = int(seen["shot_on_approach"]) + int(filming)
				seen["free_look"] = int(seen["free_look"]) + int(main.adapter.autopilot_look and not filming)
			var local: Vector3 = _local(ship)
			var depth: float = lock.depth_of(local)
			seen["fastest"] = maxf(float(seen["fastest"]), _speed(ship))
			if local.z > main.docking.plan.mouth.z - 60.0:
				seen["off_axis"] = maxf(float(seen["off_axis"]), Vector2(local.x, local.y).length())
			if is_inf(float(seen["roll_rate"])) and local.z >= main.docking.plan.mouth.z:
				seen["roll_rate"] = ship.angular_velocity.dot(spin_axis)  # at the mouth (M8-T31)
				# And lying square to the opening there: its top along one of the opening's square ups.
				var up: Vector3 = DockAutopilot.nearest_up(ship.global_basis, main.docking.lane.player_ups(station))
				seen["askew"] = absf(rad_to_deg(ship.global_basis.y.signed_angle_to(up, spin_axis)))
			if float(seen["open_at_nose"]) < 0.0 and depth + reach.x >= 0.0:
				seen["open_at_nose"] = lock.doors.fraction
		return not docked.is_empty(), 150.0)
	assert_true(ok, "it docked (%s)" % main.docking.describe())
	if not ok:
		return
	assert_eq(rams, 0, "without touching the station")
	# M8-T31 (maintainer, 2026-11-19): it turns with the drum before it goes in, and is still turning with it at the mouth.
	assert_almost_eq(main.docking.roll_matched_at_m, DockingDirector.ROLL_GATE_M, 40.0,
			"it matched the drum's turn at the hold point, short of the mouth")
	var roll_take: Dictionary = {}
	var after_roll: float = -1.0
	for take: Dictionary in main.docking.shots.played:
		if roll_take.is_empty() and take["stage"] == &"roll":
			roll_take = take
		elif not roll_take.is_empty() and after_roll < 0.0:
			after_roll = float(take["at_s"])
	assert_false(roll_take.is_empty(), "a roll take showed the match")
	assert_gte(after_roll - float(roll_take.get("at_s", 0.0)), ShotPool.FEATURE_MIN_S - 0.05, "held long enough to see it (%s)" % [
			main.docking.shots.sequence()])
	assert_almost_eq(float(seen["roll_rate"]), spin_rate, 0.03, "at the mouth it rolls at the drum's rate (%.3f rad/s)" % spin_rate)
	assert_lt(float(seen["off_axis"]), 10.0, "down the middle of the mouth and the tunnel")
	assert_lt(float(seen.get("askew", 90.0)), 5.0, "square to the opening at the mouth (%.1f degrees off)" % float(seen.get("askew", 90.0)))
	assert_eq(float(seen["open_at_nose"]), 1.0, "the inner doors stood open before its nose reached them")
	assert_lte(float(seen["fastest"]), main.docking.approach_mps + 5.0, "never faster than the approach speed")
	assert_eq(int(seen["shot_on_approach"]), 0, "no shot while the autopilot brings it to the lane (Q135)")
	assert_gt(int(seen["free_look"]), 60, "the pilot's free look has that stretch (M10-T110)")
	assert_eq(String(seen["first_shot_state"]), "lane", "the first shot comes as it takes the lane")
	assert_eq(main.docking.shots.played[0]["stage"], &"lane", "a lane take opens the docking (%s)" % main.docking.shots.sequence())
	# Q136: the cut from the free look into it lands on a new angle too.
	var into_lane: Array = main.camera_rig.cuts.entries.filter(func(c: Dictionary) -> bool:
		return c["from"] == CutLog.PILOT and String(c["to"]).begins_with("lane_"))
	assert_false(into_lane.is_empty(), "the cut from the pilot's camera into the lane is logged")
	if not into_lane.is_empty():
		assert_true(bool(into_lane[0]["new"]), "on a new angle: %s" % into_lane[0]["text"])
	# Inside: out of play behind the shut doors, the damage still on it.
	var visit: DockVisit = main.docking.player_visit()
	assert_false(visit.skipped, "it flew the whole way in")
	assert_true(bool(inside["doors_shut"]), "behind shut doors")
	assert_false(bool(inside["visible"]), "the ship left sight")
	assert_true(bool(inside["sheltered"]), "and was unavailable to everyone outside (M7-T62)")
	assert_false(bool(inside["active"]), "nothing could hit it")
	assert_eq(int(inside["layer"]), 0)
	assert_almost_eq(docked[0], 0.4, 0.01, "it came in with the damage it had")
	# The player does not wait (maintainer, 2026-11-18): repaired on the way through, straight onto a Cobra bay's rack.
	assert_eq(float(inside["repair_s"]), 0.0, "no repair time for the player")
	assert_eq(visit.state, DockVisit.State.LAUNCHING, "the launch has begun (%s)" % main.docking.describe())
	assert_lt(SimClock.now() - float(inside["at_s"]), 0.5, "as it docked: no wait")
	assert_true(main.controls_locked(), "the controls stay held")
	assert_eq(hull.fraction(), 1.0, "a whole hull")
	assert_gt(main.cannon.charge_fraction(), 0.99, "charged guns")
	assert_eq(ship.get_fuel_tank().fraction(), 1.0, "a full tank")
	assert_true(ship.visible, "back in sight, on the rack")
	assert_false(ship.inside_station)
	assert_true(main.launches.locks_controls(), "the launch has it now")
	assert_true(main.launches.filmed_exterior(), "the relaunch is filmed from outside the station (M8-T03)")
	ok = await _until(func() -> bool: return not relaunched.is_empty(), 30.0)
	assert_true(ok, "launched and handed over")
	await _ticks(2)
	assert_false(main.controls_locked(), "the controls are the pilot's again")
	assert_null(main.docking.player_visit())
	assert_eq(main.docking.last_visit.state, DockVisit.State.DONE)
	assert_false(ship.assist_on, "the assist is as the pilot left it")
	assert_ne(ship.collision_layer, 0, "the ship touches things again")
	var handoff: Dictionary = main.launches.last_handoff
	assert_eq(handoff["bay"], "cobra_bay_%s_%d" % [main.docking.relaunch_wing, main.docking.relaunch_door], "from the Cobra bay the data names")
	var radial: Vector3 = _local(ship) - station.drum_origin
	assert_gt(Vector2(radial.x, radial.y).length(), float(station.hardpoints.cobra_arm["door_floor_r"]), "outside the arm's doors")
	assert_gt(_speed(ship), 20.0, "flying, with the rail's speed")
	assert_eq(main.docking.docked_count, 1)
	assert_eq(main.docking.relaunched_count, 1)
	assert_eq(main.ship.targeting.selected_id(), 0, "the bay it left is no longer its target")
	for stage: String in ["lane_", "roll_", "entry_"]:
		assert_true(Array(shots_seen).any(func(id: String) -> bool: return id.begins_with(stage)),
				"the docking's %s shots played (M8-T31: %s)" % [stage, ", ".join(shots_seen)])
	assert_false(Array(shots_seen).any(func(id: String) -> bool: return id.begins_with("wait_")),
			"no repair shot: the docking runs straight into the launch")
	assert_gt(shots_seen.size(), 2, "then the launch's own shots")
	var outside: Array = Array(shots_seen).filter(func(id: String) -> bool: return id.begins_with("ext_"))
	assert_false(outside.is_empty(), "the exterior launch shots played after the dock (%s)" % ", ".join(shots_seen))
	var cuts: Array[Dictionary] = main.camera_rig.cuts.between_shots()
	gut.p("cuts: %s" % "; ".join(cuts.map(func(c: Dictionary) -> String: return c["text"])))
	assert_eq(CutLog.same_angle(cuts), PackedStringArray(), "the docking and the relaunch: every cut lands on a clearly new angle (maintainer, 2026-12-03)")


func test_a_ship_coming_in_fast_is_slowed_and_still_docks() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var ship: Ship = main.ship
	# 450 m/s across the bow when the docking starts.
	ship.linear_velocity = main.world.anchored_velocity() + station.global_basis * Vector3(450.0, 0.0, 0.0)
	await _ticks(1)
	assert_true(_run("dock player").ok)
	_fast()
	var slowed: bool = await _until(func() -> bool: return _speed(ship) <= main.docking.approach_mps, 60.0)
	assert_true(slowed, "the autopilot sheds the speed it was handed (%.0f m/s left)" % _speed(ship))
	assert_eq(_state(), "approach", "before it takes the lane")
	var ok: bool = await _until(func() -> bool: return main.docking.docked_count == 1, 200.0)
	assert_true(ok, "and it docks all the same (%s)" % main.docking.describe())
	assert_eq(rams, 0, "without touching the station")
	assert_false(main.docking.player_visit().skipped, "flown, not jumped")


func test_the_skip_jumps_a_stage_and_a_cancel_gives_the_ship_back() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var ship: Ship = main.ship
	_damage(main.combatant, 0.5)
	# A cancel outside the doors: the pilot has the ship again, where it is.
	assert_true(_run("dock player").ok)
	await _ticks(30)
	assert_true(main.controls_locked())
	assert_false(main.camera_rig.is_playing_shot(), "on the way to the lane: the pilot's free look (Q135)")
	assert_true(main.adapter.autopilot_look)
	assert_true(_run("dock cancel").ok)
	await _ticks(2)
	assert_false(main.controls_locked(), "cancelled: the controls are back")
	assert_null(main.docking.player_visit())
	assert_eq(main.docking.last_visit.state, DockVisit.State.CANCELLED)
	assert_false(main.camera_rig.is_playing_shot(), "and the cinematic ends")
	assert_true(ship.visible)
	assert_almost_eq(main.combatant.damageable.hull.fraction(), 0.5, 0.01, "nothing was repaired")
	assert_false(_run("dock cancel").ok, "nothing left to cancel")
	# The cinematic's skip (Start), once the lane's shots play: straight through the bay onto the launch, then the launch's own skip.
	assert_true(_run("dock player").ok)
	_fast()
	assert_true(await _until(func() -> bool: return main.camera_rig.is_playing_shot(), 120.0), "the lane's shots start")
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	assert_eq(_state(), "lane", "on the lane")
	await _ticks(5)
	source.hold(InputAdapter.PAUSE)
	await _ticks(2)
	source.release(InputAdapter.PAUSE)
	await _ticks(2)
	var visit: DockVisit = main.docking.player_visit()
	assert_eq(visit.state, DockVisit.State.LAUNCHING, "the first skip lands on a Cobra bay's rack: no repair to wait for")
	assert_true(visit.skipped)
	assert_eq(main.combatant.damageable.hull.fraction(), 1.0, "repaired on the way through")
	assert_true(ship.visible, "on the rack")
	assert_false(get_tree().paused, "Start skipped the shot, it did not pause")
	var refused: ConsoleResult = _run("dock cancel")
	assert_false(refused.ok, "inside, it cannot be called off")
	assert_string_contains(refused.error, "inside the station")
	await _ticks(30)  # the launch's first shot comes up
	source.hold(InputAdapter.PAUSE)
	await _ticks(2)
	source.release(InputAdapter.PAUSE)
	assert_true(await _until(func() -> bool: return main.docking.player_visit() == null, 15.0), "the second skips the launch")
	await _ticks(2)
	assert_false(main.controls_locked(), "skipped through: the controls are back")
	assert_false(main.launches.last_handoff.is_empty(), "at the launch's hand-off")
	assert_true(ship.visible)
	assert_ne(ship.collision_layer, 0)


func test_a_respawn_ends_a_docking_wherever_it_is() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	# On the way in: the pilot has the ship again at once.
	assert_true(_run("dock player").ok)
	await _ticks(30)
	main.respawn()
	await _ticks(3)
	assert_null(main.docking.player_visit(), "the respawn ends the visit")
	assert_eq(main.docking.last_visit.cancel_reason, "respawn")
	assert_true(main.ship.visible)
	assert_false(main.ship.inside_station)
	assert_ne(main.ship.collision_layer, 0)
	assert_false(main.ship.clamped)
	assert_false(main.controls_locked())
	# Skipped onto the rack: the visit ends too, and the launch under way lets the ship go as any launch does.
	assert_true(_run("dock player").ok)
	await _ticks(3)
	assert_true(_run("dock skip").ok)
	await _ticks(2)
	assert_eq(_state(), "launching")
	main.respawn()
	await _ticks(3)
	assert_null(main.docking.player_visit())
	assert_true(await _until(func() -> bool: return not main.controls_locked(), 20.0), "handed over by the launch")
	assert_true(main.ship.visible)
	assert_false(main.ship.inside_station)
	assert_ne(main.ship.collision_layer, 0)


func test_a_rebase_during_docking_moves_nothing() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var ship: Ship = main.ship
	assert_true(_run("dock player").ok)
	_fast()
	assert_true(await _until(func() -> bool: return _state() == "lane", 120.0), "on the lane (%s)" % main.docking.describe())
	var before: Vector3 = _local(ship)
	var target: Vector3 = station.global_transform.affine_inverse() * (station.global_transform * main.docking.plan.airlock)
	main.world.rebase(Vector3(4000.0, -1500.0, 2500.0))
	assert_almost_eq(_local(ship), before, Vector3.ONE * 1e-2, "the ship stays where it was on the lane")
	assert_almost_eq(main.docking.plan.airlock, target, Vector3.ONE * 1e-3, "the lane is the station's, not the World's")
	var ok: bool = await _until(func() -> bool: return main.docking.docked_count == 1, 120.0)
	assert_true(ok, "and it docks all the same (%s)" % main.docking.describe())
	assert_false(main.docking.player_visit().skipped)
	assert_eq(rams, 0)


func test_a_station_that_loses_power_aborts_every_docking_at_once() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var ship: Ship = main.ship
	_damage(main.combatant, 0.5)
	# The player on the autopilot's way in: the command section lost leaves a hulk, and the pilot has the ship at once (Q78).
	assert_true(_run("dock player").ok)
	await _ticks(30)
	assert_true(main.controls_locked())
	station.damage_section(station.sections.index_of("command"), station.sections.max_health[station.sections.index_of("command")])
	assert_false(station.has_power())
	await _ticks(2)
	assert_null(main.docking.player_visit(), "the docking is aborted")
	assert_eq(main.docking.last_visit.state, DockVisit.State.CANCELLED)
	assert_eq(main.docking.last_visit.cancel_reason, DockingDirector.POWER_LOST)
	assert_string_contains(main.docking.last_notice, "NO POWER")
	assert_false(main.controls_locked(), "the controls are back")
	assert_false(main.camera_rig.is_playing_shot(), "and the cinematic ends")
	assert_true(ship.visible)
	assert_false(ship.inside_station)
	assert_false(ship.clamped)
	assert_ne(ship.collision_layer, 0)
	assert_string_contains(main.docking.player_refusal(), "no power", "nor can it start again")
	station.heal()
	await _ticks(2)
	# A wingman already inside under repair: the reactor at a tenth shuts the station down, and the wingman is let out off the
	# bow, flown by its own pilot again.
	var wing: Wing = main.wings.player_wing()
	var two: Combatant = _ship("ALPHA 2")
	var pilot_two: PilotBrain = two.driver.brain
	_damage(two, 0.7)
	assert_true(_run("dock wing ALPHA 2").ok)
	_fast()
	var inside: bool = await _until(func() -> bool:
		var visit: DockVisit = main.docking.visit_of("ALPHA 2")
		return visit != null and visit.state == DockVisit.State.REPAIR, 300.0)
	assert_true(inside, "ALPHA 2 docked (%s)" % main.docking.describe())
	if not inside:
		return
	assert_false(two.ship.visible)
	station.damage_section(station.sections.index_of("reactor"), station.sections.max_health[station.sections.index_of("reactor")] * 0.91)
	assert_false(station.has_power(), "the reactor at 9 %: no power")
	assert_false(station.is_destroyed())
	await _ticks(2)
	assert_null(main.docking.visit_of("ALPHA 2"), "its docking is aborted too")
	assert_eq(main.docking.last_visit.cancel_reason, DockingDirector.POWER_LOST)
	assert_true(two.ship.visible, "back in play")
	assert_false(two.ship.inside_station)
	assert_false(two.ship.clamped)
	assert_false(two.ship.custom_integrator)
	assert_ne(two.ship.collision_layer, 0)
	assert_gt(main.docking.plan.mouth.distance_to(_local(two.ship)), 100.0, "outside, off the bow")
	assert_eq(two.driver.brain, pilot_two, "its own pilot again")
	assert_false(two.driver.in_passage, "and flying it")
	assert_false(wing.is_away(two))
	assert_lt(two.damageable.hull.fraction(), 1.0, "not repaired")
	assert_eq(main.docking.visits().size(), 0)


func test_a_civilian_on_its_way_in_turns_away_when_the_station_loses_power() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	_fast()
	assert_true(_run("traffic dock").ok)
	var civilian: Combatant = main.traffic.last_ship()
	assert_true(await _until(func() -> bool: return main.traffic.state_of(civilian) == &"lane", 60.0), "the civilian has the lane")
	var along: float = _on_lane(civilian.ship).x
	station.damage_section(station.sections.index_of("command"), station.sections.max_health[station.sections.index_of("command")])
	await _ticks(2)
	assert_eq(main.traffic.state_of(civilian), &"leave", "it gives up and leaves (Q78)")
	assert_false(main.traffic.bay_busy(), "the bay is nobody's")
	var away: bool = await _until(func() -> bool: return _on_lane(civilian.ship).x < along - 200.0, 120.0)
	assert_true(away, "once it has turned it flies away from the mouth (%.0f m along the lane, %.0f m when the power went)" % [
			_on_lane(civilian.ship).x, along])
	assert_eq(main.traffic.state_of(civilian), &"leave")
	assert_eq(main.traffic.docked_count, 0, "it never docks")

func test_the_inner_doors_slide_open_along_the_turned_tunnel_and_shut_again() -> void:
	assert_true(await _start(), "station_dock starts")
	assert_eq(station.asset_id, Station.ASSET_ID, "the docking runs on the reference model")
	var lock: StationAirlock = station.airlock
	assert_not_null(lock, "the station has inner doors")
	if lock == null:
		return
	assert_eq(lock.leaves.count(), 2, "both leaves are built")
	assert_gte(lock.void_depth_m, 152.0, "the bay behind the doors holds a 131 m hull with room at both ends")
	var shut: Vector3 = lock.leaves.leaf_origin(0)
	lock.doors.mode = AirlockDoors.Mode.OPEN
	await _until(func() -> bool: return lock.doors.is_open(), 10.0)
	await _ticks(2)
	var moved: Vector3 = lock.leaves.leaf_origin(0) - shut
	assert_almost_eq(moved.length(), lock.open_m, 0.05, "the upper leaf slides its whole travel")
	assert_almost_eq(absf(moved.normalized().dot(Vector3(-1.0, 1.0, 0.0).normalized())), 1.0, 1e-3, "along the tunnel's short side")
	lock.doors.mode = AirlockDoors.Mode.AUTO
	await _until(func() -> bool: return lock.doors.is_shut(), 10.0)
	await _ticks(2)
	assert_almost_eq(lock.leaves.leaf_origin(0).distance_to(shut), 0.0, 0.05, "and back shut")


func test_the_list_of_ships_that_dock_is_today_s() -> void:
	for type: StringName in [&"brakiri_bokmai", &"saturn_4_tanker", &"saturn_3_freighter"]:
		assert_false(DockingBayFit.fits(type), "%s does not dock, as on today's station" % type)
	for type: StringName in [&"ea_shuttle", &"ea_panama", &"narn_transport", &"centauri_brezebel"]:
		assert_true(DockingBayFit.fits(type), "%s docks" % type)
	assert_true(DockingBayFit.level_only(&"ea_panama"), "the Panama lies level, as on today's station")


func test_hulls_are_measured_square_to_the_turned_opening_and_the_list_stays_today_s() -> void:
	var bay: DockingBayFit = DockingBayFit.bay()
	assert_almost_eq(bay.turn_deg, 45.0, 0.5, "the opening's up is turned 45 degrees from the drum's")
	assert_almost_eq(DockingBayFit.list_bay().turn_deg, 0.0, 1e-3, "today's opening is level")
	var changed := PackedStringArray()
	for type: StringName in ShipCatalog.types():
		var shapes: Array[Dictionary] = DockingBayFit.docking_shapes(type)
		if shapes.is_empty():
			continue
		var today: DockingBayFit = DockingBayFit.list_bay()
		var today_fits: bool = today.fits_shapes(shapes)
		var today_level: bool = today_fits and not today.fits_shapes(shapes, 90.0)
		if DockingBayFit.fits(type) != today_fits or DockingBayFit.level_only(type) != today_level:
			changed.append("%s (fits %s, level only %s; today %s, %s)" % [type, DockingBayFit.fits(type), DockingBayFit.level_only(type),
					today_fits, today_level])
	gut.p("hulls whose docking changes on the reference model: %s" % (", ".join(changed) if not changed.is_empty() else "none"))
	assert_eq(changed.size(), 0, "the docking list and the level-only hulls are today's: %s" % ", ".join(changed))


func test_the_doors_wear_the_tunnel_s_own_hull_material() -> void:
	assert_true(await _start(), "station_dock starts")
	var leaves: AirlockLeaves = station.airlock.leaves if station.airlock != null else null
	assert_not_null(leaves, "the station has inner doors")
	if leaves == null:
		return
	assert_true(leaves.on_hull(), "the leaves are drawn with the station's hull shader, lit by its floods")
	for i: int in leaves.count():
		var node: GeometryInstance3D = leaves.node_of(i)
		var material: ShaderMaterial = node.material_override as ShaderMaterial if node != null else null
		assert_not_null(material, "leaf %d takes its section's hull material" % i)
		if material != null:
			assert_eq(material.shader.resource_path, "res://assets/shaders/station_hull.gdshader", "the station hull shader")
