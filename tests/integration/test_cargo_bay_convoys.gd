extends CargoBayCase
## Cargo visits, the convoys: a Saturn 8 unloaded by a convoy of pods, an abort that keeps the blocks moved, raiders
## holding the pods, a ship change leaving nothing holding the bay, and a freighter's line at the bay.


func test_a_saturn_8_is_unloaded_by_a_convoy_of_pods_at_the_traffics_time() -> void:
	if not await _start(&"saturn_8_transport"):
		return
	var fleet: CargoPodFleet = main.far_props.station.cargo_pods
	var pods_before: int = fleet.pods.size()
	await _start_real_visit()
	var host: CargoBayHost = main.cargo_bay
	var work_s: float = host.visit.work_s
	assert_almost_eq(work_s, CargoLoadTime.of(&"saturn_8_transport", false), 1e-3, "the one time source")
	var elapsed: float = 0.0
	var most_out: int = 0
	while host.visit != null and elapsed < work_s + 120.0:
		await get_tree().physics_frame
		elapsed += DT
		most_out = maxi(most_out, fleet.pods.size() - pods_before)
	assert_null(host.visit, "done (%.0f s of %.0f)" % [elapsed, work_s])
	assert_gt(most_out, 2, "several pods out at once (%d)" % most_out)
	assert_lte(most_out, CargoPodFleet.CAPACITY, "never more than the bay has")
	assert_almost_eq(elapsed, work_s, 10.0, "the pods ended it on the time the prompt said")
	assert_eq(host.unloads, 1)
	assert_eq(main.ship.targeting.selected_id(), 0, "the bay is no longer its target")
	assert_false(host.is_loaded())
	assert_eq(StationCall.blocks_on(main.ship).size(), 0, "every block off")
	assert_true(_look_is(false))
	assert_true(await _pods_home(pods_before), "and each pod went home")


func test_an_abort_keeps_the_blocks_moved_and_the_next_visit_moves_the_rest_both_ways() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	var host: CargoBayHost = main.cargo_bay
	var fleet: CargoPodFleet = main.far_props.station.cargo_pods
	# Three cargo pods free: three boxes go together, the fourth after them.
	_keep_busy(fleet, CargoPodFleet.CAPACITY - 3)
	var pods_before: int = fleet.pods.size()
	var total: int = StationCall.blocks_total(main.ship)
	assert_eq(total, 4, "a Saturn 4 carries four boxes")
	var full_unload: float = host.hold_s()
	await _start_real_visit()
	# Unloading: three boxes go in, the last is in its pod's grip on its way, and the pilot aborts.
	var job: CargoFerryJob = host._cargo.job
	var second: FerryPod = job.pods[total - 1]
	assert_true(await _until(func() -> bool: return job.pods_done() == 3 and second.holding.has(1) and second.s > 50.0,
			roundi(700.0 / DT)), "three boxes in, the other in a grip")
	var cargo: FreighterCargo = host._cargo
	assert_eq(host.abort(), "")
	assert_eq(StationCall.blocks_on(main.ship), _not_moved(job), "the boxes carried stay carried")
	assert_eq(StationCall.blocks_on(main.ship), PackedStringArray([second.trip.pod_name]))
	assert_true(host.is_loaded(), "loaded until every block is off")
	assert_true(await _until(func() -> bool: return job.cargo_done(), roundi(400.0 / DT)), "the box in the grip goes back")
	assert_true(second.aboard(), "on its own slot again")
	assert_true(is_instance_valid(cargo) and not cargo.restored, "the look shows one box on")
	assert_false(main.ship.hull.visible)
	assert_true(await _pods_home(pods_before))
	assert_true(_run("cargo status").text().contains("blocks 1/4 on"), "the console says how many")
	var rest: PackedStringArray = StationCall.blocks_to_move(main.ship)
	assert_eq(rest, PackedStringArray([second.trip.pod_name]))
	assert_almost_eq(host.hold_s(), CargoLoadTime.of(&"saturn_4_transport", false, rest), 1e-3, "the time of the box left")
	assert_lt(host.hold_s(), full_unload, "less than the whole set")
	# The next visit unloads the box left and nothing else.
	await _start_real_visit()
	assert_false(host.visit.loading, "it carries on unloading")
	assert_eq(host._cargo.job.pods.size(), 1, "only the box left")
	assert_true(await _until(func() -> bool: return host.visit == null, roundi((host.visit.work_s + 30.0) / DT)), "done")
	assert_false(host.is_loaded(), "empty now")
	assert_eq(StationCall.blocks_on(main.ship).size(), 0)
	assert_true(await _pods_home(pods_before))
	# Loading: the first three go on, then the pilot aborts; the ship stays empty until all are on.
	await _start_real_visit()
	assert_true(host.visit.loading)
	job = host._cargo.job
	assert_true(await _until(func() -> bool: return job.pods_done() == 3, roundi(400.0 / DT)), "three boxes on")
	var first_on: PackedStringArray = job.delivered_names()
	host.abort()
	assert_false(host.is_loaded(), "empty until every block is on")
	var on: PackedStringArray = StationCall.blocks_on(main.ship)
	assert_true(on.size() == 3 and Array(first_on).all(func(block: String) -> bool: return on.has(block)), "the three carried stay on")
	assert_true(await _pods_home(pods_before))
	assert_true(_look_is(false), "the hull shows three boxes, not the whole set")
	await _start_real_visit()
	assert_true(host.visit.loading, "it carries on loading")
	assert_eq(host._cargo.job.pods.size(), 1, "only the box left")
	assert_true(await _until(func() -> bool: return host.visit == null, roundi((host.visit.work_s + 30.0) / DT)), "done")
	assert_true(host.is_loaded(), "loaded now")
	assert_eq(StationCall.blocks_on(main.ship).size(), total)
	assert_true(_look_is(true), "the hull as built")
	assert_eq([host.loads, host.unloads, host.aborts], [1, 1, 2])


