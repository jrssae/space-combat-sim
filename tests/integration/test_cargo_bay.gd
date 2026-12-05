extends GutTest
## Cargo visits at Babylon 5's cargo bay on the real main scene (M10-T101, Q122, Q124, Q127): a cargo vessel within reach with the
## bay targeted is offered a visit; a short hold of X (or Tab) starts it, the autopilot takes the ship to the hold point with the
## controls held, the station's cargo pods work it and, done, its cargo state flips and the controls come back at rest there; the
## same hold aborts it at any stage with nothing changed and the pods home; a hull that is not a cargo vessel is offered nothing.
## A cargo vessel sets out loaded, as its hull shows, so its first visit unloads; the look always follows the cargo state.
## The pods' work runs as long as the traffic's load of the hull; most tests shorten it with `cargo time`. The autopilot's legs
## fly with the physics rate and the time scale raised together. At the traffic's own time the pods set the clock (M10-T101): it
## waits while a fight holds them up, reads 100% and 0:00 only as the last block goes on its own slot, and the visit ends then.

const SHORT_S: float = 3.0
const DT: float = 1.0 / 60.0
const SPEED_UP: float = 8.0

var main: Main
var source: FakeInputSource
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	ContactScan.invalidate()


func _start(ship: StringName, raiders: int = 0) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = raiders
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	if main.far_props.station == null or main.cargo_bay.station() == null:
		pending("the babylon5_station asset is not generated")
		return false
	if main.traffic != null:
		main.traffic.auto = false  # no freighter of the run's own takes the bay meanwhile
	return true


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _seconds(s: float) -> void:
	await _ticks(ceili(s * float(Engine.physics_ticks_per_second)))


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _until(done: Callable, limit_ticks: int) -> bool:
	for i: int in limit_ticks:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


# Holds X (pad, or Tab with `keyboard`) for `seconds`, then lets go.
func _hold_x(seconds: float, keyboard: bool = false) -> void:
	source.hold(InputAdapter.AUTOTRACK, 1.0, keyboard)
	await _seconds(seconds)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)


# Parks at the bay (or `out_m` off the lane), the bay targeted, the pods' work shortened.
func _park(out_m: float = 0.0) -> void:
	assert_true(_run("cargo park %f" % out_m).ok)
	assert_true(_run("cargo time %f" % SHORT_S).ok)
	await _until(func() -> bool: return main.cargo_bay.offered(), 60)
	await _ticks(1)


# The short hold that starts a visit: the settings' hold and a little.
func _start_hold(keyboard: bool = false) -> void:
	await _hold_x(main.interactions.hold_s() + 0.2, keyboard)


func _state() -> String:
	return String(DebugConsole.registry.read("cargo.state")["value"])


func _at_hold() -> float:
	var s: Station = main.far_props.station
	return main.ship.global_position.distance_to(s.to_global(s.hardpoints.cargo_bay["cargo_bay_hold"]))


# Whether the ship looks as its cargo state says: the hull as built when loaded, without its cargo blocks when empty.
func _look_is(loaded: bool) -> bool:
	var empty_look: bool = false
	for child: Node in main.ship.get_children():
		empty_look = empty_look or (child is FreighterCargo and not (child as FreighterCargo).restored)
	return main.ship.hull.visible == loaded and empty_look == not loaded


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
	assert_string_contains(main._build_hud_input().ack_line, "CARGO UNLOADED, CONTROLS YOURS", "the HUD says how it ended")
	await _ticks(2)
	assert_true(_look_is(false), "the empty look stays")
	assert_string_contains(main.interactions.prompt_line(), "HOLD", "the next visit is offered")
	assert_false(main.interactions.prompt_line().contains("UNLOAD"), "and it loads")
	# The load, started with Tab: the cargo comes out of the bay onto the Saturn.
	await _start_hold(true)
	assert_true(main.cargo_bay.visit.loading, "an empty ship loads")
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi((SHORT_S + 30.0) / DT)), "loaded")
	assert_true(main.cargo_bay.is_loaded(), "loaded again")
	assert_true(_look_is(true), "and shows its cargo again")
	assert_eq([main.cargo_bay.loads, main.cargo_bay.unloads], [1, 1])
	await _ticks(2)
	assert_string_contains(main.interactions.prompt_line(), "UNLOAD CARGO", "it offers the unload next")


