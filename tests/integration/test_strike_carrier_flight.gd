extends StrikeCarrierCase
## The raiders' strike carrier in flight: standing off outside the station's guns, never sitting still, the run for the
## gate, backing away from an attacker, a hurt fighter called back, being destroyed and the console.


# --- what a play-test found ----------------------------------------------------------------------------------------------


func _station() -> Station:
	return get_tree().get_nodes_in_group(Station.GROUP)[0] as Station


# The carrier's speed against the frame's rest, m/s.
func _speed(cap: CapitalBody) -> float:
	return (cap.linear_velocity - main.world.rest_velocity()).length()


func test_far_from_the_player_its_launched_fighters_stay_its_own() -> void:
	# The bug: beyond the tier's radius its launched fighters were parked in the low-attention tier, read as lost, and the
	# carrier called the rest home or fled at once ("it launched only a few").
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	main.ship.global_position += Vector3(0.0, 14000.0, 0.0)  # the raid is now well beyond the tier's 10 km
	await _fly(60.0, func() -> bool: return run.state == CarrierRun.State.STANDOFF)
	await _fly(15.0)
	assert_eq(run.state, CarrierRun.State.STANDOFF, "it stands off: nobody is lost")
	assert_lt(run.recalled_at_s, 0.0, "and nobody is called home")
	assert_eq(cap.pads.launches, 6, "all six were launched")
	assert_eq(cap.pads.returning_count() + cap.pads.docked_count(), 0)
	for body: RigidBody3D in run.fighters:
		assert_true(body.is_visible_in_tree(), "a launched fighter flies on its own body")
		assert_false(body.has_meta(TierDirector.TIER_META), "not parked in the tier")
		assert_true((body as Ship).tier_exempt, "exempt while it is the carrier's")
	var one: Ship = run.fighters[0] as Ship
	run.options["wait_s"] = 0.5
	one.global_position = cap.global_position + Vector3(9000.0, 0.0, 0.0)
	assert_true(_run("carrier charge").ok)
	assert_true(_run("carrier recall").ok)
	await _fly(60.0, func() -> bool: return run.left_behind > 0)  # decided as it crosses its point's mouth, 650 m off its bow
	assert_gt(run.left_behind, 0)
	assert_false(one.tier_exempt, "left behind, it is the tier's again")


func test_hit_with_its_drive_empty_it_launches_every_docked_fighter_at_once() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	await _fly(30.0, func() -> bool: return run.state == CarrierRun.State.HOLDING)
	assert_eq(cap.pads.docked_count(), 6, "clear of its point, its fighters still on their cradles")
	assert_false(JumpCapability.drive_ready(cap, SimClock.now()), "the jump in emptied its drive")
	_hull_to(cap, 0.97)
	await _fly(0.2)
	assert_eq(cap.pads.docked_count(), 0, "hit, and unable to jump away: every cradle lets go")
	assert_eq(cap.pads.busy_count(), 6, "all six leaving together (one at a time takes 2 s to start and 1.75 s more)")
	await _fly(10.0, func() -> bool: return cap.pads.launches == 6)
	assert_eq(cap.pads.launches, 6)
	assert_eq(carriers.fighters_launched, 6)
	for body: RigidBody3D in run.fighters:
		assert_false(Damageable.of(body).hull.destroyed, "unhurt by leaving together")


func test_it_flies_on_while_its_fighters_leave() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	await _fly(30.0, func() -> bool: return run.state == CarrierRun.State.HOLDING and cap.pads.busy_count() > 0)
	assert_eq(run.state, CarrierRun.State.HOLDING, "its fighters are leaving")
	var straight: Vector3 = cap.cruise_velocity
	var steered: Array[float] = [0.0]
	await _fly(20.0, func() -> bool:
		steered[0] = maxf(steered[0], (cap.cruise_velocity - straight).length())
		return run.state != CarrierRun.State.HOLDING)
	assert_gt(steered[0], 1.0, "it did not wait for the last of them, m/s off its course out of the point")
	assert_eq(cap.pads.launches, 6)
	for body: RigidBody3D in run.fighters:
		assert_eq(Damageable.of(body).hull.fraction(), 1.0, "none is scratched")