func test_raiders_hold_the_pods_only_within_their_weapons_reach_and_10_s_after_they_resume() -> void:
	# The pods hold only while a raider has the bay, a pod or the freighter within its own weapons' reach (a raider's plasma
	# gun 1.4 km), and resume 10 s after the last one is out of reach or dead; the grid going weapons free holds nothing.
	if not await _start(&"saturn_4_transport", 4):
		return
	assert_true(_run("cargo unload").ok)
	_fast()
	await _start_real_visit()
	var host: CargoBayHost = main.cargo_bay
	var visit: CargoVisit = host.visit
	var fleet: CargoPodFleet = main.far_props.station.cargo_pods
	var grid: StationGrid = main.far_props.station.grid
	var raiders: Callable = func() -> Array:
		return main.ships.alive().filter(func(c: Combatant) -> bool: return Factions.is_hostile(c.faction, grid.faction))
	await _seconds(5.0)
	assert_false(fleet.raided(), "the pods at work")
	assert_true(_run("grid free raiders").ok)
	await _seconds(2.0)
	assert_false(fleet.raided(), "the grid going weapons free holds nothing by itself")
	# A raider 2.3 km off the bow deck's starboard twin turrets draws their fire, but 3.6 km from the bay it has nothing of the
	# pods' work in its reach.
	var shots: Array[int] = [0]
	for m: TurretMount in grid.mounts:
		m.shot_fired.connect(func(_at: Vector3) -> void: shots[0] += 1)
	assert_true(_run("spawn raider idle 3500").ok)
	var far: Combatant = raiders.call()[0]
	var station: Station = main.far_props.station
	far.ship.reset_to(Transform3D(far.ship.global_basis, station.to_world(Vector3(2600.0, 1000.0, -8500.0), StationHardpoints.FRAME)))
	assert_gt(far.ship.global_position.distance_to(main.ship.global_position), 3500.0, "the raider is 3.5 km and more from the bay")
	var reach: float = CargoRaidWatch.reach_of_ship(far)
	assert_almost_eq(reach, 1400.0, 1.0, "a raider's gun reaches 1.4 km")
	var far_held: bool = false
	for i: int in roundi(8.0 / DT):
		await get_tree().physics_frame
		far_held = far_held or fleet.raided() or visit.held
	assert_gt(shots[0], 0, "the grid fires on it")
	assert_false(far_held, "a fight 3.5 km off does not hold the pods")
	assert_true(_run("kill all").ok)
	# Just beyond its reach of the freighter: still nothing.
	assert_true(_run("spawn raider idle %d" % roundi(reach + 300.0)).ok)
	var near_held: bool = false
	for i: int in roundi(4.0 / DT):
		await get_tree().physics_frame
		near_held = near_held or fleet.raided()
	assert_false(near_held, "a raider 300 m beyond its reach holds nothing")
	assert_true(_run("kill all").ok)
	# Within its reach it holds them; flown out of reach, they resume 10 s later and the HUD says so.
	assert_true(_run("spawn raider idle 1000").ok)
	assert_true(await _until(func() -> bool: return fleet.raided(), roundi(5.0 / DT)), "a raider within reach holds the pods")
	assert_string_contains(host.visit_line(), "ON HOLD", "the HUD says so")
	var raider: Combatant = raiders.call()[0]
	raider.ship.reset_to(Transform3D(raider.ship.global_basis, main.ship.global_position - main.ship.global_basis.z * 3500.0))
	var left_s: float = fleet.now_s()
	var all_clear: Array[bool] = [false]
	assert_true(await _until(func() -> bool:
		all_clear[0] = all_clear[0] or host.visit_line().contains("ALL CLEAR, WORK RESUMING")
		return not fleet.raided(), roundi(30.0 / DT)), "the pods resume")
	assert_almost_eq(fleet.now_s() - left_s, CargoRaidWatch.RESUME_S, 0.75, "10 s after it left their reach")
	await _ticks(2)
	all_clear[0] = all_clear[0] or host.visit_line().contains("ALL CLEAR, WORK RESUMING")
	assert_true(all_clear[0], "and the HUD announces it")
	assert_false(host.visit_line().contains("ON HOLD"), "no longer held up")
	assert_true(_run("kill all").ok)
	# Another within reach is shot down: they resume 10 s after it dies.
	assert_true(_run("spawn raider idle 1000").ok)
	assert_true(await _until(func() -> bool: return fleet.raided(), roundi(5.0 / DT)), "held again")
	assert_true(_run("kill all").ok)
	assert_eq(raiders.call().size(), 0, "the raid is over")
	var died_s: float = fleet.now_s()
	assert_true(await _until(func() -> bool: return not fleet.raided(), roundi(30.0 / DT)), "the pods resume")
	assert_almost_eq(fleet.now_s() - died_s, CargoRaidWatch.RESUME_S, 0.75, "10 s after it died")
	assert_gte(visit.resumes, 2)
	assert_true(await _until(func() -> bool: return host.visit == null, roundi((visit.work_s + 120.0) / DT)), "the load completes")
	assert_eq([host.loads, host.aborts], [1, 0])
	assert_true(host.is_loaded())


