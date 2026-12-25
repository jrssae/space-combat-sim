extends GutTest
## Traffic at the station on the real main scene (M7-T10, AC9, Q8 as refined): a civilian flies into the main docking bay
## with the drum's roll matched, the inner doors open ahead of it, it flies wholly into the black void behind them, they shut and
## it leaves the world (M7-T25); one comes out of the void through the opened doors, which shut behind it, and leaves; a Saturn backs in at the
## cargo bay's hold point and the station's cargo pods start carrying its cargo into the bay (M7-T30, M7-T34; the whole cycle of
## each hull is in `test_freighter_cargo`), and it leaves nose first; a wing scrambled from its Cobra
## arm is a wing with a leader and orders, and it engages a raid sent at the station. Flown with the physics rate and the
## time scale raised together.

const SCENARIO: String = "res://data/scenarios/station_launch.json"
const SPEED_UP: float = 8.0

var main: Main
var station: Station
var rams: int = 0
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	rams = 0
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	ContactScan.invalidate()


func _start(scenario: String = SCENARIO, player: StringName = &"") -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = scenario
	if player != &"":
		main.player_ship = player
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	station = main.far_props.station
	if station == null:
		return false
	main.combatant.damageable.invulnerable = true
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	return true


# Flies until `done` or `limit_s` of sim time; whether it was done.
func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func _watch_rams(c: Combatant) -> void:
	c.damageable.hit_taken.connect(func(info: HitInfo) -> void:
		rams += 1 if info != null and info.cause == HitInfo.CAUSE_RAM else 0)


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


# Whether a bot the pod needs is not holding it (one takes hold where the others have brought it to).
static func _unheld(pod: FerryPod) -> bool:
	for k: int in pod.holding.size():
		if pod.needs(k) and pod.holding[k] == 0 and not pod.at_grab(k):
			return true
	return false


func test_a_civilian_matches_the_drums_roll_flies_through_the_opened_doors_and_leaves_the_world_once_they_shut() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var result: ConsoleResult = _run("traffic dock near")
	assert_true(result.ok, "\n".join(result.lines))
	var c: Combatant = main.traffic.last_ship()
	assert_not_null(c, "a civilian took the lane")
	if c == null:
		return
	assert_true(DockingPlan.tunnel_types().has(main.ships.type_of(c)), "a hull that fits the mouth")
	_watch_rams(c)
	var lock: StationAirlock = station.airlock
	assert_not_null(lock, "the bay has its inner doors")
	assert_eq(lock.leaves.count(), 2, "both leaves found on the drum")
	var mouth: Vector3 = main.traffic.plan.mouth
	var axis: Vector3 = (station.global_basis * Vector3.BACK).normalized()
	var reach: Vector2 = StationAirlock.hull_reach(c.ship)
	var rolls := PackedFloat64Array()
	var off_axis: Array[float] = [0.0]
	var askew: Array[float] = [0.0]
	var seen: Dictionary = {"open_at_nose": -1.0, "closing_tail": INF, "last": 0.0, "shut_when_docked": false}
	var docked: Array[String] = []
	main.traffic.docked.connect(func(ship_name: String) -> void:
		docked.append(ship_name)
		seen["shut_when_docked"] = lock.doors.is_shut())
	var ship: Ship = c.ship
	var ok: bool = await _until(func() -> bool:
		if docked.is_empty() and is_instance_valid(ship):
			var local: Vector3 = station.to_local(ship.global_position)
			var depth: float = lock.depth_of(local)
			if float(seen["open_at_nose"]) < 0.0 and depth + reach.x >= 0.0:
				seen["open_at_nose"] = lock.doors.fraction  # how far open as its nose reaches the doors' plane
			if lock.doors.fraction < float(seen["last"]):
				seen["closing_tail"] = minf(float(seen["closing_tail"]), depth - reach.y)  # its tail while they close
			seen["last"] = lock.doors.fraction
			if local.z > mouth.z - 120.0 and depth < 0.0:
				# From 120 m outside the mouth to the doors: the roll about the bay's axis, and how far off the axis it flies.
				rolls.append(ship.angular_velocity.dot(axis))
				off_axis[0] = maxf(off_axis[0], Vector2(local.x, local.y).length())
			if local.z > mouth.z and depth < 0.0:
				# In the tunnel: how far its top is off the opening's up (square to the opening, its long side level).
				var drum: Basis = station.drum_body.global_basis
				var up: Vector3 = main.traffic.plan.up_in(drum)
				askew[0] = maxf(askew[0], absf(rad_to_deg(ship.global_basis.y.signed_angle_to(up, drum.z))))
		return not docked.is_empty(), 150.0)
	assert_true(ok, "it docked (%s)" % main.traffic.last_event)
	assert_eq(main.traffic.docked_count, 1)
	assert_eq(main.traffic.alive_count(), 0, "and left the world: back in its pool")
	assert_eq(rams, 0, "without touching the turning bay or its doors")
	assert_eq(float(seen["open_at_nose"]), 1.0, "the doors stood open before its nose reached them")
	assert_gt(float(seen["closing_tail"]), 0.0, "they closed only once it lay wholly behind them")
	assert_true(bool(seen["shut_when_docked"]), "it left the world behind shut doors")
	assert_gt(rolls.size(), 10)
	var spin: float = station.hardpoints.spin_rad_s
	for roll: float in rolls:
		if absf(roll - spin) > 0.2 * spin:
			fail_test("the roll matches the drum's %.3f rad/s from before the mouth: %.3f" % [spin, roll])
			break
	var clear: Vector2 = station.hardpoints.main_docking_bay["main_docking_bay_clear_half_m"]
	assert_lt(off_axis[0], clear.y - 10.0, "on the bay's axis (%.0f m to the core's roof)" % clear.y)
	assert_lt(askew[0], 5.0, "square to the opening through the tunnel (%.1f degrees at most)" % askew[0])
	gut.p("docking: roll %.3f to %.3f rad/s against the drum's %.3f, at most %.1f m off the axis, %.1f degrees off square; tail %.1f m past the doors as they closed" % [
			Array(rolls).min(), Array(rolls).max(), spin, off_axis[0], askew[0], float(seen["closing_tail"])])


