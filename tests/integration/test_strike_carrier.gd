extends StrikeCarrierCase
## The raiders' strike carrier, headless: its hull and engines, the jump-in with fighters docked, calling them back,
## the ones left behind, fleeing, and launching when hit.


func test_the_hull_is_a_capital_body_built_from_its_asset() -> void:
	var cap: CapitalStandin = CapitalStandin.create(CapitalStandin.STRIKE_CARRIER, Factions.RAIDERS, "STRIKE 1", Vector3.ZERO)
	main.world.spawn(cap, main.world.to_universe(Vector3(0.0, 3000.0, 0.0)), Basis.IDENTITY)
	await wait_physics_frames(2)
	assert_not_null(cap.spec, "its numbers come from its ShipSpec")
	assert_eq(cap.spec.asset_id, "raider_strike_carrier")
	assert_almost_eq(cap.mass, cap.spec.mass, 1.0)
	assert_eq(cap.targetable.kind, Targetable.Kind.CAPITAL)
	assert_eq(cap.targetable.faction, Factions.RAIDERS)
	assert_almost_eq(cap.damageable.hull.max_hp, cap.spec.hull_max, 1e-3, "hull points only (Q28)")
	assert_true(cap.can_open_jump_point(), "it opens its own jump points")
	assert_true(JumpCapability.can_open(cap))
	assert_eq(cap.guns().size() + cap.interceptors().size() + cap.beams().size(), 0, "no weapons (Q25)")
	assert_eq(cap.linear_damp, 0.0)
	assert_eq(cap.angular_damp, 0.0)
	assert_eq(cap.linear_damp_mode, RigidBody3D.DAMP_MODE_REPLACE, "zero damping")
	var manifest: Dictionary = MeshAssets.read_manifest("raider_strike_carrier")
	var shapes: int = 0
	var hulls: int = 0
	for child: Node in cap.get_children():
		if child is CollisionShape3D:
			shapes += 1
			hulls += 1 if (child as CollisionShape3D).shape is ConvexPolygonShape3D else 0
	var listed: int = 0
	for piece: Dictionary in (manifest["collision"] as Dictionary)["pieces"]:
		listed += (piece["shapes"] as Array).size()
	assert_eq(shapes, listed, "every shape of the manifest's compound")
	assert_gt(hulls, 30, "the rings are convex sectors, not one box")
	assert_eq(cap.damageable.shapes.size(), shapes, "and a hit volume for each")
	var dims: Dictionary = manifest["dimensions_m"]
	assert_almost_eq(cap.length_m(), float(dims["length"]), 0.5, "the class's box is the hull's")
	assert_almost_eq(2.0 * cap.half_extents().x, float(dims["span"]), 0.5)
	assert_almost_eq(2.0 * cap.half_extents().y, float(dims["height"]), 0.5)
	assert_not_null(cap.dock)
	assert_eq(cap.dock.cradles.count(), 18, "eighteen cradles")
	assert_false(cap.jump_anchor.is_empty(), "and where it opens its point")
	assert_lt((cap.jump_anchor["position"] as Vector3).z, -200.0, "ahead of its bow")


func test_its_engines_and_helm_hold_a_course_and_turn_it() -> void:
	var cap: CapitalStandin = CapitalStandin.create(CapitalStandin.STRIKE_CARRIER, Factions.RAIDERS, "STRIKE 2", Vector3.ZERO)
	cap.world = main.world
	main.world.spawn(cap, main.world.to_universe(Vector3(0.0, 3000.0, 0.0)), Basis.IDENTITY)
	await wait_physics_frames(2)
	cap.cruise_velocity = cap.linear_velocity + Vector3(0.0, 0.0, -20.0)
	cap.heading = Vector3.LEFT
	var v0: Vector3 = cap.linear_velocity
	for i: int in 1200:
		cap.step_engines(1.0 / 60.0)  # forces are re-applied every tick
		await get_tree().physics_frame
	assert_almost_eq((cap.linear_velocity - v0).z, -20.0, 1.5, "its engines brought it to the cruise it was given")
	assert_gt((-cap.global_basis.z).dot(Vector3.LEFT), 0.15, "its helm is turning the bow to port")
	assert_lt(cap.angular_velocity.length(), deg_to_rad(cap.spec.rate_max.y) + 0.01, "no faster than its turn rate")
	var speed: float = cap.linear_velocity.length()
	for i: int in 120:
		await get_tree().physics_frame  # no force applied: nothing slows it
	assert_almost_eq(cap.linear_velocity.length(), speed, 1e-3, "it coasts: no damping")