func test_hit_with_its_drive_ready_it_launches_them_in_turn() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	await _fly(30.0, func() -> bool: return run.state == CarrierRun.State.HOLDING)
	assert_true(_run("carrier charge").ok)
	_hull_to(cap, 0.97)
	await _fly(0.2)
	assert_gte(cap.pads.docked_count(), 5, "able to jump away, it is not cornered: no scramble")


func test_cornered_it_throws_out_the_fighters_it_had_called_home() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var raid: Array[RigidBody3D] = run.fighters.duplicate()
	for i: int in 3:
		_kill(raid[i])
	await _fly(float(run.options["wait_s"]) + 5.0, func() -> bool: return cap.pads.docked_count() == 3)
	assert_eq(cap.pads.docked_count(), 3, "three left: home and docked")
	_hull_to(cap, 0.9)
	await _fly(1.0, func() -> bool: return cap.pads.docked_count() == 0)
	assert_eq(cap.pads.docked_count(), 0, "under attack with its drive empty: out again, all three")
	await _fly(6.0)
	assert_eq(cap.pads.returning_count() + cap.pads.docked_count(), 0, "and not called home while that lasts")
	assert_true(_run("carrier charge").ok)
	await _fly(3.0, func() -> bool: return cap.pads.returning_count() + cap.pads.docked_count() == 3)
	assert_eq(cap.pads.returning_count() + cap.pads.docked_count(), 3, "able to jump, it calls them home again")
	var departed: int = carriers.carriers_departed
	await _fly(float(run.options["wait_s"]) + 90.0, func() -> bool: return carriers.carriers_departed > departed)
	assert_eq(carriers.carriers_departed, departed + 1, "and jumps out")
	assert_gte(run.recovered, 2, "with those that made it aboard")


func test_called_home_from_far_off_they_reach_a_carrier_that_is_turning() -> void:
	# Found with the weave: the docking path followed the carrier's turn at any range, so a fighter kilometres out was asked
	# for hundreds of m/s sideways and flew away for ever (the wave never ended).
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var raid: Array[RigidBody3D] = run.fighters.duplicate()
	var side: Vector3 = cap.global_basis.x
	if side.dot(_station().global_position - cap.global_position) > 0.0:
		side = -side  # the station would stand in their way home
	for i: int in raid.size():
		raid[i].global_position = cap.global_position + side * 9000.0 + cap.global_basis.y * 200.0 * float(i)
		raid[i].linear_velocity = cap.linear_velocity
	main.ship.global_position = cap.global_position - side * 15000.0  # nobody near for it to back away from
	for i: int in 3:
		_kill(raid[i])
	await _fly(3.0, func() -> bool: return cap.pads.returning_count() == 3)
	assert_eq(cap.pads.returning_count(), 3, "three left, 9 km out: called home")
	await _fly(8.0)
	await _settle(cap)  # its helm and engines settle onto the course it holds for them
	var course: Vector3 = cap.linear_velocity - main.world.rest_velocity()
	var bow: Vector3 = -cap.global_basis.z
	var swung: float = 0.0
	var veered: float = 0.0
	var furthest: float = 0.0
	for i: int in 40:
		await _fly(5.0, func() -> bool: return cap.pads.docked_count() == 3)
		if cap.pads.returning_count() > 0:
			swung = maxf(swung, rad_to_deg(bow.angle_to(-cap.global_basis.z)))
			veered = maxf(veered, rad_to_deg(course.angle_to(cap.linear_velocity - main.world.rest_velocity())))
			assert_gt(_speed(cap), 0.5 * float(run.options["weave_mps"]), "under way all the while")
		for k: int in range(3, raid.size()):
			if not JumpCapability.is_destroyed(raid[k]) and not cap.pads.is_docked(raid[k] as Ship):
				furthest = maxf(furthest, raid[k].global_position.distance_to(cap.global_position))
		if cap.pads.docked_count() == 3:
			break
	assert_eq(cap.pads.docked_count(), 3, "all three made it home")
	assert_lt(swung, 10.0, "the carrier held its heading for them (%.0f degrees)" % swung)
	assert_lt(veered, 15.0, "and a steady course (%.0f degrees)" % veered)
	assert_lt(furthest, 9500.0, "none flew off on the way (%.0f m)" % furthest)
	assert_eq(cap.damageable.hull.fraction(), 1.0, "and none rammed it")


