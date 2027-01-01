extends CargoBayCase
## Cargo visits, the first set: a short hold starts a visit the pods work and hand back, the autopilot, an abort, a
## hull with no cargo, the approach cue, a respawn, the console, the traffic's time and a rolled ship.


func test_a_short_hold_starts_a_visit_the_pods_work_it_and_hand_it_back_unloaded_then_loaded() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	await _park()
	assert_true(main.cargo_bay.offered(), "offered beside the bay with it targeted")
	assert_true(main.cargo_bay.is_loaded(), "a Saturn sets out loaded")
	assert_true(_look_is(true), "and shows its cargo")
	assert_string_contains(main.interactions.prompt_line(), "UNLOAD CARGO", "the HUD's prompt")
	assert_almost_eq(main.interactions.hold_s(), main.adapter.interact_hold_s, 1e-3, "the docking request's short hold")
	var pods_before: int = main.far_props.station.cargo_pods.pods.size()
	await _hold_x(0.5)
	assert_null(main.cargo_bay.visit, "half a hold starts nothing")
	await _start_hold()
	assert_not_null(main.cargo_bay.visit, "the short hold starts the visit")
	assert_true(main.controls_locked(), "the autopilot has the controls")
	assert_eq(String(main.autopilot_abort.offered()), "cargo", "and a hold of X aborts it")
	assert_string_contains(main._build_hud_input().status_line, "CARGO BAY: ", "the HUD says what the visit does")
	# The pilot's throttle does nothing: the autopilot holds the ship at the hold point.
	source.hold(InputAdapter.MAIN_LEFT)
	source.hold(InputAdapter.MAIN_RIGHT)
	assert_true(await _until(func() -> bool: return _state() == "work", 600), "backed in and held: the pods' work starts")
	assert_gt(main.far_props.station.cargo_pods.pods.size(), pods_before, "the station's cargo pods come for the cargo")
	await _seconds(1.0)
	assert_lt(_at_hold(), CargoVisit.HOLD_AT_M + 1.0, "held at the hold point against the throttle")
	var hud: String = main._build_hud_input().status_line
	assert_string_contains(hud, "UNLOADING", "the HUD shows the work")
	assert_string_contains(hud, "LEFT)", "and the time left")
	source.release(InputAdapter.MAIN_LEFT)
	source.release(InputAdapter.MAIN_RIGHT)
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi((SHORT_S + 2.0) / DT)), "done")
	assert_false(main.cargo_bay.is_loaded(), "unloaded")
	assert_false(StationCall.is_loaded(main.ship), "the state is the ship's")
	assert_true(_look_is(false), "the Saturn is left without its cargo")
	assert_eq([main.cargo_bay.unloads, main.cargo_bay.aborts], [1, 0])
	assert_false(main.controls_locked(), "the controls are the pilot's again")
	assert_eq(main.far_props.station.cargo_pods.pods.size(), pods_before, "the pods have gone home")
	assert_lt(_at_hold(), CargoVisit.HOLD_AT_M + 1.0, "handed back at the hold point")
	assert_lt((main.ship.linear_velocity - main.world.anchored_velocity()).length(), 1.0, "at rest")
	assert_string_contains(main._build_hud_input().ack_line, "CARGO UNLOADED, YOU HAVE CONTROL", "the HUD says how it ended")
	await _ticks(2)
	assert_true(_look_is(false), "the empty look stays")
	assert_eq(main.ship.targeting.selected_id(), 0, "the bay is no longer its target")
	assert_true(main.ship.targeting.select_id(main.far_props.station.cargo_bay.targetable.get_instance_id()), "the bay is picked anew")
	await _ticks(2)
	assert_string_contains(main.interactions.prompt_line(), "HOLD", "the next visit is offered")
	assert_false(main.interactions.prompt_line().contains("UNLOAD"), "and it loads")
	# The load, started with Tab: the cargo comes out of the bay onto the Saturn.
	await _start_hold(true)
	assert_true(main.cargo_bay.visit.loading, "an empty ship loads")
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi((SHORT_S + 30.0) / DT)), "loaded")
	assert_true(main.cargo_bay.is_loaded(), "loaded again")
	assert_true(_look_is(true), "and shows its cargo again")
	assert_eq([main.cargo_bay.loads, main.cargo_bay.unloads], [1, 1])
	assert_true(main.ship.targeting.select_id(main.far_props.station.cargo_bay.targetable.get_instance_id()), "the bay is picked anew")
	await _ticks(2)
	assert_string_contains(main.interactions.prompt_line(), "UNLOAD CARGO", "it offers the unload next")


