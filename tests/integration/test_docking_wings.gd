extends DockingCase
## Docking for repair, the wing and the traffic: wingmen dock on the order or below the hull threshold and rejoin, a
## fighter docks only at its own home dock, an AI flight docks by itself, and fighters go first at the bay.


func test_wingmen_dock_on_the_order_and_below_the_hull_threshold_and_rejoin() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var wing: Wing = main.wings.player_wing()
	var two: Combatant = _ship("ALPHA 2")
	var three: Combatant = _ship("ALPHA 3")
	assert_not_null(two)
	assert_not_null(three)
	var slot_two: int = wing.slot_of(two)
	var slot_three: int = wing.slot_of(three)
	var pilot_two: PilotBrain = two.driver.brain
	var pilot_three: PilotBrain = three.driver.brain
	var wing_rams: Array[int] = [0]
	for c: Combatant in [two, three]:
		c.damageable.hit_taken.connect(func(info: HitInfo) -> void:
			wing_rams[0] += 1 if info != null and info.cause == HitInfo.CAUSE_RAM else 0)
	# Nobody damaged: the order is refused, by the key (6) and by the comms menu alike.
	source.hold(InputAdapter.WING_DOCK, 1.0, true)
	await _ticks(2)
	source.release(InputAdapter.WING_DOCK)
	await _ticks(1)
	assert_string_contains(main.docking.last_notice, "NO DAMAGE TO REPAIR")
	assert_eq(main.docking.visits().size(), 0)
	assert_string_contains(HudLayout.compute(main._build_hud_input()).ack_line, "NO DAMAGE TO REPAIR", "the answer is on the HUD's line")
	# ALPHA 2 is hurt but above the threshold: it goes on the order (the comms menu's DOCK).
	_damage(two, 0.7)
	await _ticks(2)
	assert_null(main.docking.visit_of("ALPHA 2"), "above the threshold it stays until ordered")
	assert_true(_run("commsmenu open").ok)
	assert_true(_run("commsmenu pick dock").ok)
	await _ticks(2)
	assert_eq(main.docking.last_notice, "ALPHA 2: COPY, DOCKING FOR REPAIRS")
	assert_eq(main.docking.visit_of("ALPHA 2").why, DockVisit.WHY_ORDER)
	assert_null(main.docking.visit_of("ALPHA 3"), "an undamaged wingman stays")
	assert_ne(two.driver.brain, pilot_two, "a docking pilot flies it in")
	assert_eq(_roster("ALPHA 2")[0], "docking", "the roster says so while it flies in")
	assert_string_ends_with(_roster("ALPHA 2")[1], "DOCKING", "on the HUD too")
	assert_ne(_roster("ALPHA 3")[0], "docking", "the others read as they did")
	# ALPHA 3 falls below the threshold (a quarter of its hull): it goes by itself and says so.
	assert_almost_eq(main.docking.wingman_hull_below, 0.25, 1e-6, "the threshold is the data's")
	_damage(three, 0.3)
	await _ticks(2)
	assert_null(main.docking.visit_of("ALPHA 3"), "at 30 % it fights on")
	three.damageable.hull.apply(three.damageable.hull.max_hp * 0.15)
	await _ticks(2)
	assert_lt(three.damageable.hull.fraction(), 0.25)
	assert_eq(main.docking.visit_of("ALPHA 3").why, DockVisit.WHY_HULL)
	assert_eq(main.docking.last_notice, "ALPHA 3: HULL CRITICAL, DOCKING FOR REPAIRS")
	_fast()
	var docked := PackedStringArray()
	var rejoined := PackedStringArray()
	var docked_at: Dictionary = {}
	var inside_s: Dictionary = {}
	main.docking.wingman_docked.connect(func(ship_name: String) -> void:
		docked.append(ship_name)
		docked_at[ship_name] = SimClock.now())
	main.docking.wingman_rejoined.connect(func(ship_name: String) -> void:
		rejoined.append(ship_name)
		inside_s[ship_name] = SimClock.now() - float(docked_at[ship_name]))
	var nearest_m: Array[float] = [INF]  # of the two while both are in the lane or the tunnel
	var away_checked: Array[bool] = [false]
	var ok: bool = await _until(func() -> bool:
		var on_lane: int = 0
		for visit: DockVisit in main.docking.visits():
			on_lane += 1 if visit.state == DockVisit.State.LANE or visit.state == DockVisit.State.INSIDE else 0
		if on_lane > 1:
			nearest_m[0] = minf(nearest_m[0], two.ship.global_position.distance_to(three.ship.global_position))
		if not away_checked[0] and not docked.is_empty():
			away_checked[0] = true
			var first: Combatant = two if docked[0] == "ALPHA 2" else three
			assert_true(wing.is_away(first), "inside, it is away")
			assert_eq(wing.slot_of(first), slot_two if first == two else slot_three, "with its slot kept")
			assert_false(wing.is_lost(wing.slot_of(first)), "not lost")
			assert_eq(_roster(first.display_name)[0], "docked", "the roster says it is inside")
			assert_string_ends_with(_roster(first.display_name)[1], "DOCKED")
			var other: Combatant = three if first == two else two
			assert_eq(wing.slot_of(other), slot_three if first == two else slot_two, "and the formation does not close over its place")
			assert_false(first.ship.visible, "out of play")
			assert_true(first.ship.inside_station)
			assert_lt(first.damageable.hull.fraction(), 1.0, "its repair has only begun")
			assert_eq(main.docking.visit_of(first.display_name).repair_s, 30.0, "an AI wingman waits a fixed 30 s (maintainer)")
			assert_lt(_local(first.ship).distance_to(main.docking.plan.airlock), 1.0, "held in the void behind the doors")
			main.world.rebase(Vector3(-900.0, 300.0, 1200.0))
			assert_lt(_local(first.ship).distance_to(main.docking.plan.airlock), 1.0, "and stays there through a rebase")
		return rejoined.size() == 2, 420.0)
	assert_true(ok, "both docked, were repaired and launched again (%s)" % main.docking.describe())
	if not ok:
		return
	assert_gt(nearest_m[0], 0.5 * main.docking.tuning.follow_gap_m, "one behind the other through the tunnel, with room between them")
	assert_eq(wing_rams[0], 0, "without touching the station or each other")
	assert_eq(docked.size(), 2)
	for ship_name: String in docked:
		assert_gte(float(inside_s[ship_name]), 30.0, "%s was inside 30 s before its launch (the player waits none)" % ship_name)
	for pair: Array in [[two, pilot_two, slot_two], [three, pilot_three, slot_three]]:
		var c: Combatant = pair[0]
		assert_eq(c.damageable.hull.fraction(), 1.0, "%s is whole again" % c.display_name)
		assert_eq(c.driver.brain, pair[1], "%s has its own pilot back" % c.display_name)
		assert_eq(wing.slot_of(c), pair[2], "%s flies its old slot" % c.display_name)
		assert_false(wing.is_away(c))
		assert_false(_roster(c.display_name)[0].begins_with("dock"), "%s reads as any wingman again" % c.display_name)
		assert_true(c.ship.visible)
		assert_false(c.ship.inside_station)
		assert_ne(c.ship.collision_layer, 0)
	assert_eq(main.docking.visits().size(), 0)
	# Back with the wing: under FORM ON ME they close on the leader again.
	var leader: Ship = main.ship
	var far: float = two.ship.global_position.distance_to(leader.global_position)
	ok = await _until(func() -> bool:
		return two.ship.global_position.distance_to(leader.global_position) < 600.0 \
				and three.ship.global_position.distance_to(leader.global_position) < 600.0, 240.0)
	assert_true(ok, "they rejoin the leader (ALPHA 2 from %.0f m, now %.0f m and %.0f m)" % [far,
			two.ship.global_position.distance_to(leader.global_position), three.ship.global_position.distance_to(leader.global_position)])
	assert_eq(wing_rams[0], 0)