func test_standing_off_it_stays_outside_the_stations_guns() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var station: Station = _station()
	var reach_m: float = station.grid.reach_m()
	var margin_m: float = float(run.options["grid_margin_m"])
	assert_gt(reach_m, 6000.0, "the heavy cannons reach 6 km from their mounts")
	var out: Vector3 = (cap.global_position - station.global_position).normalized()
	cap.global_position = station.global_position + out * (reach_m + 0.4 * margin_m)  # inside the margin it keeps
	cap.linear_velocity = main.world.rest_velocity()
	main.ship.global_position = cap.global_position + out * 12000.0  # nobody near to move it
	var nearest: float = INF
	for i: int in 24:
		await _fly(5.0)
		nearest = minf(nearest, cap.global_position.distance_to(station.global_position))
	assert_gt(nearest, reach_m, "never inside the reach of the guns (%.0f m, reach %.0f m)" % [nearest, reach_m])
	assert_gt(cap.global_position.distance_to(station.global_position), reach_m + margin_m - 400.0, "and back out by its margin")
	assert_eq(run.state, CarrierRun.State.STANDOFF)


func test_it_never_sits_still() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var station: Station = _station()
	var out: Vector3 = (cap.global_position - station.global_position).normalized()
	cap.global_position = station.global_position + out * (station.grid.reach_m() + float(run.options["grid_margin_m"]) + 8000.0)
	cap.linear_velocity = main.world.rest_velocity()
	main.ship.global_position = cap.global_position + out * 12000.0  # nothing to back away from, nothing to keep clear of
	await _fly(20.0)
	var weave_mps: float = float(run.options["weave_mps"])
	var first: Vector3 = cap.linear_velocity - main.world.rest_velocity()
	var turned: float = 0.0
	for i: int in 30:
		await _fly(3.0)
		assert_between(_speed(cap), 0.5 * weave_mps, CarrierJumps.CARRIER_SPEED_MPS, "always under way, slowly")
		turned = maxf(turned, rad_to_deg(first.angle_to(cap.linear_velocity - main.world.rest_velocity())))
	assert_gt(turned, 90.0, "and its course keeps turning: a weave, not a straight line")
	assert_eq(run.state, CarrierRun.State.STANDOFF)
	assert_true(_run("carrier charge").ok)
	assert_true(_run("carrier recall").ok)
	await _fly(3.0, func() -> bool: return run.move == CarrierTactics.MOVE_WAIT)
	assert_eq(run.move, CarrierTactics.MOVE_WAIT)
	await _fly(4.0)
	assert_gt(_speed(cap), 0.5 * weave_mps, "waiting for its fighters it still does not sit still")


func test_its_run_for_the_gate_goes_round_the_stations_guns() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var station: Station = _station()
	var gate: Jumpgate = main.gates.gate()
	var keep_m: float = station.grid.reach_m() + float(run.options["grid_margin_m"])
	var from_gate: Vector3 = (station.global_position - gate.global_position).normalized()
	cap.global_position = station.global_position + from_gate * (keep_m + 3000.0)  # the station lies between it and the gate
	cap.linear_velocity = main.world.rest_velocity()
	main.ship.global_position = cap.global_position + from_gate * 20000.0
	run.options["wait_s"] = 1.0
	assert_true(_run("carrier recall").ok)
	await _fly(5.0, func() -> bool: return run.move == CarrierTactics.MOVE_GATE)
	assert_eq(run.move, CarrierTactics.MOVE_GATE, "its drive recharging, it runs for the gate")
	var course: Vector3 = (cap.cruise_velocity - main.world.rest_velocity()).normalized()
	var to_station: Vector3 = station.global_position - cap.global_position
	var miss_m: float = (to_station - course * to_station.dot(course)).length()
	assert_gt(miss_m, station.grid.reach_m(), "its course passes outside the guns' reach (%.0f m off the station)" % miss_m)
	assert_gt(course.dot((gate.global_position - cap.global_position).normalized()), 0.5, "while still making for the gate")