func test_every_tunnel_hull_docks_without_touching_the_bay() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	for type: StringName in [&"narn_transport", &"centauri_brezebel"]:  # the Skylark docks above
		var before: int = main.traffic.docked_count
		assert_eq(main.traffic.dock(type, true), "", String(type))
		var c: Combatant = main.traffic.last_ship()
		rams = 0
		_watch_rams(c)
		assert_true(await _until(func() -> bool: return main.traffic.docked_count > before, 150.0), "%s docked" % type)
		assert_eq(rams, 0, "%s without touching the bay or its doors" % type)


func test_a_civilian_waits_in_the_void_comes_out_through_the_opened_doors_and_departs() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var result: ConsoleResult = _run("traffic undock")
	assert_true(result.ok, "\n".join(result.lines))
	var c: Combatant = main.traffic.last_ship()
	_watch_rams(c)
	var lock: StationAirlock = station.airlock
	var far: Vector3 = main.traffic.plan.dock_in[0]["at"]
	var ship: Ship = c.ship
	var reach: Vector2 = StationAirlock.hull_reach(ship)
	assert_almost_eq(ship.angular_velocity.dot(station.global_basis * Vector3.BACK), station.hardpoints.spin_rad_s, 0.01,
			"it starts turning with the drum")
	assert_gt(lock.depth_of(station.to_local(ship.global_position)) - reach.x, 0.0, "it starts wholly behind the doors, in the void")
	var seen: Dictionary = {"nose_before_open": INF, "rear_closing": -INF, "last": 0.0, "opened": false}
	assert_true(await _until(func() -> bool:
		var depth: float = lock.depth_of(station.to_local(ship.global_position))
		if not bool(seen["opened"]):
			seen["opened"] = lock.doors.is_open()
			seen["nose_before_open"] = minf(float(seen["nose_before_open"]), depth - reach.x)
		if lock.doors.fraction < float(seen["last"]):
			seen["rear_closing"] = maxf(float(seen["rear_closing"]), depth + reach.y)
		seen["last"] = lock.doors.fraction
		return station.to_local(ship.global_position).z < far.z + 200.0 and lock.doors.is_shut(), 120.0),
			"it flew out past the approach's far point and the doors shut behind it")
	assert_gt(float(seen["nose_before_open"]), 0.0, "it waited behind the doors until they stood open")
	assert_lt(float(seen["rear_closing"]), 0.0, "they closed only once it was wholly out")
	assert_eq(rams, 0, "without touching the bay or its doors")
	assert_eq(main.traffic.alive_of(&"undock"), 1, "and flies on to where it leaves")