func test_it_jumps_in_with_its_fighters_docked_and_launches_them() -> void:
	assert_true(_run("transit docked").ok)
	assert_eq(carriers.runs().size(), 1)
	var run: CarrierRun = carriers.runs()[0]
	var cap: CapitalStandin = run.carrier
	assert_eq(cap.ship_class, CapitalStandin.STRIKE_CARRIER, "the raiders' raids come behind the strike carrier")
	assert_eq(run.arrival.opener, cap, "it opened the point itself")
	assert_eq(cap.dock.docked_count(), 6, "its fighters ride in on its cradles (Q29)")
	assert_eq(run.fighters.size(), 6)
	for body: RigidBody3D in run.fighters:
		assert_false(body.is_visible_in_tree(), "a docked fighter is out of play")
		assert_false(VortexTransits.of(main.world).is_passing(body), "and flies no funnel of its own")
	await _fly(60.0, func() -> bool: return run.state == CarrierRun.State.STANDOFF)
	assert_eq(run.state, CarrierRun.State.STANDOFF, "clear of its point and its fighters out, it stands off")
	assert_eq(cap.dock.docked_count(), 0)
	assert_eq(cap.dock.launches, 6)
	assert_eq(carriers.fighters_launched, 6)
	for body: RigidBody3D in run.fighters:
		assert_true(body.is_visible_in_tree(), "launched: in play")
		assert_false(cap.dock.is_handling(body as Ship), "and on its own")
		assert_gt(body.global_position.distance_to(cap.global_position), 30.0, "clear of the hull")
		assert_false(Damageable.of(body).hull.destroyed, "unhurt by its launch")
	assert_eq(cap.damageable.hull.fraction(), 1.0, "nothing scraped the carrier")


func test_it_calls_its_fighters_back_and_jumps_out_with_them() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	var free_before: int = main.ships.free_count(ShipPool.DEFAULT_TYPE)
	assert_true(_run("carrier charge").ok)  # as if its drive's recharge had passed
	assert_true(_run("carrier recall").ok)
	await _fly(5.0, func() -> bool: return run.state == CarrierRun.State.FLEEING)
	assert_eq(run.state, CarrierRun.State.FLEEING)
	assert_eq(run.flee_reason, CarrierTactics.FLEE_RAID_OVER)
	assert_eq(run.move, CarrierTactics.MOVE_WAIT, "its drive ready, it holds still for its fighters")
	assert_eq(cap.dock.returning_count() + cap.dock.docked_count(), 6, "every fighter is called back to a cradle")
	await _fly(float(run.options["wait_s"]) + 5.0, func() -> bool: return run.state == CarrierRun.State.LEAVING)
	assert_eq(run.state, CarrierRun.State.LEAVING)
	assert_eq(run.recovered, 6, "all six docked again within its wait (Q27)")
	assert_eq(run.left_behind, 0)
	assert_not_null(run.departure, "it opened its own point to leave by")
	assert_eq(run.departure.opener, cap)
	var departed: int = carriers.carriers_departed
	await _fly(70.0, func() -> bool: return carriers.carriers_departed > departed)
	assert_eq(carriers.carriers_departed, departed + 1, "it went through its point")
	assert_eq(run.left_via, CarrierRun.VIA_POINT)
	assert_eq(carriers.gate_departures, 0)
	assert_lt(SimClock.now() - run.state_at_s, CarrierJumps.LEAVE_LIMIT_S, "flying through it, not giving up on a point that collapsed")
	assert_lt(SimClock.now() - run.state_at_s, 45.0, "taken down its funnel in seconds, as it came out: no crawl at its cruise")
	assert_eq(carriers.free_count(), carriers.size(), "and is back in its pool")
	assert_eq(main.ships.free_count(ShipPool.DEFAULT_TYPE), free_before + 6, "its docked fighters went back to theirs")
	assert_eq(cap.dock.docked_count(), 0)
	assert_eq(cap.damageable.hull.fraction(), 1.0, "no fighter scraped it coming home")