func test_it_backs_away_from_an_attacker_with_its_stern_to_it() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var player: Ship = main.ship
	var away: Vector3 = cap.global_basis.x  # the player comes in on its beam, well inside its stand-off
	player.global_position = cap.global_position - away * 0.4 * float(run.options["standoff_m"])
	player.linear_velocity = cap.linear_velocity
	var v0: Vector3 = cap.linear_velocity
	var bow0: float = (-cap.global_basis.z).dot(away)
	await _fly(12.0)
	assert_eq(run.state, CarrierRun.State.STANDOFF, "an attacker alone does not end its raid")
	assert_gt(cap.course_heading().dot(away), 0.95, "its helm turns its stern to the attacker (Q30)")
	assert_gt((-cap.global_basis.z).dot(away), bow0 + 0.1, "and the bow comes round")
	assert_gt((cap.linear_velocity - v0).dot(away), 10.0, "it backs away")


func test_it_comes_about_in_about_seven_seconds_with_craft_on_its_pads_and_coming_home() -> void:
	# The show's carrier turns 180 degrees in about 7 seconds, and no slower while craft dock: an attacker dead ahead, one
	# fighter on its pad and one on its way home, and its stern comes round to the attacker at its helm's 36 degrees a second.
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	run.options["recall_left"] = 0  # only the test calls a fighter home
	var on_pad: Ship = run.fighters[0] as Ship
	var coming: Ship = run.fighters[1] as Ship
	assert_true(cap.pads.dock_now(on_pad), "one fighter on its pad")
	assert_true(cap.pads.recall(coming), "one on its way home")
	assert_almost_eq(cap.spec.rate_max.y, 36.0, 1e-6, "its helm's rate")
	var bow: Vector3 = -cap.global_basis.z
	var player: Ship = main.ship
	player.global_position = cap.global_position + bow * 0.4 * float(run.options["standoff_m"])
	player.linear_velocity = cap.linear_velocity
	var t0: float = SimClock.now()
	var fastest: Array[float] = [0.0]
	var about_s: Array[float] = [INF]
	await _fly(12.0, func() -> bool:
		fastest[0] = maxf(fastest[0], rad_to_deg(cap.angular_velocity.length()))
		if about_s[0] == INF and rad_to_deg((-cap.global_basis.z).angle_to(-bow)) < 10.0:
			about_s[0] = SimClock.now() - t0
		return about_s[0] < INF)
	gut.p("about in %.1f s, at up to %.1f deg/s" % [about_s[0], fastest[0]])
	assert_lt(about_s[0], 8.5, "its bow has come about within 10 degrees in about 7 seconds (%.1f s)" % about_s[0])
	assert_gt(fastest[0], 30.0, "turning at nearly its helm's rate on the way (%.1f deg/s)" % fastest[0])
	assert_lt(fastest[0], 36.0 * 1.02, "and never faster than it")
	assert_true(cap.pads.is_docked(on_pad), "the fighter on its pad rode the turn")
	assert_true(cap.pads.is_handling(coming), "the one coming home is still coming")
	assert_eq(Damageable.of(coming).hull.fraction(), 1.0, "unhurt by the turning hull")
	assert_eq(cap.damageable.hull.fraction(), 1.0)