func test_every_tunnel_hull_undocks_lying_square_without_touching_the_bay() -> void:
	# M7-T61: a hull waiting in the void stopped turning with the drum, and the Narn transport's 46 m span, 25 degrees askew
	# by the time the doors stood open, met the doorway's edge.
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var lock: StationAirlock = station.airlock
	for type: StringName in DockingPlan.tunnel_types():
		assert_eq(main.traffic.undock(type), "", String(type))
		var c: Combatant = main.traffic.last_ship()
		if c == null:
			continue
		var far: Vector3 = main.traffic.plan.dock_in[0]["at"]
		rams = 0
		_watch_rams(c)
		var ship: Ship = c.ship
		var reach: Vector2 = StationAirlock.hull_reach(ship)
		var askew: Array[float] = [0.0]
		var out: bool = await _until(func() -> bool:
			if not is_instance_valid(ship):
				return false
			var local: Vector3 = station.to_local(ship.global_position)
			if lock.depth_of(local) + reach.y > -lock.clear_m:  # not yet wholly out of the doors
				var drum: Basis = station.drum_body.global_basis
				var up: Vector3 = main.traffic.plan.up_in(drum)  # the opening's up: the drum's own on this station
				askew[0] = maxf(askew[0], absf(rad_to_deg(ship.global_basis.y.signed_angle_to(up, drum.z))))
			return local.z < far.z + 200.0, 120.0)
		assert_true(out, "%s came out past the approach's far point" % type)
		assert_eq(rams, 0, "%s without touching the bay or its doors" % type)
		assert_eq(c.damageable.hull.hp, c.damageable.hull.max_hp, "%s undamaged" % type)
		assert_lt(askew[0], 5.0, "%s lay square in the drum until it was out (%.1f degrees at most)" % [type, askew[0]])
		gut.p("%s: at most %.1f degrees off the drum's roll inside the doors" % [type, askew[0]])
		main.traffic.clear()
		assert_true(await _until(func() -> bool: return lock.doors.is_shut(), 30.0), "the doors shut before the next one")


func test_a_freighter_backs_in_and_the_cargo_pods_carry_its_first_block_into_the_cargo_bay() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var result: ConsoleResult = _run("traffic freighter saturn_3_freighter near")
	assert_true(result.ok, "\n".join(result.lines))
	var c: Combatant = main.traffic.last_ship()
	assert_eq(main.ships.type_of(c), DockingPlan.FREIGHTER_TYPE)
	_watch_rams(c)
	var ship: Ship = c.ship
	var hold: Vector3 = station.hardpoints.cargo_bay["cargo_bay_hold"]
	var entry: Vector3 = station.hardpoints.cargo_bay["cargo_bay_entry"]
	var to_bay: Vector3 = (station.global_basis * (entry - hold)).normalized()
	var unloading: Array[String] = []
	main.traffic.freighter_unloading.connect(func(ship_name: String) -> void: unloading.append(ship_name))
	# The last 300 m to the hold point are flown stern first.
	var backing: Array[float] = [1.0]
	var ok: bool = await _until(func() -> bool:
		var left: float = station.to_local(ship.global_position).distance_to(hold)
		if unloading.is_empty() and left < 300.0 and left > 20.0:
			backing[0] = minf(backing[0], (-ship.global_basis.z).dot(-to_bay))
		return not unloading.is_empty(), 240.0)
	assert_true(ok, "it reached the hold point and began to unload")
	assert_gt(backing[0], 0.9, "backing in: its nose away from the bay all the way (worst %.2f)" % backing[0])
	assert_lt(station.to_local(ship.global_position).distance_to(hold), 20.0, "at the hold point")
	assert_lt((-ship.global_basis.z).dot(to_bay), -0.9, "stern and pods toward the bay")
	assert_false(ship.hull.visible, "its hull is hidden: the stand-in parts and the pods show")
	var cargo := ship.get_node_or_null(NodePath(FreighterCargo.NODE_NAME)) as FreighterCargo
	assert_not_null(cargo)
	assert_eq(cargo.pod_count(), 3)
	assert_eq(cargo.crew_pods.size(), 3, "a convoy of cargo pods for it in the station's fleet, one a block (Q131)")
	var moved_alone: Array[int] = [0]
	var last: Array = [null, 0.0]
	# How far the freighter lies from where the pods take its blocks as the first comes free: it glides on after it reaches the bay.
	var off_m: Array[float] = [-1.0]
	# The pods fly 2 km between the hold point and the cargo bay's doors each way.
	var carried: bool = await _until(func() -> bool:
		var pod: FerryPod = cargo.job.current() if is_instance_valid(cargo) and cargo.job != null else null
		if pod != null and pod == last[0] and absf(pod.s - float(last[1])) > 1e-6 and _unheld(pod):
			moved_alone[0] += 1
		last[0] = pod
		last[1] = pod.s if pod != null else 0.0
		if off_m[0] < 0.0 and pod != null and pod.moved():
			off_m[0] = station.to_local(ship.global_position).distance_to(cargo.job.plan.hold)
		return main.traffic.pods_in >= 1, 400.0)
	assert_true(carried, "a cargo pod carried the first block into the cargo bay")
	assert_eq(moved_alone[0], 0, "no pod moved by itself")
	assert_between(off_m[0], 0.0, 0.5, "the first block comes off where it hung (%.1f m off)" % off_m[0])
	assert_eq(main.traffic.alive_of(&"freighter"), 1, "the freighter never went in")
	assert_eq(rams, 0, "and touched nothing")
	var pods_before: int = station.cargo_pods.pods.size()
	var crew: int = cargo.crew_pods.size()
	_run("traffic clear")
	assert_eq(station.cargo_pods.pods.size(), pods_before - crew, "its crew went with it")
	assert_true(ship.hull.visible or ship.is_far_dot(), "back in its pool whole")