func test_a_fighter_not_home_in_time_is_left_behind() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	run.options["wait_s"] = 0.5
	var far: Ship = run.fighters[0] as Ship
	far.global_position = cap.global_position + Vector3(0.0, 9000.0, 0.0)  # too far to be home in half a second
	assert_true(_run("carrier charge").ok)
	assert_true(_run("carrier recall").ok)
	await _fly(20.0, func() -> bool: return run.state == CarrierRun.State.LEAVING)
	assert_eq(run.state, CarrierRun.State.LEAVING, "it did not wait")
	await _fly(45.0, func() -> bool: return run.left_behind > 0)  # decided as it crosses its point's mouth, 650 m off its bow
	assert_gt(run.left_behind, 0, "too far to follow it through its point within the window (Q11)")
	assert_false(cap.dock.is_handling(far), "the fighter is let go")
	assert_true(far.is_visible_in_tree(), "and flies on")
	assert_false(run.fighters.has(far), "no longer its own")
	assert_eq(cap.dock.returning_count(), 0)


func test_a_ship_sent_through_its_departure_point_is_spared_by_it_until_it_is_let_go() -> void:
	# A pilot keeps clear of a funnel, and a closing funnel kills, unless the ship is going in on purpose.
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	run.options["wait_s"] = 0.5
	var far: Ship = run.fighters[0] as Ship
	far.global_position = cap.global_position + Vector3(0.0, 9000.0, 0.0)
	assert_true(_run("carrier charge").ok)
	assert_true(_run("carrier recall").ok)
	await _fly(20.0, func() -> bool: return run.state == CarrierRun.State.LEAVING)
	var point: JumpVortex = run.departure
	assert_not_null(point)
	if point == null:
		return
	assert_true(point.spares(cap), "its opener")
	assert_false(point.spares(far), "a ship not going in keeps clear")
	carriers.send_through_point(far, point, func(_body: Node3D) -> void: pass)
	assert_true(point.spares(far), "sent through, it is let in")
	carriers.cancel_departure(far)
	assert_false(point.spares(far), "let go, it keeps clear again")
	assert_true(point.spares(cap), "and the opener still goes in")


func test_its_craft_still_out_follow_it_through_its_own_point_within_the_window() -> void:
	# Q11: craft not home as the carrier crosses its point's mouth follow it in when they can reach the mouth within 20 s; the
	# point holds for them that long at most. One 50 km out stays. The near ones start far enough astern to be still on their
	# way home when it crosses, about half a minute after it starts to leave.
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	run.options["wait_s"] = 0.5
	var near: Array[Ship] = _put_behind(run, cap.global_transform, [5500.0, 5650.0, 5800.0])
	var far: Ship = run.fighters[3] as Ship
	far.reset_to(Transform3D(far.global_basis, cap.global_position + Vector3(0.0, 50000.0, 0.0)))
	assert_true(_run("carrier charge").ok)
	assert_true(_run("carrier recall").ok)
	var departed: int = carriers.carriers_departed
	await _fly(90.0, func() -> bool: return carriers.carriers_departed > departed)
	assert_eq(carriers.carriers_departed, departed + 1, "through its own point")
	assert_eq(run.left_via, CarrierRun.VIA_POINT)
	await _fly(40.0, func() -> bool: return run.followed + run.left_behind + run.recovered == 6)
	gut.p("followed %d, left behind %d, aboard %d" % [run.followed, run.left_behind, run.recovered])
	assert_eq(run.followed + run.left_behind + run.recovered, 6, "every craft aboard, followed or left")
	assert_gt(run.followed, 0, "craft still out followed it in")
	assert_gt(run.left_behind, 0, "the far one stayed")
	assert_false(cap.dock.is_handling(far), "the far one is let go")
	for ship: Ship in near:
		assert_true(not ship.is_visible_in_tree() or not run.fighters.has(ship), "%s went in or was let go" % ship.name)
	assert_eq(carriers.maneuvers.fighters_followed, run.followed)


