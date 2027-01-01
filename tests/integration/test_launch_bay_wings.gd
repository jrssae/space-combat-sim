extends LaunchBayCase
## Cobra-bay launches, the wings: a launch under the spine holds, `launch wing` and `launch wing all`, the launched
## Alpha wing flying and forming up as the player's wingmen, the launch cuts, and the thrusters and the hand-off.


func test_a_launch_due_under_the_spine_holds_until_clear() -> void:
	await _start()
	DebugConsole.registry.execute("launch skip")
	await _ticks(2)
	# Wait for a wing (not Alpha's, still launching its wingmen) whose arm will be under the spine when its drop is due.
	assert_true(await _until(func() -> bool: return not _blocked_wing().is_empty(), 900), "an arm comes under the spine within a turn")
	var pick: String = _blocked_wing()
	gut.p("held launch from wing %s" % pick)
	var result: ConsoleResult = DebugConsole.registry.execute("launch %s 2" % pick)[0]
	assert_true(result.ok, "\n".join(result.lines))
	var seq: LaunchSequence = main.launches.player_launch()["seq"]
	assert_true(await _until(func() -> bool: return seq.fighter(main.combatant.display_name)["phase"] == LaunchSequence.Phase.HELD, 300),
			"held on the rack")
	var hold_ids := PackedStringArray()
	for variant: Dictionary in main.launches.profile.phase("hold")["variants"]:
		hold_ids.append(String(variant["id"]))
	assert_true(Array(shots_seen).any(func(id: String) -> bool: return hold_ids.has(id)), "the camera watches it wait (%s)" % shots_seen)
	await _ticks(30)
	_assert_cold(main.combatant, "held under the spine")
	assert_ne(DebugConsole.registry.execute("get launch.held")[0].lines[0], "launch.held = none")
	main.launches.last_handoff = {}
	assert_true(await _until(func() -> bool: return not main.launches.last_handoff.is_empty(), 1500), "let go once clear")
	assert_false(station.hardpoints.launch_blocked(seq.arm_angle_now()), "not inside the blocked sector")
	assert_gt(float(seq.fighter(main.combatant.display_name)["held_s"]), 0.0)


# The wing (not Alpha) whose arm will be well inside a blocked sector when a drop asked for now is due, or "".
func _blocked_wing() -> String:
	var rate_deg: float = rad_to_deg(station.spin.rate_rad_s)
	var due_s: float = main.launches.profile.lead_s() + 2.0 * DT
	for arm: Variant in station.hardpoints.cobra_arm["arms"]:
		var at_due: float = float(arm["angle_deg"]) + rad_to_deg(station.drum_angle) + rate_deg * due_s
		var blocked: bool = true
		for margin: float in [-2.0, 0.0, 2.0]:
			blocked = blocked and station.hardpoints.launch_blocked(at_due + margin)
		if blocked and String(arm["wing"]) != "alpha":
			return String(arm["wing"])
	return ""


func test_launch_wing_sends_twelve_starfuries_in_two_waves() -> void:
	await _start()
	var result: ConsoleResult = DebugConsole.registry.execute("launch wing zeta")[0]
	assert_true(result.ok, "\n".join(result.lines))
	var launch: Dictionary = main.launches.launches[-1]
	var seq: LaunchSequence = launch["seq"]
	assert_eq(seq.fighters.size(), 12, "twelve Starfuries")
	assert_eq((launch["ships"] as Dictionary).size(), 12)
	await _ticks(1)
	var first: Ship = _ship("ZETA 1").ship
	var seventh: Ship = _ship("ZETA 7").ship
	assert_almost_eq(first.global_position, _on_drum(station.hardpoints.bay("cobra_bay_zeta_1")["rail_start"]), Vector3.ONE * 0.05,
			"the first on door 1's rack")
	assert_almost_eq(seventh.global_position, _on_drum(station.hardpoints.bay("cobra_bay_zeta_1")["staging"]), Vector3.ONE * 0.05,
			"the seventh in the second row behind it")
	assert_true(await _until(func() -> bool: return seq.fighter("ZETA 1")["phase"] == LaunchSequence.Phase.RELEASED, 1500),
			"the first wave goes")
	assert_ne(first.collision_layer, 0, "and flies free")
	var wait_ticks: int = 60
	if bool((seq.bays[0] as Dictionary).get("conveyor", false)):
		# On a track the whole second row moves together, once the first wave has gone and its arms are back up (T140).
		assert_true(await _until(func() -> bool: return seq.first_wave_done_s >= 0.0, 1500), "the whole first wave goes")
		assert_eq(seq.fighter("ZETA 7")["phase"], LaunchSequence.Phase.STAGED, "the second row waits while the arms swing back up")
		wait_ticks += ceili(LaunchSequence.ARM_RETURN_S / DT)
	assert_true(await _until(func() -> bool: return seq.fighter("ZETA 7")["phase"] != LaunchSequence.Phase.STAGED, wait_ticks),
			"the second row moves up once its rack is empty")