func test_the_autopilot_flies_in_from_off_the_lane_and_backs_in() -> void:
	if not await _start(&"saturn_4_tanker"):
		return
	await _park(400.0)
	assert_true(main.cargo_bay.offered(), "within reach off the lane")
	await _start_hold()
	assert_eq(_state(), "approach", "to the freighters' turning point first")
	assert_string_contains(main._build_hud_input().status_line, "CLEARED TO DOCK", "the HUD says so")
	_fast()
	source.hold(InputAdapter.YAW_LEFT)  # the pilot's stick is ignored
	var backed: bool = await _until(func() -> bool: return _state() != "approach", roundi(240.0 / DT * SPEED_UP))
	assert_true(backed, "at the turning point")
	assert_eq(_state(), "back_in")
	assert_true(main.controls_locked())
	assert_string_contains(main._build_hud_input().status_line, "BACKING IN")
	var s: Station = main.far_props.station
	var toward: Vector3 = s.global_basis * (s.hardpoints.cargo_bay["cargo_bay_hold_forward"] as Vector3)
	assert_true(await _until(func() -> bool: return _state() == "work", roundi(240.0 / DT * SPEED_UP)), "backed in")
	assert_lt(_at_hold(), CargoVisit.HOLD_AT_M + 1.0)
	assert_lt((-main.ship.global_basis.z).angle_to(-toward), 0.15, "stern to the bay, as the traffic's freighters lie")
	source.release(InputAdapter.YAW_LEFT)


func test_an_abort_on_the_autopilot_leg_changes_nothing() -> void:
	if not await _start(&"saturn_3_freighter"):
		return
	await _park(400.0)
	assert_true(main.cargo_bay.is_loaded(), "it came loaded")
	await _start_hold()
	assert_eq(_state(), "approach")
	await _seconds(1.0)
	await _hold_x(AutopilotAbort.hold_s() + 0.1, true)  # Tab, as X
	assert_null(main.cargo_bay.visit, "aborted")
	assert_false(main.controls_locked(), "the controls are back at once")
	assert_true(main.cargo_bay.is_loaded(), "still loaded")
	assert_eq([main.cargo_bay.unloads, main.cargo_bay.aborts, main.cargo_bay.last_abort], [0, 1, "aborted by the pilot"])
	assert_eq(String(main.autopilot_abort.last), "cargo")
	assert_string_contains(main._build_hud_input().ack_line, "VISIT CALLED OFF")


func test_an_abort_early_in_the_pods_work_sends_them_home_with_nothing_changed() -> void:
	if not await _start(&"saturn_8_transport"):
		return
	await _park()
	assert_true(_run("cargo time 0").ok)  # the real work: far longer than the test
	var pods_before: int = main.far_props.station.cargo_pods.pods.size()
	await _start_hold()
	assert_true(await _until(func() -> bool: return _state() == "work", 600))
	await _seconds(2.0)
	assert_gt(main.far_props.station.cargo_pods.pods.size(), pods_before, "the pods are out")
	assert_gt(main.cargo_bay.visit.seconds_left(), 200.0, "the traffic's own time (Q134: one wave, about 4 min)")
	await _hold_x(AutopilotAbort.hold_s() + 0.1)
	assert_null(main.cargo_bay.visit, "aborted")
	assert_false(main.controls_locked())
	assert_true(main.cargo_bay.is_loaded(), "still loaded")
	assert_eq([main.cargo_bay.unloads, main.cargo_bay.aborts], [0, 1])
	assert_eq(StationCall.blocks_on(main.ship).size(), StationCall.blocks_total(main.ship), "no block had moved")
	assert_true(await _until(func() -> bool: return main.far_props.station.cargo_pods.pods.size() == pods_before, roundi(120.0 / DT)),
			"the pods fly home")
	assert_true(_look_is(true), "the Saturn looks as it came")
	# A new visit starts from the beginning.
	await _start_hold()
	assert_not_null(main.cargo_bay.visit)
	assert_true(await _until(func() -> bool: return _state() == "work", 600))
	assert_lt(main.cargo_bay.progress(), 0.05, "from the start again")
	assert_true(main.cargo_bay.abort().is_empty())