func test_its_craft_still_out_follow_it_through_the_gate_within_the_window() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	var gate: Jumpgate = main.gates.gate()
	cap.global_transform = Transform3D(Basis.looking_at(gate.global_basis.z, gate.global_basis.y),
			gate.global_transform * Vector3(0.0, 0.0, -600.0))
	cap.linear_velocity = main.world.rest_velocity()
	cap.reset_physics_interpolation()
	# Three far enough back to be still on their way home as it crosses, near enough to follow; the other three stay 50 km off.
	_put_behind(run, cap.global_transform, [4600.0, 4750.0, 4900.0])
	assert_true(_run("carrier recall").ok)
	await _fly(150.0, func() -> bool: return carriers.gate_departures > 0)
	assert_eq(carriers.gate_departures, 1, "the carrier through the gate's vortex")
	await _fly(40.0, func() -> bool: return run.followed + run.left_behind + run.recovered == 6)
	gut.p("followed %d, left behind %d, aboard %d" % [run.followed, run.left_behind, run.recovered])
	assert_eq(run.followed + run.left_behind + run.recovered, 6, "every craft aboard, followed or left")
	assert_gt(run.followed, 0, "craft still out followed it through the gate")
	assert_gte(run.left_behind, 3, "the far ones stayed")
	# One still racing for its cradle as the carrier crosses may be too fast and too far off the axis to stop short: it crosses
	# beside the mouth (a miss), goes round, and stays if that takes past the window.
	gut.p("misses at the gate: %d" % gate.missed)
	assert_true(gate.traffic.tickets.is_empty(), "nothing left asking")


# Puts the run's first fighters `behind_m` behind `frame`'s origin along its +Z (astern of a carrier facing -Z), flying on.
# Puts the carrier's first fighters `behind_m` astern of `frame`, at rest. Each of its fighters gets a pilot that can fly a
# way out (the console's raiders come pilotless; a pilotless craft stays).
func _put_behind(run: CarrierRun, frame: Transform3D, behind_m: Array) -> Array[Ship]:
	for k: int in run.fighters.size():
		var driver: AiPilotDriver = CarrierPads.driver_of(run.fighters[k])
		driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "raider"}, UniversePos.new(), 40 + k)["brain"]
	var out: Array[Ship] = []
	for k: int in behind_m.size():
		var ship := run.fighters[k] as Ship
		ship.reset_to(Transform3D(frame.basis, frame * Vector3(120.0 * float(k - 1), 0.0, float(behind_m[k]))))
		ship.linear_velocity = main.world.rest_velocity()
		out.append(ship)
	return out