func test_a_failed_wing_launch_leaves_no_hulls_in_the_wing() -> void:
	await _start()
	var wings_before: int = main.wings.wings.size()
	var free_before: int = main.ships.free_count(ShipPool.ALLY_TYPE)
	main.launches.profile = null  # `_start` refuses without a launch profile
	for attempt: int in 2:
		var why: String = main.launches.launch_wing("zeta")
		assert_false(why.is_empty(), "the launch fails (try %d)" % attempt)
		assert_null(main.wings.wing_named("ZETA"), "the wing this call made is gone again")
		assert_eq(main.wings.wings.size(), wings_before)
	assert_true(main.ships.free_count(ShipPool.ALLY_TYPE) >= free_before, "the hulls are back in the pool")
	# A wing that was there before keeps its place but not the hulls of the failed launch.
	var existing: Wing = main.wings.create_wing("ZETA", null)
	assert_false(main.launches.launch_wing("zeta").is_empty())
	assert_eq(main.wings.wing_named("ZETA"), existing, "a wing from before stays")
	assert_null(existing.leader)
	assert_eq(existing.members().size(), 0, "with nobody parked in it")


# The scenario started, the player skipped out and the Alpha arm's launch (the player's three wingmen) is over.
func _start_with_alpha_clear() -> void:
	await _start()
	DebugConsole.registry.execute("launch skip")
	assert_true(await _until(func() -> bool: return not main.launches.is_launching("alpha"), 3000), "the wingmen are out")


func _order_of(c: Combatant) -> AiContext.Order:
	return (c.driver.brain as AiPilot).context.order


func test_launch_wing_all_launches_every_wing() -> void:
	await _start_with_alpha_clear()
	var result: ConsoleResult = DebugConsole.registry.execute("launch wing all")[0]
	assert_true(result.ok, "\n".join(result.lines) + result.error)
	assert_eq(result.lines.size(), LaunchDirector.WINGS.size(), "a line a wing")
	for wing: String in LaunchDirector.WINGS:
		assert_true(main.launches.is_launching(wing), "wing %s launches" % wing)
	for launch: Dictionary in main.launches.launches:
		var expected: int = 8 if launch["wing"] == "alpha" else LaunchDirector.WING_SIZE
		assert_eq((launch["ships"] as Dictionary).size(), expected, "%s: Alpha fills the player's eight free slots" % launch["wing"])
	for wing_name: String in ["BETA", "DELTA", "ZETA"]:
		# A station's own wing flies as four flights of three, each under its own AI lead.
		var flights: Array[Wing] = main.wings.flights_of(wing_name)
		assert_eq(flights.size(), 4, "%s: four flights" % wing_name)
		for flight: Wing in flights:
			assert_true(flight.leader != null and not flight.leader.is_player, "%s keeps its own AI leads" % wing_name)
			assert_eq(flight.members().size(), 2)
		assert_eq(main.wings.flight_strength(wing_name), LaunchDirector.WING_SIZE)
	var again: ConsoleResult = DebugConsole.registry.execute("launch wing all")[0]
	assert_false(again.ok, "nothing more to launch while every wing is on its way")