func test_the_autopilot_flies_in_from_off_the_lane_and_backs_in() -> void:
	if not await _start(&"saturn_4_tanker"):
		return
	await _park(400.0)
	assert_true(main.cargo_bay.offered(), "within reach off the lane")
	await _start_hold()
	assert_eq(_state(), "approach", "to the freighters' turning point first")
	assert_string_contains(main._build_hud_input().status_line, "AUTOPILOT ENGAGED, TO THE CARGO LANE", "the HUD says so")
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
	assert_string_contains(main._build_hud_input().ack_line, "CARGO VISIT ABORTED")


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
	main.ship.reset_to(Transform3D(main.ship.global_basis, bay + away * (Station.BAY_REACH_M + 200.0)))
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
		held_hud = held_hud or hud.contains("HELD UP")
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
	# The crew still out when the last tank went on flies home on its own and is taken off there.
	assert_true(await _until(func() -> bool: return fleet.pods.all(func(c: CargoPodCraft) -> bool: return not c.motion.retire),
			roundi(120.0 / tick_s)), "the crew got home")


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


# Starts a visit at the traffic's own time, the clock sped up, and waits for the pods' work.
func _start_real_visit() -> void:
	assert_true(_run("cargo park").ok)
	assert_true(_run("cargo time 0").ok)
	await _until(func() -> bool: return main.cargo_bay.offered(), 60)
	_fast()
	assert_true(_run("cargo start").ok)
	assert_true(await _until(func() -> bool: return _state() == "work", roundi(120.0 / DT * SPEED_UP)), "the pods' work starts")


func _pods_home(pods_before: int) -> bool:
	return await _until(func() -> bool: return main.far_props.station.cargo_pods.pods.size() == pods_before, roundi(150.0 / DT))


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
	assert_false(host.is_loaded())
	assert_eq(StationCall.blocks_on(main.ship).size(), 0, "every block off")
	assert_true(_look_is(false))
	assert_true(await _pods_home(pods_before), "and each pod went home")


func test_an_abort_keeps_the_blocks_moved_and_the_next_visit_moves_the_rest_both_ways() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	var host: CargoBayHost = main.cargo_bay
	var fleet: CargoPodFleet = main.far_props.station.cargo_pods
	var pods_before: int = fleet.pods.size()
	var total: int = StationCall.blocks_total(main.ship)
	assert_eq(total, 2, "a Saturn 4 carries two long pods")
	var full_unload: float = host.hold_s()
	await _start_real_visit()
	# Unloading: the first block goes in, the second is in its pods' grip, and the pilot aborts.
	var job: CargoFerryJob = host._cargo.job
	var second: FerryPod = job.pods[1]
	assert_true(await _until(func() -> bool: return job.pods_done() == 1 and second.holding.has(1) and second.s > 50.0,
			roundi(400.0 / DT)), "one block in, the other in a grip")
	var cargo: FreighterCargo = host._cargo
	assert_eq(host.abort(), "")
	assert_eq(StationCall.blocks_on(main.ship), PackedStringArray([second.trip.pod_name]), "the block carried stays carried")
	assert_true(host.is_loaded(), "loaded until every block is off")
	assert_true(await _until(func() -> bool: return second.done(), roundi(200.0 / DT)), "the block in the grip goes back")
	assert_true(second.aboard(), "on its own slot again")
	assert_true(is_instance_valid(cargo) and not cargo.restored, "the look shows one block on")
	assert_false(main.ship.hull.visible)
	assert_true(await _pods_home(pods_before))
	assert_true(_run("cargo status").text().contains("blocks 1/2 on"), "the console says how many")
	var rest: PackedStringArray = StationCall.blocks_to_move(main.ship)
	assert_eq(rest, PackedStringArray([second.trip.pod_name]))
	assert_almost_eq(host.hold_s(), CargoLoadTime.of(&"saturn_4_transport", false, rest), 1e-3, "the time of the block left")
	assert_lt(host.hold_s(), full_unload, "less than the whole set")
	# The next visit unloads the block left and nothing else.
	await _start_real_visit()
	assert_false(host.visit.loading, "it carries on unloading")
	assert_eq(host._cargo.job.pods.size(), 1, "only the block left")
	assert_true(await _until(func() -> bool: return host.visit == null, roundi((host.visit.work_s + 30.0) / DT)), "done")
	assert_false(host.is_loaded(), "empty now")
	assert_eq(StationCall.blocks_on(main.ship).size(), 0)
	assert_true(await _pods_home(pods_before))
	# Loading: the first block goes on, then the pilot aborts; the ship stays empty until both are on.
	await _start_real_visit()
	assert_true(host.visit.loading)
	job = host._cargo.job
	assert_true(await _until(func() -> bool: return job.pods_done() == 1, roundi(400.0 / DT)), "one block on")
	var first_on: String = job.delivered_names()[0]
	host.abort()
	assert_false(host.is_loaded(), "empty until every block is on")
	assert_eq(StationCall.blocks_on(main.ship), PackedStringArray([first_on]))
	assert_true(await _pods_home(pods_before))
	assert_true(_look_is(false), "the hull shows one block, not the whole set")
	await _start_real_visit()
	assert_true(host.visit.loading, "it carries on loading")
	assert_eq(host._cargo.job.pods.size(), 1, "only the block left")
	assert_true(await _until(func() -> bool: return host.visit == null, roundi((host.visit.work_s + 30.0) / DT)), "done")
	assert_true(host.is_loaded(), "loaded now")
	assert_eq(StationCall.blocks_on(main.ship).size(), total)
	assert_true(_look_is(true), "the hull as built")
	assert_eq([host.loads, host.unloads, host.aborts], [1, 1, 2])