func test_its_helm_stops_the_turn_on_the_heading_it_was_given() -> void:
	# Coming about, the bow swings past the heading its helm holds by a few degrees only, and lies on it soon after: 9.8
	# degrees and 6.2 s as accepted, held here with a margin a slacker helm would not pass.
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	run.options["recall_left"] = 0
	var bow: Vector3 = -cap.global_basis.z
	var player: Ship = main.ship
	player.global_position = cap.global_position + bow * 0.4 * float(run.options["standoff_m"])
	player.linear_velocity = cap.linear_velocity
	var t0: float = SimClock.now()
	var there: Array[bool] = [false]  # the bow has reached the heading once
	var past_deg: Array[float] = [0.0]
	var off_s: Array[float] = [0.0]  # when the bow was last well off the heading
	await _fly(24.0, func() -> bool:
		# Until its helm is told to come about (the heading it weaves along lies on its bow) the turn has not begun.
		var told: bool = cap.course_heading() != Vector3.ZERO and cap.course_heading().dot(bow) < 0.0
		var off: float = rad_to_deg((-cap.global_basis.z).angle_to(cap.course_heading())) if told else 180.0
		there[0] = there[0] or off < 10.0
		if there[0]:
			past_deg[0] = maxf(past_deg[0], off)
		if off > 5.0:
			off_s[0] = SimClock.now() - t0
		return false)
	gut.p("past its heading by %.1f deg, on it after %.1f s" % [past_deg[0], off_s[0]])
	assert_true(there[0], "it came about")
	assert_lt(past_deg[0], 12.0, "the bow swings past its heading by a few degrees only (%.1f)" % past_deg[0])
	assert_lt(off_s[0], 8.0, "and lies within 5 degrees of it seconds after coming about (%.1f s)" % off_s[0])


func test_a_badly_hurt_fighter_is_called_back_alone() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var hurt: Ship = run.fighters[0] as Ship
	var hull: Damageable = Damageable.of(hurt)
	var keep: float = 0.5 * float(run.options["fighter_return_hull"]) * hull.hull.max_hp
	hull.apply_hit(HitInfo.new(hurt.get_instance_id(), 0, &"", hull.hull.hp - keep, hurt.global_position, Vector3.ZERO, 0.0,
			HitInfo.CAUSE_CONSOLE))
	var scratched: Ship = run.fighters[1] as Ship
	var other: Damageable = Damageable.of(scratched)
	other.apply_hit(HitInfo.new(scratched.get_instance_id(), 0, &"", 0.75 * other.hull.max_hp, scratched.global_position,
			Vector3.ZERO, 0.0, HitInfo.CAUSE_CONSOLE))
	await _fly(2.0)
	assert_almost_eq(float(run.options["fighter_return_hull"]), 0.2, 1e-6, "under 20 % of its hull (D83)")
	assert_false(cap.pads.is_handling(scratched), "at 25 % it fights on")
	assert_true(cap.pads.is_handling(hurt), "under its share of hull it is called back (Q27)")
	assert_eq(cap.pads.returning_count(), 1, "alone")
	await _fly(90.0, func() -> bool: return cap.pads.is_docked(hurt))
	assert_true(cap.pads.is_docked(hurt), "and docks")
	assert_eq(run.state, CarrierRun.State.STANDOFF, "while the raid goes on")


func test_a_carrier_that_stays_still_launches_its_fighters() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	run.then = CarrierJumps.THEN_STAY
	await _fly(60.0, func() -> bool: return run.state == CarrierRun.State.STAYING)
	assert_eq(run.state, CarrierRun.State.STAYING, "it stays in play")
	assert_eq(cap.pads.launches, 6, "with its fighters launched first (Q29)")


func test_destroyed_it_takes_its_docked_fighters_with_it() -> void:
	assert_true(_run("transit docked").ok)
	var run: CarrierRun = carriers.runs()[0]
	var cap := run.carrier as CapitalShip
	await _fly(1.0)
	var docked: Array[RigidBody3D] = run.fighters.duplicate()
	assert_eq(cap.pads.docked_count(), 6)
	var causes: Array[StringName] = []
	Damageable.of(docked[0]).destroyed.connect(func(info: HitInfo) -> void: causes.append(info.cause))
	assert_true(_run("carrier kill").ok)
	await wait_physics_frames(4)
	assert_true(cap.damageable.hull.destroyed)
	assert_eq(cap.pads.lost_docked, 6)
	for body: RigidBody3D in docked:
		assert_true(Damageable.of(body).hull.destroyed, "a docked fighter dies with its carrier (Q28)")
	assert_eq(causes, [HitInfo.CAUSE_CARRIER_LOST] as Array[StringName], "with no one credited")
	assert_eq(carriers.runs().size(), 0, "its run is over")
	assert_false(run.arrival.is_active() and run.arrival.held, "and the point it held collapses")