# --- the cargo bay's line -------------------------------------------------------------------------------------------------


# A traffic freighter sent to the cargo bay by the console (`args`: its hull and start), the one the traffic just made.
func _freighter(args: String) -> Combatant:
	assert_true(_run("traffic freighter %s" % args).ok, args)
	return main.traffic.last_ship()


# Counts rams taken by `c` into `count[0]`.
func _count_rams(c: Combatant, count: Array[int]) -> void:
	c.damageable.hit_taken.connect(func(info: HitInfo) -> void:
		count[0] += 1 if info != null and info.cause == HitInfo.CAUSE_RAM else 0)


func _spot_m(c: Combatant) -> float:
	var s: Station = main.far_props.station
	return c.ship.global_position.distance_to(s.to_global(main.cargo_bay.wait_spot(s)))


func test_a_change_of_ship_and_a_respawn_leave_nothing_holding_the_bay() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	await _park()
	await _start_hold()
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi((SHORT_S + 30.0) / DT)), "unloaded")
	assert_eq(main.cargo_bay.unloads, 1)
	# The play-test: a freighter came onto the lane after the visit, far out and still on its way in, and the next visit read
	# "a freighter is at the cargo bay". Still positioning, it gives way now.
	var c: Combatant = _freighter("saturn_3_freighter near")
	var saved: Variant = Settings.get_value(FreeFlightShips.SETTING)
	assert_eq(main.ship_swap.swap_to(&"saturn_8_transport"), "")
	Settings.set_value(FreeFlightShips.SETTING, saved)
	await _ticks(2)
	assert_eq(main.cargo_bay.refusal(), "", "nothing of the old ship holds the bay")
	assert_eq(main.cargo_bay.bay_phase(), CargoTraffic.Phase.POSITIONING)
	await _park()
	assert_true(main.cargo_bay.offered())
	await _start_hold()
	assert_not_null(main.cargo_bay.visit, "the new ship's visit starts")
	assert_ne(_state(), "queue", "the player goes first")
	assert_eq(main.traffic.state_of(c), &"give_way", "the freighter gives way")
	# A respawn ends the visit and takes nothing along: the next one starts at once.
	main.respawn()
	await _ticks(2)
	assert_null(main.cargo_bay.visit, "the respawn ended the visit")
	assert_false(main.cargo_bay.holds_bay(), "the respawned ship holds nothing")
	await _park()
	assert_eq(main.cargo_bay.refusal(), "")
	await _start_hold()
	assert_not_null(main.cargo_bay.visit, "a fresh visit after the respawn")
	assert_ne(_state(), "queue")
	assert_true(main.cargo_bay.abort().is_empty())


