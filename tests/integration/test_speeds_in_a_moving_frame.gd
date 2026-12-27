extends GutTest
## Every speed told to the pilots' brains is against the World's rest, so a pilot flies the same way whether the World's frame stands or
## moves against its anchor (it takes the player's speed past 2 km/s). Each case is flown in the real main scene twice, once in
## each frame, and its way against the anchor compared: past a jump vortex, on the traffic control's orders, to a wing's and a
## squadron's lead out of sight, drawn back to a carrier's way out, and on guard at a navigation point. The pieces of wrecks have theirs
## in `test_big_hull_avoidance`.

const STARFURY_SPEC: String = "res://assets/ships/starfury_aurora.tres"
const FRAME := Vector3(-300.0, 40.0, 120.0)
## How far apart the two ways may end, m.
const SAME_M: float = 3.0

var main: Main
var pilot: Combatant
var _threads: Variant
var _closest: float = INF


func before_each() -> void:
	get_tree().paused = false
	_threads = Settings.get_value(&"perf_threads")
	ContactScan.invalidate()


func after_each() -> void:
	Settings.set_value(&"perf_threads", _threads)
	await _end()


func _end() -> void:
	if main == null:
		return
	var host: Object = NativeBrains.host(get_tree())
	if host != null:
		host.set_lane_orders(PackedFloat64Array(), PackedInt64Array())
	main.queue_free()
	main = null
	await wait_physics_frames(2)
	ContactScan.invalidate()


func _start(frame: Vector3) -> void:
	await _end()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child(main)
	await wait_physics_frames(3)
	main.world.auto_boost_speed_mps = 0.0
	if frame != Vector3.ZERO:
		main.world.boost(frame)
	await wait_physics_frames(3)
	assert_almost_eq(main.world.rest_velocity(), -frame, Vector3.ONE * 0.01, "the frame's own speed")