# The console's raiders have nobody in them: a raider's pilot in each.
func _with_pilots(run: CarrierRun) -> Array[Combatant]:
	var out: Array[Combatant] = []
	for body: RigidBody3D in run.fighters:
		var c: Combatant = main.ships.combatant_of(body as Ship)
		c.driver.brain = BrainFactory.from_behaviour({"type": "ai", "profile": "raider"}, UniversePos.new(), 40 + out.size())["brain"]
		out.append(c)
	return out


func test_with_only_the_station_hostile_about_its_raiders_dock_first() -> void:
	var run: CarrierRun = await _bring_in_docked()
	_with_pilots(run)
	main.ship.reset_to(Transform3D(Basis.IDENTITY, run.carrier.global_position + Vector3(0.0, 30000.0, 0.0)))
	main.ship.linear_velocity = main.world.rest_velocity()
	await _fly(2.0)
	assert_true(_run("carrier charge").ok)
	assert_true(_run("carrier recall").ok)
	await _fly(150.0, func() -> bool: return run.state == CarrierRun.State.DONE)
	assert_null(run.leave, "a station gives no chase")
	assert_eq([run.recovered, run.followed, run.left_behind], [6, 0, 0], "all home before it goes")


func test_hit_in_a_fight_its_raiders_go_out_after_it_and_count_as_gone() -> void:
	var run: CarrierRun = await _bring_in_docked()
	var cap := run.carrier as CapitalShip
	var raiders: Array[Combatant] = _with_pilots(run)
	var facts := MissionFacts.new()
	facts.setup(main.services)
	var lost: Array[Combatant] = []
	main.services.director.ship_destroyed.connect(func(c: Combatant, _info: HitInfo) -> void: lost.append(c))
	assert_true(_run("carrier charge").ok)
	_hull_to(cap, 0.45)
	await _fly(5.0, func() -> bool: return run.leave != null)
	assert_not_null(run.leave, "hurt, it leaves with its fighters in formation")
	assert_string_contains(String(DebugConsole.registry.read("carriers.leaving")["value"]), "of 6 close enough")
	await _fly(150.0, func() -> bool: return run.followed + run.left_behind == 6)
	assert_eq(run.recovered, 0, "nobody docks in a fight")
	assert_eq([run.followed, run.left_behind], [6, 0], "all through its point after it")
	assert_eq(run.left_via, CarrierRun.VIA_POINT)
	assert_eq(lost, [] as Array[Combatant], "none is a loss")
	assert_eq(facts.counts.values().max(), 0, "nor a kill for a mission: %s" % [facts.counts])
	assert_eq(main.ships.alive().filter(func(c: Combatant) -> bool: return c in raiders).size(), 0, "back in their pool")


func test_the_console_reports_the_carrier() -> void:
	assert_false(_run("carrier").ok, "no carrier at work yet")
	assert_true(_run("transit carrier").ok)
	var run: CarrierRun = carriers.runs()[0]
	assert_eq(run.fighters.size(), 2, "two fighters out of its point beside it (Q29)")
	assert_eq(run.carrier.pads.docked_count(), 0)
	var status: ConsoleResult = _run("carrier status")
	assert_true(status.ok)
	assert_string_contains(status.lines[0], "arriving")
	assert_string_contains(status.lines[0], "drive recharging", "the jump in emptied its drive (M8-T08)")
	assert_eq(String(DebugConsole.registry.read("carriers.flee")["value"]), "", "it is not fleeing")
	assert_eq(int(DebugConsole.registry.read("carriers.docked")["value"]), 0)
	assert_eq(String(DebugConsole.registry.read("carriers.state")["value"]), "arriving")
	assert_almost_eq(float(DebugConsole.registry.read("carriers.hull")["value"]), 1.0, 1e-6)