func test_a_launched_alpha_wing_flies_as_the_players_wingmen() -> void:
	await _start_with_alpha_clear()
	var own: Wing = main.wings.player_wing()
	assert_eq(own.name, "ALPHA")
	assert_eq(own.leader, main.combatant, "the player is Alpha 1")
	var wings_before: int = main.wings.wings.size()
	# A launch that falls through leaves the player's wing as it was.
	var kept: LaunchProfile = main.launches.profile
	main.launches.profile = null
	assert_false(main.launches.launch_wing("alpha").is_empty())
	assert_eq(own.size, Wing.DEFAULT_SIZE, "the slots it grew are gone again")
	assert_eq(own.members().size(), 3, "with only the three wingmen in it")
	main.launches.profile = kept
	var result: ConsoleResult = DebugConsole.registry.execute("launch wing alpha")[0]
	assert_true(result.ok, result.error)
	var ships: Array = (main.launches.launches[-1]["ships"] as Dictionary).values()
	assert_eq(ships.size(), 8, "the rest of Alpha: eleven slots less the three wingmen")
	assert_eq(own.size, LaunchDirector.WING_SIZE - 1)
	assert_eq(main.wings.wings.size(), wings_before, "no second Alpha wing")
	for c: Combatant in ships:
		var slot: int = own.slot_of(c)
		assert_between(slot, 4, 11, "%s flies a slot of the player's wing" % c.display_name)
		assert_eq(c.display_name, own.callsign(slot), "named for its slot")
	await _ticks(1)
	var leader_id: int = main.combatant.targetable.get_instance_id()
	# The comms menu, as the radial menu sends it.
	assert_true(DebugConsole.registry.execute("commsmenu open")[0].ok, "the menu opens")
	assert_true(DebugConsole.registry.execute("commsmenu pick \"form on me\"")[0].ok, "FORM ON ME")
	await _ticks(1)
	assert_eq(own.order, AiContext.Order.FORM_ON_ME)
	assert_string_contains(main.wings.last_ack, "FORMING UP")
	for c: Combatant in ships:
		assert_eq(_order_of(c), AiContext.Order.FORM_ON_ME, "%s forms up" % c.display_name)
		assert_eq((c.driver.brain as AiPilot).context.leader_id, leader_id, "on the player")
	# The keyboard's order key (keys 1-4).
	source.hold(InputAdapter.WING_COVER, 1.0, true)
	await _ticks(2)
	source.release(InputAdapter.WING_COVER)
	await _ticks(1)
	for c: Combatant in ships:
		assert_eq(_order_of(c), AiContext.Order.COVER_ME, "%s covers the player" % c.display_name)
	# The console's `wing order`.
	assert_true(DebugConsole.registry.execute("wing order form")[0].ok)
	await _ticks(1)
	for c: Combatant in ships:
		assert_eq(_order_of(c), AiContext.Order.FORM_ON_ME)
	# Once clear of the station, a launched wingman flies its slot on the player.
	var first: Combatant = own.member_at(4)
	var seq: LaunchSequence = main.launches.launches[-1]["seq"]
	assert_true(await _until(func() -> bool: return seq.fighter(first.display_name)["phase"] == LaunchSequence.Phase.RELEASED, 1500),
			"Alpha 5 is out")
	await _ticks(60)
	assert_eq(str((first.driver.brain as AiPilot).describe().get("behaviour", "")), "follow_path", "first straight out, clear of the station")
	assert_true(await _until(func() -> bool:
		return str((first.driver.brain as AiPilot).describe().get("behaviour", "")) == "formation", 900), "Alpha 5 forms on the player")


# The farthest any member of `wing` is from its slot on the player, m.
func _worst_slot_error(wing: Wing) -> float:
	var lead: Ship = main.ship
	var worst: float = 0.0
	for c: Combatant in wing.members():
		var slot: Vector3 = Formation.slot_point(lead.global_position, -lead.global_basis.z, lead.global_basis.y,
				wing.slot_offset(wing.slot_of(c)))
		worst = maxf(worst, c.ship.global_position.distance_to(slot))
	return worst