# A Starfury at `at` (World) at `velocity` against the anchor, facing `forward`.
func _starfury(title: String, at: Vector3, forward: Vector3, velocity: Vector3 = Vector3.ZERO, faction: StringName = Factions.EARTH_ALLIANCE,
		behaviour: Dictionary = {"type": "ai", "profile": "ally_starfury"}) -> Combatant:
	var c: Combatant = ShipAssembly.build(load(STARFURY_SPEC) as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: faction,
		ShipAssembly.OPT_DISPLAY_NAME: title,
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	main.world.spawn(c.ship, main.world.to_universe(at), Basis.looking_at(forward, Vector3.UP))
	c.ship.linear_velocity = main.world.rest_velocity() + velocity
	c.driver.brain = BrainFactory.from_behaviour(behaviour, UniversePos.new(), 7)["brain"]
	c.ship.tier_exempt = true
	return c


# Where `pilot` gets to in `seconds` against the anchor, in the frame that moves at `frame`: `set_out` makes it, `each_tick` (may be
# null) runs before every tick.
func _way(frame: Vector3, seconds: float, set_out: Callable, each_tick: Callable = Callable()) -> Vector3:
	await _start(frame)
	await get_tree().physics_frame  # all is placed and read as a tick starts: there the frame and the bodies have moved equally far
	set_out.call()
	await get_tree().physics_frame
	var from: UniversePos = main.world.to_universe(pilot.ship.global_position)
	for i: int in roundi(seconds * 60.0):
		if each_tick.is_valid():
			each_tick.call()
		await get_tree().physics_frame
	return from.offset_to(main.world.to_universe(pilot.ship.global_position))


# Flies a case in a frame at rest and in one that moves, and wants the same way.
func _same_way(what: String, seconds: float, set_out: Callable, each_tick: Callable = Callable()) -> Vector3:
	var still: Vector3 = await _way(Vector3.ZERO, seconds, set_out, each_tick)
	var moving: Vector3 = await _way(FRAME, seconds, set_out, each_tick)
	assert_lt(still.distance_to(moving), SAME_M, "%s: %s in a frame at rest, %s in a moving one" % [what, still, moving])
	return still


# Off the player's top, clear of everything.
func _clear_place() -> Vector3:
	return main.ship.global_position + main.ship.global_basis.y * 1500.0


func _gate_frame() -> Transform3D:
	return main.gates.gate().vortex.true_frame()


func _order(order: PackedFloat64Array) -> void:
	NativeBrains.host(get_tree()).set_lane_orders(order, PackedInt64Array([pilot.ship.get_instance_id()]))


func test_a_pilot_keeps_out_of_a_jump_vortex() -> void:
	var way: Vector3 = await _same_way("past the vortex", 25.0, _bound_across_the_vortex, _look_how_near)
	assert_gt(way.length(), 1000.0, "it was under way")
	assert_gt(_closest, -50.0, "clear of the funnel and its margin")


func _bound_across_the_vortex() -> void:
	assert_true(main.gates._cmd_gate({&"action": &"approach", &"option": "5"}).ok)
	var frame: Transform3D = _gate_frame()
	pilot = _starfury("CROSSING", frame * Vector3(-3600.0, 0.0, 600.0), frame.basis.x, frame.basis.x * 150.0)
	var route := Route.new()
	route.name = "ACROSS THE FUNNEL"
	route.pace = Route.PACE_NONE
	route.cruise_mps = 150.0
	route.add(main.world.to_universe(frame * Vector3(4200.0, 0.0, 600.0)), &"", 1.0e9)
	BehaviourFollowPath.attach(pilot.driver.brain as AiPilot, route)
	assert_true(main.gates._cmd_gate({&"action": &"open", &"option": "arrival", &"hold_s": 60.0}).ok)


func _look_how_near() -> void:
	var v: Dictionary = VortexKeepOuts.volume(main.gates.gate().vortex)
	var near: Vector3 = Geometry3D.get_closest_point_to_segment(pilot.ship.global_position, v["a"], v["b"])
	_closest = minf(_closest, pilot.ship.global_position.distance_to(near) - float(v["radius"]))


func test_a_ship_told_to_hold_stays_at_its_place() -> void:
	var way: Vector3 = await _same_way("holding", 6.0, _told_to_hold)
	assert_lt(way.length(), 1.0, "it is there already")


func _told_to_hold() -> void:
	pilot = _starfury("HELD", _clear_place(), Vector3.FORWARD)
	_order(LaneOrder.hold(main.world, pilot.ship.global_position, Vector3.FORWARD))


func test_a_ship_told_to_run_its_lane_flies_down_it() -> void:
	var way: Vector3 = await _same_way("running in", 8.0, _told_to_run_in)
	assert_gt(way.length(), 50.0, "it runs in")


func _told_to_run_in() -> void:
	var gate: Jumpgate = main.gates.gate()
	pilot = _starfury("RUNNING", gate.global_transform * Vector3(300.0, 0.0, -4000.0), gate.global_basis.z.normalized())
	_order(LaneOrder.run(main.world, gate, Vector2(120.0, -40.0), 150.0, INF, true, false, false, false))


func test_a_wingman_flies_to_a_leader_out_of_sight() -> void:
	var way: Vector3 = await _same_way("to its leader", 10.0, _far_from_the_player)
	assert_gt(way.length(), 500.0, "it flies to its leader")


func _far_from_the_player() -> void:
	pilot = _starfury("ALPHA 2", main.ship.global_position + main.ship.global_basis.y * 9000.0, Vector3.FORWARD)
	assert_eq(main.wings.add_member(main.wings.player_wing(), pilot), 1)
	assert_true(DebugConsole.registry.execute("wing order form_hold")[0].ok)


func test_a_flights_lead_flies_to_its_squadrons_lead_out_of_sight() -> void:
	var way: Vector3 = await _same_way("to the squadron's lead", 10.0, _far_from_the_squadrons_lead, _brief_the_flight)
	assert_gt(way.length(), 500.0, "it flies to its squadron's lead")


var _flights: Array[Wing] = []


func _far_from_the_squadrons_lead() -> void:
	var at: Vector3 = _clear_place()
	var lead: Combatant = _starfury("BETA 1", at, Vector3.FORWARD)
	pilot = _starfury("BETA 4", at + Vector3(0.0, 9000.0, 0.0), Vector3.FORWARD)
	(pilot.driver.brain as AiPilot).add_behaviour(AiBehaviour.new(&"formation"))
	_flights.clear()
	for c: Combatant in [lead, pilot]:
		var wing := Wing.new("BETA", c, 2)
		wing.flight = _flights.size() + 1
		_flights.append(wing)


func _brief_the_flight() -> void:
	WingFlights.brief_flight_lead(_flights, _flights[1], (pilot.driver.brain as AiPilot).context, main.wings.flight_rules, main.world)


func test_a_fighter_chased_on_its_way_after_its_carrier_is_drawn_to_the_way_out() -> void:
	var way: Vector3 = await _same_way("drawn to the way out", 5.0, _chased_after_its_carrier)
	assert_gt(way.length(), 100.0, "it jinks")


func _chased_after_its_carrier() -> void:
	var at: Vector3 = _clear_place()
	pilot = _starfury("AFTER IT", at, Vector3.FORWARD, Vector3.FORWARD * 100.0)
	_starfury("TAIL", at + Vector3(0.0, 0.0, 600.0), Vector3.FORWARD, Vector3.FORWARD * 100.0, Factions.RAIDERS, {"type": "idle"})
	var carrier: CapitalShip = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "EAS Agamemnon", main.world.rest_velocity())
	main.world.spawn(carrier, main.world.to_universe(at + Vector3(0.0, 30000.0, 0.0)))
	carrier.set_course(Vector3.FORWARD, main.world.rest_velocity())
	var leave := CarrierLeave.new(carrier)
	leave._only_fly(pilot)
	leave._drawn_to(pilot, at + Vector3(4000.0, 0.0, 0.0))


func test_a_guard_at_a_navigation_point_stays_with_it() -> void:
	var way: Vector3 = await _same_way("on guard", 6.0, _on_guard_at_the_bay)
	assert_gt(way.length(), 5.0, "it goes to its post")


func _on_guard_at_the_bay() -> void:
	var bay: NavPoint = get_tree().get_nodes_in_group(Station.GROUP)[0].docking_bay
	var out: Vector3 = (bay.global_position - (bay.get_parent() as Node3D).global_position).normalized()
	pilot = _starfury("ON GUARD", bay.global_position + out * 2500.0, out)
	BehaviourGuard.attach(pilot.driver.brain as AiPilot, null, Station.DOCKING_BAY_NAME, Vector3(0.0, 0.0, 2000.0))


func test_one_thread_and_six_fly_the_same_in_a_moving_frame() -> void:
	var ends: Array[Vector3] = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		ends.append(await _way(FRAME, 4.0, _far_from_the_player))
		ends.append(await _way(FRAME, 4.0, _told_to_run_in))
	assert_eq(ends[0], ends[2], "to its leader")
	assert_eq(ends[1], ends[3], "down its lane")