func test_while_a_freighter_is_worked_the_player_waits_next_in_line_then_goes_in() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	var c: Combatant = _freighter("saturn_4_tanker hold load")  # held at the bay, its tanks coming out to it: about 96 s
	assert_true(await _until(func() -> bool: return main.cargo_bay.bay_phase() == CargoTraffic.Phase.WORKING, 120), "pods at work")
	var rams: Array[int] = [0]
	_count_rams(main.combatant, rams)
	_count_rams(c, rams)
	await _park(400.0)
	assert_true(main.cargo_bay.offered(), "the visit is offered, not refused")
	await _start_hold()
	assert_eq(_state(), "queue", "next in line")
	assert_string_contains(main._build_hud_input().status_line, "CARGO BAY: HOLD, YOU ARE NEXT", "the HUD says so")
	assert_true(main.controls_locked(), "the autopilot has the controls")
	assert_eq(String(main.autopilot_abort.offered()), "cargo", "and the abort's hold works in line too")
	assert_string_contains(_run("cargo status").text(), "player: next in line", "cargo status shows the line")
	await _ticks(2)
	# Both ask the cargo bay's traffic control (M10-T117): the freighter is cleared, the player told to hold.
	var control: TrafficControl = main.traffic.cargo_traffic
	assert_eq(control.instruction_of(c.ship), TrafficControl.CLEARED, "the freighter at the bay is cleared")
	assert_eq(control.instruction_of(main.ship), TrafficControl.HOLD, "the player holds next in line")
	assert_string_contains(_run("atc queue").text(), "Babylon 5 cargo bay", "the console lists the cargo bay")
	assert_gt(main.autopilot_abort.prompt_frame().ack_pos.y, HudLayout.compute(main._build_hud_input()).ack_pos.y,
			"the abort prompt sits under the HUD's lines (M10-T100)")
	_fast()
	assert_true(await _until(func() -> bool: return main.cargo_bay._to_spot_m() < 30.0, roundi(120.0 / DT)), "at the waiting spot")
	assert_eq(_state(), "queue", "and holds there while the pods work")
	assert_false(main.cargo_bay.on_cargo_lane(), "off the lane")
	var bay: Vector3 = main.far_props.station.cargo_bay.global_position
	assert_lt(main.ship.global_position.distance_to(bay), main.far_props.station.cargo_reach_m, "within the cargo bay's reach")
	assert_eq(main.traffic.state_of(c), &"lane", "the freighter being worked never gives way")
	# The freighter is loaded and pulls out; the bay is free and the autopilot takes the player in.
	assert_true(await _until(func() -> bool: return _state() != "queue", roundi(300.0 / DT)), "the bay came free")
	assert_ne(main.traffic.state_of(c), &"lane", "only once the freighter was off the lane")
	await _ticks(2)
	assert_eq(control.instruction_of(main.ship), TrafficControl.CLEARED, "the control clears the player in")
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi(300.0 / DT)), "the visit completes")
	assert_eq([main.cargo_bay.unloads, main.cargo_bay.aborts], [1, 0])
	assert_lt(_at_hold(), CargoVisit.HOLD_AT_M + 1.0, "handed back at the hold point")
	assert_eq(rams[0], 0, "nobody rammed anybody")


func test_a_freighter_still_positioning_gives_way_and_comes_in_after_the_player() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	var c: Combatant = _freighter("saturn_3_freighter near")  # on the lane's first point, on its way in
	await _ticks(2)
	assert_eq(main.cargo_bay.bay_phase(), CargoTraffic.Phase.POSITIONING)
	var rams: Array[int] = [0]
	_count_rams(main.combatant, rams)
	_count_rams(c, rams)
	await _park(400.0)
	await _start_hold()
	assert_ne(_state(), "queue", "the player has priority")
	assert_false(main._build_hud_input().status_line.contains("HOLD, YOU ARE NEXT"))
	assert_eq(main.traffic.state_of(c), &"give_way", "the freighter gives way")
	assert_eq(main.traffic.gave_way_count, 1)
	assert_eq(main.cargo_bay.bay_phase(), CargoTraffic.Phase.FREE, "and leaves the lane to the player")
	_fast()
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi(400.0 / DT)), "the player's visit completes")
	assert_eq(main.cargo_bay.unloads, 1)
	await _seconds(5.0)
	assert_eq(main.traffic.state_of(c), &"give_way", "it waits while the player's ship lies on the lane")
	assert_lt(_spot_m(c), 100.0, "at the waiting spot")
	# The player pulls off the lane: the freighter comes in and the pods work it.
	assert_true(_run("cargo park 400").ok)
	assert_true(await _until(func() -> bool: return main.traffic.state_of(c) == &"lane", 30), "back on the lane")
	assert_true(await _until(func() -> bool: return main.cargo_bay.bay_phase() == CargoTraffic.Phase.WORKING, roundi(300.0 / DT)),
			"backed in after the player and worked")
	assert_eq(rams[0], 0, "nobody rammed anybody")