func _press_dock_key() -> void:
	source.hold(InputAdapter.WING_DOCK, 1.0, true)
	await _ticks(2)
	source.release(InputAdapter.WING_DOCK)
	await _ticks(1)


func test_a_fighter_docks_only_at_its_own_home_dock() -> void:
	# Each fighter has a home (the scenario's `home`, or the station whose bays launched it).
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var two: Combatant = _ship("ALPHA 2")
	var three: Combatant = _ship("ALPHA 3")
	assert_eq(main.combatant.home, Station.HOME_ID, "the scenario's player.home")
	assert_eq(two.home, Station.HOME_ID, "the wing's home goes to its members")
	assert_eq(main.docking.home_dock(two), station.docking_bay, "found among the docks by its id")
	assert_eq(main.docking.dock_refusal(two), "")
	# A Starfury that belongs to a capital ship does not dock at Babylon 5, however hurt.
	three.home = &"hyperion"
	_damage(three, 0.1)
	await _ticks(5)
	assert_null(main.docking.visit_of("ALPHA 3"), "its home is elsewhere: it stays and fights")
	var refused: ConsoleResult = _run("dock wing ALPHA 3")
	assert_false(refused.ok)
	assert_string_contains(refused.error, "home dock (hyperion) is not here")
	assert_ne(_roster("ALPHA 3")[0], "docking")
	# Nor one the scenario assigned to nothing.
	three.home = &""
	await _ticks(5)
	assert_null(main.docking.visit_of("ALPHA 3"))
	assert_string_contains(_run("dock wing ALPHA 3").error, "has no home dock")
	# The player too: the bay offers DOCK only to its own.
	await _select_bay()
	assert_not_null(main.interactions.offer(), "Babylon 5's own pilot is offered the bay")
	main.combatant.home = &"hyperion"
	assert_null(main.interactions.offer(), "a visitor is not")
	assert_false(_run("dock player").ok)
	main.combatant.home = Station.HOME_ID
	# Tied to Babylon 5 again, the hurt wingman goes by itself.
	three.home = Station.HOME_ID
	await _ticks(3)
	assert_eq(main.docking.visit_of("ALPHA 3").why, DockVisit.WHY_HULL, "Babylon 5's own wingman near Babylon 5 docks")