func test_a_launched_alpha_wing_forms_up_with_its_arms_even() -> void:
	# The grown wing once formed up all on one side of the V; now five a side and ALPHA 12 on the centreline.
	if not SlowTests.enabled():
		pass_test("slow: some 70 s of flight (GUT_SLOW=1 runs it)")
		return
	await _start_with_alpha_clear()
	var own: Wing = main.wings.player_wing()
	assert_true(DebugConsole.registry.execute("launch wing alpha")[0].ok)
	assert_true(DebugConsole.registry.execute("wing order form")[0].ok)
	assert_true(await _until(func() -> bool: return not main.launches.is_launching("alpha"), 4000), "Alpha is out")
	assert_eq(own.members().size(), 11, "the player's three wingmen and the eight launched")
	# Within half a spacing of its slot, each wingman is surely on its slot's side.
	var near_m: float = 0.5 * Formation.DEFAULT_SPACING_M
	var settled: bool = await _until(func() -> bool: return _worst_slot_error(own) < near_m, 60 * 180)
	assert_true(settled, "formed up: every wingman within %.0f m of its slot (worst %.0f m)" % [near_m, _worst_slot_error(own)])
	var lead: Ship = main.ship
	var left: int = 0
	var right: int = 0
	var centre := PackedStringArray()
	for c: Combatant in own.members():
		var rel: Vector3 = lead.global_basis.orthonormalized().inverse() * (c.ship.global_position - lead.global_position)
		if absf(rel.x) < near_m:
			centre.append(c.display_name)
			assert_gt(rel.z, 0.0, "%s behind the player" % c.display_name)
		elif rel.x < 0.0:
			left += 1
		else:
			right += 1
	assert_eq([left, right], [5, 5], "five a side")
	assert_eq(centre, PackedStringArray(["ALPHA 12"]), "the odd one centred behind")


func test_mission_api_launch_from_starts_the_players_launch() -> void:
	await _start()
	DebugConsole.registry.execute("launch skip")
	await _ticks(2)
	var stage := MissionStage.new()
	stage.setup(main.services, null)
	var api := MissionApi.new(null, null, stage)
	api.launch_from("zeta", 2)  # a script awaits it; here it runs to its first wait
	assert_eq(api.journal[-1], "launch_from zeta 2", "journaled as a world change")
	assert_true(main.launches.locks_controls(), "the player is on Zeta 2's rack")
	await _ticks(1)
	assert_almost_eq(main.ship.global_position,
			_on_drum(station.hardpoints.bay("cobra_bay_zeta_2")["rail_start"]), Vector3.ONE * 0.05, "on its rack")
	stage.skip_launch()
	await _ticks(2)
	if stage.launching():
		var seq: LaunchSequence = main.launches.player_launch()["seq"]
		assert_true(station.hardpoints.launch_blocked(seq.arm_angle_now()), "still on the rack only while under the spine")
	else:
		assert_eq(main.launches.last_handoff["bay"], "cobra_bay_zeta_2", "a skip hands the player over")
	api.release()
	stage.teardown()


func test_each_launch_draws_a_cut_and_a_pinned_seed_repeats_it() -> void:
	await _start()
	assert_string_contains(main.launches._cut_text(), "rack ")
	DebugConsole.registry.execute("launch skip")
	await _ticks(3)
	var cuts := PackedStringArray()
	for wing: String in ["zeta", "beta", "delta"]:
		assert_eq(main.launches.launch_player(wing, 2, false), "", "launch from %s 2" % wing)
		cuts.append(main.launches._cut_text().split(": ")[1])
		DebugConsole.registry.execute("launch skip")
		assert_true(await _until(func() -> bool: return not main.launches.locks_controls(), 900))
	assert_eq(main.launches.films.launch_count, 4, "four player launches this run")
	assert_ne(cuts[0], cuts[1], "the next launch draws another cut")
	DebugConsole.registry.execute("launch seed 4242")
	var fresh := LaunchCut.new(main.launches.profile)
	var expected: String = ", ".join(fresh.pick(4242).map(func(e: Dictionary) -> String: return "%s %s" % [e["phase"], e["variant"]]))
	var seeded := LaunchCut.new(main.launches.profile)
	main.launches.films.cut = seeded  # fresh bags, as a new scenario run has
	assert_true(await _until(func() -> bool: return main.launches.launches.all(
			func(l: Dictionary) -> bool: return l["wing"] != "alpha"), 1800), "Alpha's launch is over")
	assert_eq(main.launches.launch_player("alpha", 4, false), "")
	assert_string_contains(main.launches._cut_text(), "seed 4242")
	assert_eq(main.launches._cut_text().split(": ")[1], expected, "a pinned seed with fresh bags gives the seed's cut")
	assert_eq(DebugConsole.registry.execute("get launch.launches")[0].lines[0], "launch.launches = 5")