func test_its_fighters_go_home_when_only_three_of_the_raid_are_left() -> void:
	# D83: at three left they are all called home; every survivor docked, the carrier flees.
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	var raid: Array[RigidBody3D] = run.fighters.duplicate()
	_kill(raid[0])
	_kill(raid[1])
	await _fly(2.0)
	assert_eq(cap.dock.returning_count(), 0, "four of six left: they fight on")
	assert_lt(run.recalled_at_s, 0.0)
	_kill(raid[2])
	await _fly(2.0, func() -> bool: return run.recalled_at_s >= 0.0)
	assert_gte(run.recalled_at_s, 0.0, "three left: called home")
	assert_eq(cap.dock.returning_count(), 3, "all three of them")
	assert_eq(run.state, CarrierRun.State.STANDOFF, "the carrier stands off while they come")
	await _fly(float(run.options["wait_s"]) + 5.0, func() -> bool: return run.state == CarrierRun.State.FLEEING)
	assert_eq(run.state, CarrierRun.State.FLEEING, "every survivor docked: it flees")
	assert_eq(run.flee_reason, CarrierTactics.FLEE_ALL_DOCKED)
	assert_eq(cap.dock.docked_count(), 3)
	assert_eq(run.left_behind, 0)
	assert_eq(cap.damageable.hull.fraction(), 1.0, "unhurt: it fled for its fighters' sake alone")


func test_with_every_fighter_lost_it_flees() -> void:
	var run: CarrierRun = await _bring_in_docked()
	for body: RigidBody3D in run.fighters.duplicate():
		_kill(body)
	await _fly(3.0, func() -> bool: return run.state == CarrierRun.State.FLEEING)
	assert_eq(run.state, CarrierRun.State.FLEEING)
	assert_eq(run.flee_reason, CarrierTactics.FLEE_ALL_DOCKED, "no survivor is left to wait for")


func test_it_flees_once_it_has_taken_half_its_hull_in_damage() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	_hull_to(cap, 0.55)
	await _fly(2.0)
	assert_eq(run.state, CarrierRun.State.STANDOFF, "45 % damage: it stays")
	_hull_to(cap, 0.5)
	await _fly(3.0, func() -> bool: return run.state == CarrierRun.State.FLEEING)
	assert_eq(run.state, CarrierRun.State.FLEEING, "50 % damage: it flees (D83)")
	assert_eq(run.flee_reason, CarrierTactics.FLEE_HURT)
	assert_eq(cap.dock.returning_count() + cap.dock.docked_count(), 0,
			"under attack with its drive empty it keeps its fighters out (the play-test rules of 2026-11-20)")
	assert_true(_run("carrier charge").ok)
	await _fly(2.0, func() -> bool: return cap.dock.returning_count() + cap.dock.docked_count() == 6)
	assert_eq(cap.dock.returning_count() + cap.dock.docked_count(), 6, "able to jump, it calls every fighter home")
	assert_true(_run("carrier hurt").ok)
	assert_lt(cap.damageable.hull.fraction(), float(run.options["retreat_hull"]), "the console's `hurt` takes it under the same share")


func test_with_its_drive_recharging_it_runs_for_the_gate_and_gets_away() -> void:
	# D83: the gate needs no drive. Put 2.5 km in front of the gate with its fighters far behind, it runs in and is gone.
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	var gate: Jumpgate = main.gates.gate()
	assert_not_null(gate, "free flight has its jumpgate")
	cap.global_transform = Transform3D(Basis.looking_at(gate.global_basis.z, gate.global_basis.y),
			gate.global_transform * Vector3(200.0, 0.0, -2500.0))
	cap.linear_velocity = main.world.rest_velocity()
	cap.reset_physics_interpolation()
	run.options["wait_s"] = 5.0
	assert_gt(JumpCapability.recharge_left_s(cap, SimClock.now()), 120.0, "its drive is far from recharged")
	assert_true(_run("carrier recall").ok)
	await _fly(5.0, func() -> bool: return run.move == CarrierTactics.MOVE_GATE)
	assert_eq(run.state, CarrierRun.State.FLEEING)
	assert_eq(run.move, CarrierTactics.MOVE_GATE, "still recharging: it runs for the gate")
	assert_eq(run.gate, gate)
	assert_null(run.departure, "it opens no point of its own")
	var opened: int = main.gates.console_points.opened
	var meter: Node = (preload("res://tests/fixtures/gate_crossing_meter.gd") as GDScript).call("attach", self, gate)
	meter.call("watch", cap)
	await _fly(150.0, func() -> bool: return carriers.gate_departures > 0)
	gut.p("the carrier at the plane: %s" % [meter.get("crossings")])
	assert_eq((meter.get("crossings") as Array).size(), 1, "into the open mouth once")
	assert_lte(float(meter.call("worst_deg")), GateFacing.JUMP_FACING_DEG, "its bow on the gate's axis at the plane (Q14)")
	assert_eq(carriers.gate_departures, 1, "through the gate's vortex")
	assert_eq(run.left_via, CarrierRun.VIA_GATE)
	assert_eq(run.state, CarrierRun.State.DONE)
	assert_eq(main.gates.console_points.opened, opened, "no jump point was opened for it")
	assert_false(JumpCapability.drive_ready(cap, SimClock.now()), "its drive was still recharging")
	assert_eq(run.left_behind, 6, "its fighters, 50 km behind, were not home in time (Q30)")
	assert_eq(carriers.free_count(), carriers.size(), "it is back in its pool")
	assert_false(cap.damageable.hull.destroyed)