func test_with_the_home_dock_out_of_range_they_fight_on_and_the_order_cannot_be_given() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var two: Combatant = _ship("ALPHA 2")
	var pilot: PilotBrain = two.driver.brain
	assert_almost_eq(main.docking.dock_range_m, 60000.0, 1.0, "the range is the data's: the station's space out to its jumpgate")
	assert_true(main.docking.order_available(), "1.2 km from the bay the order can be given")
	assert_true(_run("commsmenu open").ok)
	assert_has(DebugConsole.registry.read("comms_menu.entries")["value"], "dock", "and DOCK is on the ring")
	assert_true(_run("commsmenu close").ok)
	main.docking.dock_range_m = 500.0  # the bay is 1.2 km off: out of range now
	_damage(two, 0.1)
	await _ticks(5)
	assert_null(main.docking.visit_of("ALPHA 2"), "below 25 % with no dock in range it stays and fights")
	assert_eq(two.driver.brain, pilot, "its own pilot flies on")
	assert_false(main.docking.order_available())
	var notice: String = main.docking.last_notice
	await _press_dock_key()
	assert_eq(main.docking.last_notice, notice, "key 6 does nothing: no order, no answer")
	assert_eq(main.docking.visits().size(), 0)
	assert_true(_run("commsmenu open").ok)
	assert_does_not_have(DebugConsole.registry.read("comms_menu.entries")["value"], "dock", "the menu leaves DOCK out")
	assert_eq(DebugConsole.registry.read("comms_menu.entries")["value"].size(), 6, "its slice leaves the ring with it (M8-T24)")
	assert_does_not_have(DebugConsole.registry.read("comms_menu.entries")["value"], "-", "no blank slice")
	assert_false(_run("commsmenu pick dock").ok, "so it cannot be picked")
	assert_true(_run("commsmenu close").ok)
	assert_false(_run("dock wing").ok, "the console is told why")
	assert_eq(main.docking.last_notice, "ALPHA 2: NEGATIVE, NO DOCK IN RANGE")
	# In range again: the same wingman goes.
	main.docking.dock_range_m = 60000.0
	await _ticks(3)
	assert_not_null(main.docking.visit_of("ALPHA 2"), "with its home dock in range it docks")


func test_without_a_station_a_hurt_wingman_keeps_fighting() -> void:
	# The dock scenario with no station placed: the wing still names Babylon 5 as its home, but that dock is not here.
	assert_true(await _start("res://tests/fixtures/docking/no_dock_wing.json"))
	assert_null(main.docking.station(), "no station in this scenario")
	var wing: Wing = main.wings.player_wing()
	var member: Combatant = _ship("ALPHA 2")
	assert_eq(member.home, Station.HOME_ID)
	var pilot: PilotBrain = member.driver.brain
	_damage(member, 0.1)
	await _ticks(10)
	assert_eq(main.docking.visits().size(), 0, "no dock, no docking")
	assert_eq(member.driver.brain, pilot, "it flies on under its own pilot")
	assert_eq(wing.slot_of(member), 1)
	assert_string_contains(main.docking.dock_refusal(member), "is not here")
	assert_false(main.docking.order_available())
	await _press_dock_key()
	assert_eq(main.docking.last_notice, "", "key 6 does nothing")
	assert_true(_run("commsmenu open").ok)
	assert_does_not_have(DebugConsole.registry.read("comms_menu.entries")["value"], "dock", "the menu leaves DOCK out")
	assert_true(_run("commsmenu close").ok)
	assert_false(_run("dock wing").ok)
	assert_ne(_roster(member.display_name)[0], "docking")