func test_an_abort_while_next_in_line_hands_back_the_controls_and_the_freighter_is_worked_on() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	var c: Combatant = _freighter("saturn_4_transport hold")
	assert_true(await _until(func() -> bool: return main.cargo_bay.bay_phase() == CargoTraffic.Phase.WORKING, 120), "pods at work")
	await _park(400.0)
	await _start_hold()
	assert_eq(_state(), "queue")
	await _seconds(1.0)
	await _hold_x(AutopilotAbort.hold_s() + 0.1)
	assert_null(main.cargo_bay.visit, "aborted in line")
	assert_false(main.controls_locked(), "the controls are back at once")
	assert_true(main.cargo_bay.is_loaded(), "nothing changed")
	assert_eq([main.cargo_bay.unloads, main.cargo_bay.aborts], [0, 1])
	assert_eq(main.traffic.state_of(c), &"lane", "the freighter is still worked")
	assert_eq(main.cargo_bay.bay_phase(), CargoTraffic.Phase.WORKING)
	assert_string_contains(main._build_hud_input().ack_line, "VISIT CALLED OFF")


# Takes `n` of the bay's cargo pods for other work: they stay inside the wall.
func _keep_busy(fleet: CargoPodFleet, n: int) -> void:
	var plan: CargoFerryPlan = CargoFerryPlan.build(main.far_props.station.hardpoints.cargo_bay,
			Hardpoints.load_collision_only(CargoPodScene.HARDPOINTS))
	for i: int in n:
		var m := CargoPodMotion.new()
		var routes: Array[BotRoute] = plan.routes_for(i)
		m.setup(routes[0], routes[1], Vector3.UP, 0.0)
		m.carry(null, 0)
		fleet.add_pod(m)


# The names of the ship's blocks `job` has not carried, of all the hull has.
func _not_moved(job: CargoFerryJob) -> PackedStringArray:
	var moved: PackedStringArray = job.delivered_names()
	var out := PackedStringArray()
	for block: String in FreighterCargo.cargo_names(main.ship):
		if not moved.has(block):
			out.append(block)
	return out


func test_a_hostile_warship_near_the_bay_holds_the_pods_while_its_guns_reach() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	assert_true(_run("cargo unload").ok)
	_fast()
	await _start_real_visit()
	var fleet: CargoPodFleet = main.far_props.station.cargo_pods
	await _seconds(3.0)
	assert_false(fleet.raided())
	var cap: CapitalShip = CapitalShip.create(&"ea_hyperion", Factions.RAIDERS, "Raider", main.world.rest_velocity())
	if cap == null:
		pending("the Hyperion is not generated")
		return
	var out: Vector3 = (main.ship.global_position - main.far_props.station.global_position).normalized()
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + out * 40000.0), Basis.IDENTITY)
	cap.set_course(Vector3.ZERO, main.world.rest_velocity())
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalBeams.of(main.world).hold(cap, true)
	cap.damageable.invulnerable = true
	await _seconds(3.0)
	assert_false(fleet.raided(), "far off it holds nothing up")
	var reach: float = 0.0
	for spec: Dictionary in CapitalGunMounts.of_hardpoints(cap.hardpoints(), cap.type_id):
		reach = maxf(reach, (spec["packed"] as PackedFloat64Array)[8])
	assert_gt(reach, 1000.0)
	cap.global_position = main.ship.global_position + out * (reach - 300.0)
	assert_true(await _until(func() -> bool: return fleet.raided(), roundi(5.0 / DT)), "its guns reach the freighter: the pods hold")
	assert_true(cap.scuttle())
	assert_true(await _until(func() -> bool: return not fleet.raided(), roundi(30.0 / DT)), "without power it threatens nobody")