func test_a_bokmai_has_its_pods_taken_off_and_put_back_by_the_cargo_pods_first_in_last_out() -> void:
	if not await _start(&"brakiri_bokmai"):
		return
	var pods: CargoPods = CargoPods.of(main.ship)
	assert_eq(pods.count, CargoPods.MAX_PODS, "it sets out with its three pods")
	var fleet: CargoPodFleet = main.far_props.station.cargo_pods
	var pods_before: int = fleet.pods.size()
	await _start_real_visit()
	var host: CargoBayHost = main.cargo_bay
	assert_almost_eq(host.visit.work_s, CargoLoadTime.of(&"brakiri_bokmai", false), 1e-3, "its own pods' time")
	assert_gt(fleet.pods.size(), pods_before, "the station's cargo pods come for its pods")
	var order: Array[String] = []
	var cargo: FreighterCargo = main.ship.get_node(NodePath(FreighterCargo.NODE_NAME))
	cargo.pod_done.connect(func(pod_name: String) -> void: order.append(pod_name))
	assert_true(main.ship.hull.visible, "the hull stays drawn: only its pods are carried")
	assert_false(pods.drawn, "the pods carried draw themselves")
	assert_true(await _until(func() -> bool: return host.visit == null, roundi((host.visit.work_s + 120.0) / DT)), "unloaded")
	assert_eq(order, ["pod_aft", "pod_mid", "pod_fwd"], "the outermost first")
	assert_false(host.is_loaded())
	assert_eq([pods.count, pods.drawn], [0, true], "no pod mounted")
	assert_almost_eq(main.ship.mass, main.ship.spec.mass, 1.0, "nor its mass")
	assert_true(await _pods_home(pods_before), "the cargo pods went home")
	# The load: the innermost goes on first.
	order.clear()
	assert_true(_run("cargo start").ok)
	assert_true(await _until(func() -> bool: return _state() == "work", roundi(120.0 / DT * SPEED_UP)), "the pods' work starts")
	assert_true(host.visit.loading, "an empty Bokmai loads")
	cargo = main.ship.get_node(NodePath(FreighterCargo.NODE_NAME))
	cargo.pod_done.connect(func(pod_name: String) -> void: order.append(pod_name))
	assert_true(await _until(func() -> bool: return host.visit == null, roundi((host.visit.work_s + 120.0) / DT)), "loaded")
	assert_eq(order, ["pod_fwd", "pod_mid", "pod_aft"], "the innermost first")
	assert_true(host.is_loaded())
	assert_eq([pods.count, pods.drawn], [CargoPods.MAX_PODS, true], "all three mounted and drawn again")
	assert_almost_eq(main.ship.mass, main.ship.spec.mass + 3.0 * pods.pod_mass_kg, 1.0, "with their mass")


func test_a_hull_that_is_not_a_cargo_vessel_gets_no_prompt() -> void:
	if not await _start(&"ea_shuttle"):
		return
	await _park()
	var s: Station = main.far_props.station
	assert_eq(main.ship.targeting.selected_id(), s.cargo_bay.targetable.get_instance_id(), "the bay is targeted")
	assert_false(main.cargo_bay.offered(), "nothing offered")
	assert_eq(main.interactions.prompt_line(), "", "no prompt on the HUD")
	await _start_hold()
	await _hold_x(3.0)
	assert_null(main.cargo_bay.visit, "no visit")
	assert_false(main.controls_locked())
	assert_eq([main.cargo_bay.loads, main.cargo_bay.aborts], [0, 0])
	assert_false(_run("cargo start").ok, "the console refuses it too")
	assert_eq(String(DebugConsole.registry.read("cargo.call")["value"]), "docking_bay")


func test_out_of_reach_nothing_starts() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	await _park()
	var s: Station = main.far_props.station
	var bay: Vector3 = s.cargo_bay.global_position
	var away: Vector3 = (main.ship.global_position - bay).normalized()
	main.ship.reset_to(Transform3D(main.ship.global_basis, bay + away * (s.cargo_reach_m + 200.0)))
	main.ship.linear_velocity = main.world.rest_velocity()
	await _ticks(2)
	assert_false(main.cargo_bay.offered(), "no visit offered out of reach")
	assert_false(main.interactions.prompt_line().begins_with("HOLD"), "no button out of reach")
	var refused: ConsoleResult = _run("cargo start")
	assert_false(refused.ok)
	assert_string_contains(refused.error, "reach")


func test_a_saturn_closing_on_the_bay_gets_the_approach_cue() -> void:
	if not await _start(&"saturn_8_tanker"):
		return
	var s: Station = main.far_props.station
	var point: Targetable = s.cargo_bay.targetable
	var at: Vector3 = point.global_position + s.global_basis * Vector3(0.0, 0.0, -6000.0)
	main.ship.reset_to(Transform3D(Basis.looking_at(point.global_position - at, s.global_basis.y), at))
	await _ticks(2)
	assert_true(main.ship.targeting.select_id(point.get_instance_id()))
	main.ship.linear_velocity = main.world.anchored_velocity() + (point.global_position - main.ship.global_position).normalized() * 50.0
	await _ticks(1)
	assert_not_null(main.interactions.cue(), "the cue on the cargo bay (M8-T18)")
	assert_string_contains(main.interactions.prompt_line(), "TO UNLOAD CARGO", "out of reach: how close to come")