func test_raiders_hold_the_pods_only_within_their_weapons_reach_and_10_s_after_they_resume() -> void:
	# Q134: the pods hold only while a raider has the bay, a pod or the freighter within its own weapons' reach (a raider's plasma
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
	# A raider far off the bow draws the heavy cannons beside the bay, but has nothing of the pods' work in its reach.
	var shots: Array[int] = [0]
	for m: TurretMount in grid.mounts:
		m.shot_fired.connect(func(_at: Vector3) -> void: shots[0] += 1)
	assert_true(_run("spawn raider idle 3500").ok)
	var reach: float = CargoRaidWatch.reach_of_ship(raiders.call()[0] as Combatant)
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
	assert_string_contains(host.visit_line(), "HELD UP", "the HUD says so")
	var raider: Combatant = raiders.call()[0]
	raider.ship.reset_to(Transform3D(raider.ship.global_basis, main.ship.global_position - main.ship.global_basis.z * 3500.0))
	var left_s: float = fleet.now_s()
	var all_clear: Array[bool] = [false]
	assert_true(await _until(func() -> bool:
		all_clear[0] = all_clear[0] or host.visit_line().contains("ALL CLEAR, PODS RESUMING")
		return not fleet.raided(), roundi(30.0 / DT)), "the pods resume")
	assert_almost_eq(fleet.now_s() - left_s, CargoRaidWatch.RESUME_S, 0.75, "10 s after it left their reach")
	await _ticks(2)
	all_clear[0] = all_clear[0] or host.visit_line().contains("ALL CLEAR, PODS RESUMING")
	assert_true(all_clear[0], "and the HUD announces it")
	assert_false(host.visit_line().contains("HELD UP"), "no longer held up")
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