func test_ships_launched_from_the_cobra_bays_belong_to_the_station() -> void:
	assert_true(await _start("res://data/scenarios/station_launch.json"))
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_eq(main.combatant.home, Station.HOME_ID, "the player on Alpha 3's rack")
	assert_eq(main.wings.player_wing().home, Station.HOME_ID, "and its wing")
	for member: Combatant in main.wings.player_wing().members():
		assert_eq(member.home, Station.HOME_ID, "%s on the next rack" % member.display_name)
	assert_true(_run("launch wing beta").ok)
	await _ticks(2)
	var beta: Wing = main.wings.wing_named("BETA")
	assert_eq(beta.home, Station.HOME_ID, "a station wing")
	assert_eq(beta.leader.home, Station.HOME_ID)


func test_an_ai_flight_docks_by_itself_and_keeps_the_docked_ships_place() -> void:
	# Babylon 5's own flights of three dock below 25 % like the player's wingmen.
	assert_true(await _start("res://data/scenarios/station_launch.json"))
	if station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_true(_run("launch wing beta").ok)
	_fast()
	assert_true(await _until(func() -> bool: return not main.launches.is_launching("beta"), 90.0), "Beta is away")
	var flights: Array[Wing] = main.wings.flights_of("BETA")
	assert_gt(flights.size(), 1, "Beta flies in flights of three")
	var flight: Wing = flights[0]
	var lead: Combatant = flight.leader
	var wingman: Combatant = flight.member_at(1)
	var mate: Combatant = flight.member_at(2)
	assert_eq(wingman.home, Station.HOME_ID, "launched from Babylon 5: it is its home")
	var notice: String = main.docking.last_notice
	# A wingman of an AI flight: it goes by itself, and its flight keeps its place.
	_damage(wingman, 0.15)
	await _ticks(3)
	assert_not_null(main.docking.visit_of(wingman.display_name), "below 25 % with its home in range it goes to dock")
	assert_eq(main.docking.visit_of(wingman.display_name).why, DockVisit.WHY_HULL)
	assert_true(flight.is_docking(wingman))
	assert_eq(main.docking.last_notice, notice, "an AI flight says nothing on the player's HUD")
	# A flight's lead: the flight goes on under its first wingman, and the old lead docks as one of its wingmen.
	var other: Wing = flights[1]
	var old_lead: Combatant = other.leader
	var heir: Combatant = other.member_at(1)
	_damage(old_lead, 0.15)
	await _ticks(3)
	assert_eq(other.leader, heir, "its first wingman leads on")
	assert_gt(other.slot_of(old_lead), 0, "the old lead has a place in its flight")
	assert_not_null(main.docking.visit_of(old_lead.display_name), "and is on its way to the bay")
	# A whole fighter of the same flight stays.
	assert_null(main.docking.visit_of(mate.display_name))
	var ok: bool = await _until(func() -> bool: return flight.is_away(wingman), 400.0)
	assert_true(ok, "it docked (%s)" % main.docking.describe())
	if not ok:
		return
	assert_eq(flight.slot_of(wingman), 1, "its place in the flight is kept while it is inside")
	assert_false(flight.is_lost(1), "it is not lost")
	assert_eq(flight.slot_of(mate), 2, "nobody closed up over it")
	assert_eq(flight.leader, lead)
	assert_eq(main.docking.visit_of(wingman.display_name).repair_s, 30.0, "an AI wingman's fixed 30 s")