func test_a_respawn_resets_the_cargo_state_and_the_look_to_the_hull_as_built() -> void:
	if not await _start(&"saturn_4_tanker"):
		return
	StationCall.set_loaded(main.ship, false)
	assert_true(_look_is(false), "unloaded: no tanks")
	main.respawn()
	await _ticks(2)
	assert_true(main.cargo_bay.is_loaded(), "a respawn reads loaded again")
	assert_true(_look_is(true), "and shows the loaded look")


func test_the_console_and_a_change_of_ship_keep_the_look_with_the_cargo_state() -> void:
	if not await _start(&"saturn_4_tanker"):
		return
	await _park()
	assert_true(_run("cargo unload").ok)
	assert_false(main.cargo_bay.is_loaded())
	assert_true(_look_is(false), "an empty tanker shows no tanks")
	await _ticks(1)
	assert_false(main.interactions.prompt_line().contains("UNLOAD"), "the prompt offers the load")
	assert_true(_run("cargo load").ok)
	assert_true(_look_is(true), "loaded: the tanks are back")
	assert_true(_run("cargo unload").ok)
	# A change of ship (the pause menu's list) sets out loaded, whatever the last hull carried.
	var saved: Variant = Settings.get_value(FreeFlightShips.SETTING)
	assert_eq(main.ship_swap.swap_to(&"saturn_8_transport"), "")
	Settings.set_value(FreeFlightShips.SETTING, saved)
	await _ticks(2)
	assert_true(main.cargo_bay.is_loaded(), "the new Saturn came loaded")
	assert_true(_look_is(true))
	# A pooled Saturn sets out loaded too, whatever its last flight left it.
	main.ensure_free(&"saturn_4_transport", 1)
	var at: UniversePos = main.world.to_universe(main.ship.global_position + Vector3(0.0, 2000.0, 0.0))
	var c: Combatant = main.ships.acquire("T101 SATURN", at, Basis.IDENTITY, Vector3.ZERO, null, &"saturn_4_transport")
	assert_not_null(c, "a pooled Saturn")
	if c == null:
		return
	StationCall.set_loaded(c.ship, false)
	main.ships.release(c)
	c = main.ships.acquire("T101 SATURN", at, Basis.IDENTITY, Vector3.ZERO, null, &"saturn_4_transport")
	assert_true(StationCall.is_loaded(c.ship), "a pooled cargo vessel sets out loaded")
	assert_true(c.ship.hull.visible, "and shows its cargo")
	main.ships.release(c)