func test_a_freighter_sent_to_shelter_mid_unload_keeps_the_blocks_moved() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	assert_true(_run("traffic freighter saturn_4_transport hold").ok)
	var c: Combatant = main.traffic.last_ship()
	var ship: Ship = c.ship
	assert_true(await _until(func() -> bool: return main.traffic.pods_in >= 1, 400.0), "the first block is in the bay")
	var cargo := ship.get_node_or_null(NodePath(FreighterCargo.NODE_NAME)) as FreighterCargo
	assert_not_null(cargo)
	assert_eq(main.traffic.set_shelter(true), 1)
	assert_eq(main.traffic.state_of(c), &"shelter")
	# As an aborted cargo visit (Q131): the block carried stays carried, the other goes back on (or stays) on its slot.
	var left: int = 4 - main.traffic.pods_in
	assert_between(left, 1, 3, "some of the four boxes still to go")
	assert_eq(StationCall.blocks_on(ship).size(), left, "every box not carried in is still on")
	assert_true(StationCall.is_loaded(ship), "loaded until every block is off")
	assert_true(await _until(func() -> bool: return not is_instance_valid(cargo) or cargo.job.cargo_done(), 120.0), "settled")
	assert_true(is_instance_valid(cargo) and not cargo.restored, "its look shows the boxes left")
	assert_false(ship.hull.visible)
	main.traffic.set_shelter(false)


func test_a_freighter_on_its_way_in_gives_way_to_the_player_and_comes_in_once_the_lane_is_clear() -> void:
	# Q138: the player's cargo visit goes first while the bay's freighter is still positioning; it waits at the spot beside the
	# lane while the player's ship lies on the lane, and comes in after.
	if not await _start(ScenarioLoader.FREE_FLIGHT_PATH, &"saturn_4_tanker"):
		pending("the babylon5_station_ref asset is not generated")
		return
	main.traffic.auto = false  # only the console's freighter
	assert_true(_run("traffic freighter saturn_4_transport near").ok)
	var c: Combatant = main.traffic.last_ship()
	_watch_rams(c)
	assert_eq(main.traffic.cargo_bay_phase(), CargoTraffic.Phase.POSITIONING, "on its way in")
	assert_true(_run("cargo park").ok)  # the player's ship on the lane at the hold point, as a visit hands it back
	await get_tree().physics_frame
	assert_true(main.cargo_bay.holds_bay(), "the player's ship holds the lane")
	assert_eq(main.traffic.cargo_rules.give_way_to_player(), 1)
	assert_eq(main.traffic.state_of(c), &"give_way")
	assert_eq(main.traffic.cargo_bay_phase(), CargoTraffic.Phase.FREE, "off the lane")
	var spot: Vector3 = station.to_global(main.traffic.cargo_wait_spot())
	assert_true(await _until(func() -> bool: return c.ship.global_position.distance_to(spot) < 100.0, 150.0), "at the waiting spot")
	await _until(func() -> bool: return false, 10.0)
	assert_eq(main.traffic.state_of(c), &"give_way", "it waits while the player's ship lies on the lane")
	assert_true(_run("cargo park 400").ok)  # off the lane
	assert_true(await _until(func() -> bool: return main.traffic.state_of(c) == &"lane", 2.0), "back on the lane")
	assert_true(await _until(func() -> bool: return main.traffic.cargo_bay_phase() == CargoTraffic.Phase.WORKING, 300.0),
			"backed in and worked by the pods")
	assert_eq(rams, 0, "and touched nothing")
	_run("traffic clear")