# The new-angle rule over several seeded launches: every cut from one launch shot to the next, the
# camera's poses logged by the rig at each, lands on a clearly new angle (`CutAngle`).
func test_seeded_launches_never_cut_to_nearly_the_same_angle() -> void:
	await _start()
	DebugConsole.registry.execute("launch skip")
	assert_true(await _until(func() -> bool: return not main.launches.locks_controls(), 900), "the start's launch is over")
	var checked: int = 0
	for k: int in 4:
		main.launches.films.cut_seed = 1000 + 37 * k
		main.camera_rig.cuts.clear()
		var wing: String = ["zeta", "beta", "delta", "zeta"][k]
		assert_eq(main.launches.launch_player(wing, 2 + k % 2, false), "", "launch %d from %s" % [k, wing])
		assert_true(await _until(func() -> bool: return not main.launches.locks_controls() and not main.camera_rig.is_playing_shot(),
				1500), "launch %d is over" % k)
		var cuts: Array[Dictionary] = main.camera_rig.cuts.between_shots()
		checked += cuts.size()
		gut.p("seed %d: %s" % [main.launches.films.cut_seed, "; ".join(cuts.map(func(c: Dictionary) -> String: return c["text"]))])
		assert_eq(CutLog.same_angle(cuts), PackedStringArray(), "seed %d: every cut lands on a new angle" % main.launches.films.cut_seed)
	main.launches.films.cut_seed = -1
	assert_gt(checked, 8, "the launches cut between their shots")


# No plume, RCS puff or engine level: what the flight output (read by the plumes and the engine voices) and the plumes show.
func _assert_cold(c: Combatant, when: String) -> void:
	var out: FlightOutput = c.ship.get_flight_output()
	assert_true(c.ship.clamped, "%s: in the clamp (%s)" % [c.display_name, when])
	for level: float in out.main_levels:
		assert_eq(level, 0.0, "%s: no main pod %s" % [c.display_name, when])
	for level: float in out.retro_levels:
		assert_eq(level, 0.0, "%s: no retro %s" % [c.display_name, when])
	assert_eq(out.rcs_force_b, Vector3.ZERO, "%s: no RCS thrust %s" % [c.display_name, when])
	assert_eq(out.rcs_torque_b, Vector3.ZERO, "%s: no RCS turn %s" % [c.display_name, when])
	if c.thrusters != null:
		for i: int in c.thrusters.glow_count():
			assert_almost_eq(c.thrusters.glow_level(i), 0.0, 1e-3, "%s: plume %d dark %s" % [c.display_name, i, when])


func test_thrusters_stay_cold_in_the_clamp_and_fire_at_the_ejection() -> void:
	await _start()
	var seq: LaunchSequence = main.launches.launches[0]["seq"]
	var me: String = main.combatant.display_name
	await _ticks(60)
	_assert_cold(main.combatant, "stored on the rack")
	assert_true(await _until(func() -> bool: return seq.fighter(me)["phase"] == LaunchSequence.Phase.ROTATING, 200), "the clamp turns it")
	for i: int in 4:
		await _ticks(15)
		assert_eq(seq.fighter(me)["phase"], LaunchSequence.Phase.ROTATING)
		_assert_cold(main.combatant, "while the clamp turns it")
		_assert_cold(_ship("ALPHA 2"), "on the next rack")
	assert_true(await _until(func() -> bool: return not main.launches.last_handoff.is_empty(), 200), "ejected")
	await _ticks(5)
	assert_false(main.ship.clamped, "out of the clamp at the ejection")
	var out: FlightOutput = main.ship.get_flight_output()
	var lit: float = 0.0
	for level: float in out.main_levels:
		lit = maxf(lit, level)
	assert_gt(lit, 0.5, "its main pods fire as it clears the arm")
	await _ticks(10)
	var glowing: float = 0.0
	for i: int in main.combatant.thrusters.glow_count():
		glowing = maxf(glowing, main.combatant.thrusters.glow_level(i))
	assert_gt(glowing, 0.1, "and their plumes show")
	assert_true(await _until(func() -> bool: return seq.fighter("ALPHA 2")["phase"] == LaunchSequence.Phase.RELEASED, 120))
	await _ticks(2)
	assert_false(_ship("ALPHA 2").ship.clamped, "a wingman leaves the clamp at its ejection too")