func test_a_hurt_wingman_between_the_drums_arms_finds_its_way_to_the_bay() -> void:
	# Where a Cobra bay's launch leaves a ship. Flown straight at the bow from there it hung between the arms' sweeps.
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var two: Combatant = _ship("ALPHA 2")
	var rams_taken: Array[int] = [0]
	_count_rams(two, rams_taken)
	_fast()
	assert_eq(main.docking.lane.ready_plan(), "")
	var plan: DockingPlan = main.docking.plan
	_damage(two, 0.15)
	for start: Vector3 in [Vector3(80.0, 1505.0, 760.0), Vector3(200.0, 1570.0, 740.0), Vector3(320.0, 1650.0, 740.0)]:
		var side: Vector2 = Vector2.from_angle(deg_to_rad(start.x)) * start.z
		if main.docking.visit_of("ALPHA 2") != null:
			main.docking.cancel("ALPHA 2")
		two.ship.global_position = station.global_transform * (plan.mouth + main.docking.lane.axis() * start.y + Vector3(side.x, side.y, 0.0))
		two.ship.linear_velocity = main.world.anchored_velocity()
		two.ship.reset_physics_interpolation()
		await _ticks(3)
		assert_not_null(main.docking.visit_of("ALPHA 2"), "hurt, it goes to dock by itself")
		var there: bool = await _until(func() -> bool:
			var visit: DockVisit = main.docking.visit_of("ALPHA 2")
			return visit != null and visit.state == DockVisit.State.LANE, 120.0)
		assert_true(there, "on the lane from %s (%s, %s)" % [start, main.docking.describe(), _on_lane(two.ship)])
	assert_eq(rams_taken[0], 0, "and it touched nothing")


# Counts the rams `c` takes into `into[0]`.
func _count_rams(c: Combatant, into: Array[int]) -> void:
	c.damageable.hit_taken.connect(func(info: HitInfo) -> void:
		into[0] += 1 if info != null and info.cause == HitInfo.CAUSE_RAM else 0)


func test_a_second_dock_with_civilians_at_the_bay_goes_through_and_they_dock_after() -> void:
	# A play-test's failure: after one dock and launch, the player docks again while a transport is on the lane.
	# Before the fix the fighter waited on the lane's line for the transport, which could not get past it and was lost.
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var ship: Ship = main.ship
	_fast()
	assert_true(_run("dock player").ok)
	assert_true(await _until(func() -> bool: return main.docking.player_visit() == null, 200.0), "the first dock and launch")
	assert_eq(main.docking.relaunched_count, 1)
	assert_false(main.docking.claims_bay(), "nobody is cleared to dock now")
	# Two civilians for the bay: one near the mouth, one farther out on the lane (the station run's own queue docking is
	# `test_station_run`'s). A wingman goes to dock too.
	assert_true(_run("traffic dock near").ok)
	var near: Combatant = main.traffic.last_ship()
	assert_true(_run("traffic dock").ok)
	var far: Combatant = main.traffic.last_ship()
	assert_ne(near, far)
	var civilian_rams: Array[int] = [0]
	_count_rams(near, civilian_rams)
	_count_rams(far, civilian_rams)
	assert_true(await _until(func() -> bool: return main.traffic.state_of(far) == &"lane", 60.0), "the second is on the lane")
	var two: Combatant = _ship("ALPHA 2")
	_damage(two, 0.15)
	rams = 0
	var player_docked: Array[int] = [0]
	main.docking.player_docked.connect(func() -> void: player_docked[0] += 1)
	var started_s: float = SimClock.now()
	assert_true(_run("dock player").ok, "the second dock starts")
	await _ticks(2)
	assert_true(main.docking.claims_bay(), "1.2 km out and cleared to dock: the bay is the fighter's")
	var nearest: Array[float] = [INF]
	var waited_off_lane: Array[bool] = [true]
	var ok: bool = await _until(func() -> bool:
		for c: Combatant in main.traffic.ships():
			nearest[0] = minf(nearest[0], c.ship.global_position.distance_to(ship.global_position))
		var visit: DockVisit = main.docking.player_visit()
		if visit != null and visit.state == DockVisit.State.APPROACH and main.traffic.bay_busy():
			var at: Vector2 = _on_lane(ship)
			# Waiting for a ship it cannot ask aside, it never stands on the lane's line.
			if _speed(ship) < 15.0 and at.x > -700.0 and at.y < 2.0 * main.docking.corridor_m:
				waited_off_lane[0] = false
		return player_docked[0] == 1, 150.0)
	assert_true(ok, "the second dock goes through (%s; %s)" % [main.docking.describe(), main.traffic.last_event])
	assert_lt(SimClock.now() - started_s, 150.0, "without a long wait")
	assert_false(main.docking.last_visit != null and main.docking.last_visit.is_player and main.docking.last_visit.skipped,
			"flown, not jumped by the timeout")
	assert_true(waited_off_lane[0], "a fighter that waits does so beside the lane, never on it")
	assert_gt(nearest[0], 60.0, "no civilian came near the fighter (%.0f m)" % nearest[0])
	assert_eq(rams, 0, "the fighter touched nothing")
	assert_gte(main.traffic.yielded_count, 1, "the transport on the lane stood aside for the fighters")
	# Nobody stalls for good: the wingman is taken in, and both civilians dock once the fighters are in.
	ok = await _until(func() -> bool: return main.traffic.docked_count >= 2 and main.docking.docked_count >= 3, 1100.0)
	assert_true(ok, "both civilians and the wingman dock in the end (traffic %d docked, %s; fighters %d docked, %s)" % [
			main.traffic.docked_count, main.traffic.last_event, main.docking.docked_count, main.docking.describe()])
	assert_eq(civilian_rams[0], 0, "and no civilian hit the station on the way")
	assert_eq(main.traffic.alive_of(&"dock"), 0, "none left hanging about the bay")