func test_with_no_gate_it_runs_until_its_drive_is_ready_then_jumps() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	main.gates.gate().remove_from_group(Jumpgate.GROUP)  # a place with no gate
	run.options["wait_s"] = 1.0
	assert_true(_run("carrier recall").ok)
	await _fly(5.0, func() -> bool: return run.move == CarrierTactics.MOVE_RUN)
	assert_eq(run.move, CarrierTactics.MOVE_RUN, "no gate and no drive: it runs")
	var v0: Vector3 = cap.linear_velocity
	var departed: int = carriers.carriers_departed
	await _fly(25.0)
	assert_eq(run.state, CarrierRun.State.FLEEING, "it cannot leave yet")
	assert_null(run.departure)
	assert_eq(carriers.carriers_departed, departed)
	assert_gt((cap.linear_velocity - v0).length(), CarrierJumps.CARRIER_SPEED_MPS, "faster than its cruise")
	var status: ConsoleResult = _run("carrier status")
	assert_string_contains(status.lines[0], "recharging")
	assert_string_contains(status.lines[0], "flees (raid_over: run)")
	assert_gt(float(DebugConsole.registry.read("carriers.drive_left_s")["value"]), 0.0)
	assert_true(_run("carrier charge").ok)
	await _fly(60.0, func() -> bool: return run.state == CarrierRun.State.LEAVING)
	assert_eq(run.state, CarrierRun.State.LEAVING, "its drive ready, it slows onto its bow and opens its own point")
	assert_not_null(run.departure)
	await _fly(70.0, func() -> bool: return carriers.carriers_departed > departed)
	assert_eq(carriers.carriers_departed, departed + 1)
	assert_eq(run.left_via, CarrierRun.VIA_POINT)
	assert_lt(SimClock.now() - run.state_at_s, CarrierJumps.LEAVE_LIMIT_S, "through its point, not given up on")
	assert_eq(carriers.gate_departures, 0)


func test_a_carrier_with_no_cradles_holds_its_course_until_its_drive_has_recharged() -> void:
	carriers.ensure_free(CarrierJumps.DEFAULT_CLASS)
	var points: JumpPointPool = main.gates.console_points
	var at: Vector3 = main.ship.global_position + Vector3(0.0, 0.0, -3000.0)
	var run: CarrierRun = carriers.run_for(points, main.world.to_universe(at), Vector3.RIGHT, Factions.EARTH_ALLIANCE,
			{"class": "cruiser"})
	assert_not_null(run)
	var cap: CapitalStandin = run.carrier
	assert_eq(cap.ship_class, &"cruiser")
	assert_false(JumpCapability.drive_ready(cap, SimClock.now()), "the jump in emptied its drive")
	var departed: int = carriers.carriers_departed
	await _fly(20.0)
	assert_eq(run.state, CarrierRun.State.HOLDING, "its drive recharging, it holds its course")
	assert_null(run.departure)
	assert_false(run.arrival.held, "its arrival point let go to close by its timing")
	assert_eq(points.collapses, 0, "not collapsed by its moving off")
	cap.jump_drive.charge()
	await _fly(3.0, func() -> bool: return run.state == CarrierRun.State.LEAVING)
	assert_eq(run.state, CarrierRun.State.LEAVING, "recharged, it opens its point out")
	await _fly(30.0, func() -> bool: return carriers.carriers_departed > departed)
	assert_eq(carriers.carriers_departed, departed + 1)