func test_control_returns_as_the_launch_thrusters_cut() -> void:
	# The chase shot no longer runs on past the burn; the pilot has the ship the tick its thrusters cut.
	await _start()
	assert_true(await _until(func() -> bool: return not main.launches.last_handoff.is_empty(), 900), "the player is let go")
	var burn_ticks: int = roundi(main.launches.profile.burn_s / DT)
	await _ticks(burn_ticks - 20)
	assert_true(main.camera_rig.is_playing_shot(), "the launch's shots play while the engines burn")
	var back: int = -1
	for i: int in 40:
		await _ticks(1)
		if not main.camera_rig.is_playing_shot() and back < 0:
			back = i
	assert_between(back, 15, 25, "the shot ends as the thrusters cut")
	assert_false(main.controls_locked(), "the pilot has the ship")
	await _ticks(400)
	assert_false(main.camera_rig.is_playing_shot(), "no launch shot comes back")


func test_a_skip_still_lands_in_the_same_state_with_the_quicker_hand_off() -> void:
	await _start()
	await _ticks(30)
	main.launches.cut_shots()  # one call stops the launch's camera; the launch goes on
	await _ticks(1)
	assert_false(main.camera_rig.is_playing_shot(), "the camera is the pilot's")
	assert_true(main.launches.locks_controls(), "the launch itself goes on, controls held on the rack")
	await _ticks(60)
	assert_false(main.camera_rig.is_playing_shot(), "and no further launch shot plays")


func test_the_launch_cuts_quick_shots_without_a_repeat_or_a_gap() -> void:
	# No camera angle lasts 3 s or more; the launch keeps its length by cutting between pool shots, none twice,
	# and the cockpit never shows between them until the thrusters cut.
	await _start()
	var on_screen: Array[Dictionary] = []  # each shot as it went on: {shot, ticks}
	var gaps: int = 0
	var released: bool = false
	for i: int in 1500:
		await _ticks(1)
		var shot: CinematicShot = main.camera_rig.playing_shot()
		if not main.launches.last_handoff.is_empty():
			released = true
		if shot == null:
			if not on_screen.is_empty() and main.controls_locked():
				gaps += 1
			if released and not on_screen.is_empty():
				break
			continue
		if on_screen.is_empty() or on_screen[-1]["shot"] != shot:
			on_screen.append({"shot": shot, "ticks": 0})
		on_screen[-1]["ticks"] = int(on_screen[-1]["ticks"]) + 1
	assert_gt(on_screen.size(), 3, "several shots")
	var ids := PackedStringArray()
	for k: int in on_screen.size():
		var entry: Dictionary = on_screen[k]
		var shot: CinematicShot = entry["shot"]
		if k < on_screen.size() - 1:  # the last one ends where the thrusters cut
			assert_gte(float(entry["ticks"]) * DT, CinematicShot.MIN_TAKE_S - DT, "%s on screen at least a second" % shot.id)
		var limit: float = shot.max_take_s() + (DT if shot.feature else 0.0)
		assert_lt(float(entry["ticks"]) * DT, limit, "%s held within its limit" % shot.id)
		assert_false(ids.has(String(shot.id)), "%s plays once in the launch (%s)" % [shot.id, ids])
		ids.append(String(shot.id))
	assert_eq(gaps, 0, "no cockpit between the shots while the controls are held")