func test_a_civilian_on_the_lane_stands_aside_for_a_fighter_and_docks_afterwards() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var ship: Ship = main.ship
	_fast()
	assert_true(_run("traffic dock").ok)
	var civilian: Combatant = main.traffic.last_ship()
	var civilian_rams: Array[int] = [0]
	_count_rams(civilian, civilian_rams)
	assert_true(await _until(func() -> bool: return main.traffic.state_of(civilian) == &"lane", 60.0), "the civilian has the lane")
	assert_lt(_on_lane(civilian.ship).x, -main.docking.commit_out_m, "still far out on it")
	assert_false(main.traffic.bay_busy(), "that far out it can be asked aside: the bay is not taken for a fighter")
	# A fighter is cleared to dock: the civilian leaves the lane for its side and waits there.
	assert_true(_run("dock player").ok)
	assert_true(await _until(func() -> bool: return main.traffic.state_of(civilian) == &"yield", 5.0), "it yields at once")
	assert_eq(main.traffic.yielded_count, 1)
	var seen: Dictionary = {"off_m": 0.0, "waited": false}
	var ok: bool = await _until(func() -> bool:
		if main.traffic.state_of(civilian) == &"yield":
			seen["off_m"] = maxf(float(seen["off_m"]), _on_lane(civilian.ship).y)
		var visit: DockVisit = main.docking.player_visit()
		if visit != null and visit.state == DockVisit.State.APPROACH and visit.state_s > 1.0 and _speed(ship) < 5.0:
			seen["waited"] = true  # at rest short of the lane: held up
		return main.docking.docked_count == 1, 150.0)
	assert_true(ok, "the fighter docks (%s)" % main.docking.describe())
	assert_false(bool(seen["waited"]), "without waiting for the civilian")
	assert_gt(float(seen["off_m"]), 50.0, "the civilian left the lane's line (%.0f m off it when the fighter was in)" % float(seen["off_m"]))
	assert_eq(main.traffic.docked_count, 0, "it has not docked ahead of the fighter")
	# The fighter is in: the civilian goes round to an entry point, takes the lane again in its turn and docks.
	ok = await _until(func() -> bool: return main.traffic.docked_count == 1, 700.0)
	assert_true(ok, "the civilian docks afterwards (%s, %s)" % [main.traffic.state_of(civilian), main.traffic.last_event])
	assert_eq(civilian_rams[0], 0, "without touching anything")
	assert_eq(rams, 0)


func test_a_civilian_waiting_its_turn_does_not_take_the_lane_from_a_fighter() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	_fast()
	# The fighter is cleared first; a civilian that arrives meanwhile holds at its entry point.
	assert_true(_run("dock player").ok)
	await _ticks(2)
	assert_true(_run("traffic dock").ok)
	var civilian: Combatant = main.traffic.last_ship()
	var took_lane_early: Array[bool] = [false]
	var ok: bool = await _until(func() -> bool:
		if main.docking.claims_bay() and main.traffic.state_of(civilian) == &"lane" and not took_lane_early[0]:
			took_lane_early[0] = _on_lane(civilian.ship).x >= -main.docking.commit_out_m
		return main.docking.docked_count == 1, 150.0)
	assert_true(ok, "the fighter docks (%s)" % main.docking.describe())
	assert_false(took_lane_early[0], "the civilian never reached the lane's last stretch while the fighter was on its way in")
	ok = await _until(func() -> bool: return main.traffic.docked_count == 1, 700.0)
	assert_true(ok, "and docks once the fighter is in (%s)" % main.traffic.last_event)