# Whether `ship` is held by `dock` and still flying home (not yet drawn in).
func _flying_home(dock: CarrierDock, ship: Ship) -> bool:
	for entry: Dictionary in dock.held_entries():
		if entry["ship"] == ship:
			return bool(entry["returning"]) and bool(entry["flying"])
	return false


func test_a_fighter_coming_home_holds_for_a_launch_beside_its_pad_and_a_launch_waits_for_one_coming_home() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap: CapitalStandin = run.carrier
	var dock: CarrierDock = cap.dock
	run.options["recall_left"] = 0  # only the test calls its fighters home
	var a: Ship = run.fighters[0] as Ship
	var b: Ship = run.fighters[1] as Ship
	var c: Ship = run.fighters[2] as Ship
	assert_true(dock.dock_now(b), "one fighter back on a pad at once")
	var pad_b: int = dock.cradles.first_in(CarrierCradles.State.DOCKED)
	var pad_a: int = -1
	for i: int in dock.cradles.count():
		if i != pad_b and dock.cradles.positions[i].distance_to(dock.cradles.positions[pad_b]) < HangarTraffic.PAD_NEAR_M:
			pad_a = i
			break
	assert_gt(pad_a, -1, "a pad beside it")
	if pad_a < 0:
		return
	assert_true(dock.recall_to(a, pad_a))
	var to_approach: Callable = func(ship: Ship, pad: int) -> float:
		return ship.global_position.distance_to(cap.global_transform * dock.cradles.approach_point(pad))
	await _fly(120.0, func() -> bool: return float(to_approach.call(a, pad_a)) < 15.0)
	assert_eq(dock.scramble(), 1, "the pad beside it launches at once (a scramble is one group sent at once)")
	var waited: Array[bool] = [false]
	var cut_in: Array[bool] = [false]
	await _fly(90.0, func() -> bool:
		if dock.is_handling(b) and not _flying_home(dock, a):
			cut_in[0] = true
		if dock.is_handling(b) and _flying_home(dock, a) and float(to_approach.call(a, pad_a)) < 40.0:
			waited[0] = true
		return dock.is_docked(a))
	assert_true(waited[0], "it held by its approach point while the launch beside it was leaving (Q142)")
	assert_false(cut_in[0], "and was not drawn in meanwhile")
	assert_true(dock.is_docked(a), "it docked once the launch had left")
	assert_true(dock.dock_now(b), "the launched fighter back on a pad")
	var pad_c: int = dock.cradles.first_in(CarrierCradles.State.FREE)
	assert_true(dock.recall_to(c, pad_c))
	await _fly(120.0, func() -> bool: return float(to_approach.call(c, pad_c)) < HangarTraffic.RETURN_CLEAR_M - 50.0)
	assert_eq(dock.launch_all(), 2, "the two fighters on their pads are told to launch")
	var early: Array[bool] = [false]
	await _fly(120.0, func() -> bool:
		if _flying_home(dock, c) and (not dock.is_docked(a) or not dock.is_docked(b)):
			early[0] = true
		return dock.is_docked(c) and not dock.is_docked(a) and not dock.is_docked(b) and dock.busy_count() == 0)
	assert_false(early[0], "no launch while a fighter came home within %.0f m of its pad" % HangarTraffic.RETURN_CLEAR_M)
	assert_true(dock.is_docked(c), "it docked")
	assert_false(dock.is_docked(a) or dock.is_docked(b), "and the launches went after")