func test_a_scrambled_wing_is_a_wing_with_orders_and_engages_a_raid_on_the_station() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var result: ConsoleResult = _run("traffic raid 4")
	assert_true(result.ok, "\n".join(result.lines))
	assert_eq(main.traffic.alive_of(&"raid"), 4, "four raiders sent at the station")
	for entry: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		assert_eq(((entry.driver as AiPilotDriver).brain as AiPilot).context.objective_name, Station.DISPLAY_NAME)
	result = _run("traffic scramble beta")
	assert_true(result.ok, "\n".join(result.lines))
	var wing: Wing = main.wings.wing_named("BETA")
	assert_not_null(wing, "the launch made the station's wing")
	if wing == null:
		return
	assert_not_null(wing.leader, "with a leader")
	# Twelve Starfuries in four flights of three (M8-T19): this is the first, BETA 1 with its two wingmen.
	assert_eq(main.wings.flights_of("BETA").size(), 4, "four flights")
	assert_eq(main.wings.flight_strength("BETA"), LaunchDirector.WING_SIZE)
	assert_eq(wing.members().size(), 2, "and two on its slots")
	assert_eq(wing.order, AiContext.Order.ENGAGE_AT_WILL)
	await get_tree().physics_frame
	var second: AiPilot = (wing.members()[0].driver as AiPilotDriver).brain as AiPilot
	assert_true(second.context.has_slot, "a member is briefed with its slot")
	assert_eq(second.context.leader_id, wing.leader.targetable.get_instance_id())
	# Both waves away, then the raid arrives: some of the wing fight it.
	var raider_ids: Dictionary = {}
	for raider: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		raider_ids[raider.targetable.get_instance_id()] = true
	var engaged: bool = await _until(func() -> bool:
		for ally: Combatant in main.ships.alive(ShipPool.ALLY_TYPE):
			if raider_ids.has(ally.ship.targeting.selected_id()):
				return true
		return main.ships.alive(ShipPool.DEFAULT_TYPE).size() < 4, 200.0)
	assert_true(engaged, "the wing engaged the raid")


func test_traffic_dock_far_start_is_counted_and_docks() -> void:
	if not await _start():
		pending("the babylon5_station_ref asset is not generated")
		return
	var before: int = main.traffic.docked_count
	var reply: ConsoleResult = _run("traffic dock")
	assert_true(reply.ok, "\n".join(reply.lines))
	var asked: String = _run("traffic status").lines[0]
	# A gate holds the start until its vortex opens: status says so; without one the ship is in play at once.
	assert_true(main.traffic.alive_count() == 1 or (main.traffic.waiting_for_gate() == 1 and asked.contains("waiting for the gate")), asked)
	assert_true(await _until(func() -> bool: return main.traffic.alive_of(&"dock") == 1, 30.0), "one docking ship is in play")
	assert_eq(main.traffic.waiting_for_gate(), 0, "nothing waits for the gate any more")
	assert_true(_run("traffic status").lines[0].contains("last: dock"), "status names it")
	assert_true(await _until(func() -> bool: return main.traffic.docked_count > before, 300.0), "it docked")


func test_a_ship_is_loaded_behind_the_doors_only_while_they_are_shut() -> void:
	if not await _start():
		pending("the station is not generated")
		return
	var lock: StationAirlock = station.airlock
	assert_eq(lock.leaves.count(), 2, "both leaves found on the drum")
	assert_true(_run("airlock open").ok)
	assert_true(await _until(func() -> bool: return not lock.doors.is_shut(), 5.0), "the doors start to open")
	assert_string_contains(main.traffic.undock(&"skylark_transport"), "inner doors are not shut", "no ship is loaded behind open doors")
	assert_true(main.traffic.lane_taken(), "and no liner's shuttle is sent out")
	assert_true(_run("airlock auto").ok)
	assert_true(await _until(func() -> bool: return lock.doors.is_shut(), 30.0), "they shut again")
	assert_eq(main.traffic.undock(&"skylark_transport"), "", "once shut, one is")
	var state: Dictionary = DebugConsole.registry.read("airlock.depth")
	assert_almost_eq(float(state["value"]), lock.void_depth_m, 1e-3, "the console reads the bay's depth behind the doors")
	assert_gte(lock.void_depth_m, 152.0, "a 131 m hull with 10 m to spare at each end")