# --- the cargo bay's line (Q138) ------------------------------------------------------------------------------------------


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
	assert_eq(main.cargo_bay.bay_phase(), CargoQueue.Phase.POSITIONING)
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
	assert_true(await _until(func() -> bool: return main.cargo_bay.bay_phase() == CargoQueue.Phase.WORKING, 120), "pods at work")
	var rams: Array[int] = [0]
	_count_rams(main.combatant, rams)
	_count_rams(c, rams)
	await _park(400.0)
	assert_true(main.cargo_bay.offered(), "the visit is offered, not refused")
	await _start_hold()
	assert_eq(_state(), "queue", "next in line")
	assert_string_contains(main._build_hud_input().status_line, "CARGO BAY: NEXT IN LINE", "the HUD says so")
	assert_true(main.controls_locked(), "the autopilot has the controls")
	assert_eq(String(main.autopilot_abort.offered()), "cargo", "and the abort's hold works in line too")
	assert_string_contains(_run("cargo status").text(), "player: next in line", "cargo status shows the line")
	await _ticks(2)
	assert_gt(main.autopilot_abort.prompt_frame().ack_pos.y, HudLayout.compute(main._build_hud_input()).ack_pos.y,
			"the abort prompt sits under the HUD's lines (M10-T100)")
	_fast()
	assert_true(await _until(func() -> bool: return main.cargo_bay._to_spot_m() < 30.0, roundi(120.0 / DT)), "at the waiting spot")
	assert_eq(_state(), "queue", "and holds there while the pods work")
	assert_false(main.cargo_bay.on_cargo_lane(), "off the lane")
	var bay: Vector3 = main.far_props.station.cargo_bay.global_position
	assert_lt(main.ship.global_position.distance_to(bay), Station.BAY_REACH_M, "within the cargo bay's reach")
	assert_eq(main.traffic.state_of(c), &"lane", "the freighter being worked never gives way")
	# The freighter is loaded and pulls out; the bay is free and the autopilot takes the player in.
	assert_true(await _until(func() -> bool: return _state() != "queue", roundi(300.0 / DT)), "the bay came free")
	assert_ne(main.traffic.state_of(c), &"lane", "only once the freighter was off the lane")
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi(300.0 / DT)), "the visit completes")
	assert_eq([main.cargo_bay.unloads, main.cargo_bay.aborts], [1, 0])
	assert_lt(_at_hold(), CargoVisit.HOLD_AT_M + 1.0, "handed back at the hold point")
	assert_eq(rams[0], 0, "nobody rammed anybody")


func test_a_freighter_still_positioning_gives_way_and_comes_in_after_the_player() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	var c: Combatant = _freighter("saturn_3_freighter near")  # on the lane's first point, on its way in
	await _ticks(2)
	assert_eq(main.cargo_bay.bay_phase(), CargoQueue.Phase.POSITIONING)
	var rams: Array[int] = [0]
	_count_rams(main.combatant, rams)
	_count_rams(c, rams)
	await _park(400.0)
	await _start_hold()
	assert_ne(_state(), "queue", "the player has priority")
	assert_false(main._build_hud_input().status_line.contains("NEXT IN LINE"))
	assert_eq(main.traffic.state_of(c), &"give_way", "the freighter gives way")
	assert_eq(main.traffic.gave_way_count, 1)
	assert_eq(main.cargo_bay.bay_phase(), CargoQueue.Phase.FREE, "and leaves the lane to the player")
	_fast()
	assert_true(await _until(func() -> bool: return main.cargo_bay.visit == null, roundi(400.0 / DT)), "the player's visit completes")
	assert_eq(main.cargo_bay.unloads, 1)
	await _seconds(5.0)
	assert_eq(main.traffic.state_of(c), &"give_way", "it waits while the player's ship lies on the lane")
	assert_lt(_spot_m(c), 100.0, "at the waiting spot")
	# The player pulls off the lane: the freighter comes in and the pods work it.
	assert_true(_run("cargo park 400").ok)
	assert_true(await _until(func() -> bool: return main.traffic.state_of(c) == &"lane", 30), "back on the lane")
	assert_true(await _until(func() -> bool: return main.cargo_bay.bay_phase() == CargoQueue.Phase.WORKING, roundi(300.0 / DT)),
			"backed in after the player and worked")
	assert_eq(rams[0], 0, "nobody rammed anybody")


func test_an_abort_while_next_in_line_hands_back_the_controls_and_the_freighter_is_worked_on() -> void:
	if not await _start(&"saturn_4_transport"):
		return
	var c: Combatant = _freighter("saturn_4_transport hold")
	assert_true(await _until(func() -> bool: return main.cargo_bay.bay_phase() == CargoQueue.Phase.WORKING, 120), "pods at work")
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
	assert_eq(main.cargo_bay.bay_phase(), CargoQueue.Phase.WORKING)
	assert_string_contains(main._build_hud_input().ack_line, "CARGO VISIT ABORTED")