func test_at_the_traffics_time_the_pods_set_the_clock_through_a_fight_and_the_visit_ends_as_the_last_tank_goes_on() -> void:
	if not await _start(&"saturn_4_tanker"):
		return
	assert_true(_run("cargo park").ok)
	assert_true(_run("cargo unload").ok)
	assert_true(_run("cargo time 0").ok)
	await _until(func() -> bool: return main.cargo_bay.offered(), 60)
	_fast()
	assert_true(_run("cargo start").ok)
	assert_true(await _until(func() -> bool: return _state() == "work", 600), "the pods' work starts")
	var host: CargoBayHost = main.cargo_bay
	var visit: CargoVisit = host.visit
	var cargo: FreighterCargo = host._cargo
	assert_not_null(cargo, "the pods come for the tanks")
	var job: CargoFerryJob = cargo.job
	var fleet: CargoPodFleet = main.far_props.station.cargo_pods
	var pods_before: int = fleet.pods.size() - job.crew.size()
	var most_out: int = 0
	var work_s: float = visit.work_s
	var tick_s: float = 1.0 / 60.0
	var elapsed: float = 0.0
	var held_s: float = 0.0
	var fought: bool = false
	var early: int = 0  # ticks the HUD read done (100% or 0:00) before the last tank was on
	var held_hud: bool = false
	var last_on: bool = false
	while host.visit != null and elapsed < work_s + CargoVisit.LATE_S + 60.0:
		await get_tree().physics_frame
		elapsed += tick_s
		held_s += tick_s if visit.held else 0.0
		last_on = job.cargo_done()
		var hud: String = host.visit_line() if host.visit != null else ""
		if not last_on and (hud.contains("100%") or hud.contains("(0:00") or visit.progress() >= 1.0):
			early += 1
		held_hud = held_hud or hud.contains("ON HOLD")
		most_out = maxi(most_out, fleet.pods.size() - pods_before)
		var pod: FerryPod = job.pods[1]
		# The second tank, on its way to the hull well short of it: fighting breaks out near the station.
		if not fought and pod.state == FerryPod.State.MOVING and pod.s < pod.trip.commit_s - 300.0:
			fought = true
			fleet.note_raider()
	assert_true(fought, "a fight broke out during the second tank")
	assert_gt(most_out, 2, "a convoy of pods, not one block's crew (%d)" % most_out)
	assert_lte(most_out, CargoPodFleet.CAPACITY)
	assert_null(host.visit, "the visit ended (%.0f s)" % elapsed)
	assert_eq([host.loads, host.aborts], [1, 0], "loaded")
	assert_true(last_on, "after the last tank went on")
	assert_eq(early, 0, "the HUD never read done before the last tank was on")
	assert_true(held_hud, "and said the fight held the work up")
	assert_gt(held_s, CargoRaidWatch.RESUME_S, "the clock waited out the fight")
	assert_almost_eq(elapsed - held_s, work_s, 10.0, "and otherwise ran with the pods")
	assert_true(host.is_loaded())
	assert_true(_look_is(true), "the hull shows its tanks")
	# The crew still out when the last tank went on flies home on its own (2 km from the hold point to the bay's back wall) and is
	# taken off there.
	assert_true(await _until(func() -> bool: return fleet.pods.all(func(c: CargoPodCraft) -> bool: return not c.motion.retire),
			roundi(240.0 / tick_s)), "the crew got home")


func test_a_rolled_ship_is_righted_before_the_pods_come_so_the_tanks_go_on_their_slots() -> void:
	if not await _start(&"saturn_4_tanker"):
		return
	await _park()
	assert_true(_run("cargo unload").ok)
	assert_true(_run("cargo time 0").ok)  # the pods' own work: they bring the tanks
	# Rolled a quarter turn about its nose: the pods' plan lays the tanks for an upright freighter.
	var s: Station = main.far_props.station
	var xform: Transform3D = main.ship.global_transform
	main.ship.reset_to(Transform3D(Basis(-xform.basis.z, PI * 0.5) * xform.basis, xform.origin))
	# Pods for one tank only, so the ship is still at work when it is on.
	_keep_busy(s.cargo_pods, CargoPodFleet.CAPACITY - 2)
	await _ticks(2)
	assert_gt(main.ship.global_basis.y.angle_to(s.global_basis.y), 1.0, "on its side")
	_fast()
	assert_true(_run("cargo start").ok)
	assert_true(await _until(func() -> bool: return _state() == "work", roundi(120.0 / DT * SPEED_UP)), "backed in")
	assert_lt(main.ship.global_basis.y.angle_to(s.global_basis.y), CargoVisit.FACING_RAD + 0.01, "righted first")
	var cargo: FreighterCargo = main.cargo_bay._cargo
	assert_true(await _until(func() -> bool: return cargo.job.pods_done() == 1, roundi(400.0 / DT)), "the first tank is on")
	var trip: CargoTrip = cargo.job.pods[0].trip
	var node: Node3D = cargo._pods[trip.pod_name]["node"]
	assert_eq(node.get_parent(), cargo, "on the hull")
	assert_almost_eq(node.position, cargo._pods[trip.pod_name]["offset"] as Vector3, Vector3.ONE * 1e-3, "on its own slot")
	var slot: Vector3 = main.ship.global_transform * (cargo._pods[trip.pod_name]["offset"] as Vector3)
	assert_lt(s.to_global(trip.pose_at(0.0).origin).distance_to(slot), 3.0, "where the pods brought it")
	assert_true(main.cargo_bay.abort().is_empty())


# `n` of the station's cargo pods are out on another job: they hang in the bay and never come home.
func _keep_busy(fleet: CargoPodFleet, n: int) -> void:
	var plan: CargoFerryPlan = CargoFerryPlan.build(main.far_props.station.hardpoints.cargo_bay,
			Hardpoints.load_collision_only(CargoPodScene.HARDPOINTS))
	for i: int in n:
		var m := CargoPodMotion.new()
		var routes: Array[BotRoute] = plan.routes_for(i)
		m.setup(routes[0], routes[1], Vector3.UP, 0.0)
		m.carry(null, 0)
		fleet.add_pod(m)
