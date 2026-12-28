extends GutTest
## Hulls the gate flies through its line-up (`Jumpgate._fly_in`: a `Ship` with an AI pilot; capitals are flown by their own
## helm) go through the mouth with their jump axis within 5 degrees of the gate's (Q14) and never cross the plane unswallowed.
## A full flight per hull cost CI over 20 minutes, so this flies one hull per turn-rate class (`SIDE_ON_HULLS`); every hull in
## the catalog has its run-in's turn checked in `tests/unit/test_gate_facing.gd`.
##
## Side-on: from 600 m beside the axis lane, crossing toward it. Fighters and shuttles cross at the traffic's cruise speed;
## a heavy hull, which could not stop on the lane from that (a Saturn 8 needs over a minute to turn round), at its own speed
## from `HEAVY_MPS`. On the route: the slowest turners as the traffic sends them, at its cruise speed down the departure
## route. The route brings them in within a few degrees of the axis: they latch near the axis heading into the mouth, so they
## do not exercise the side-on approach and its stop (the side-on starts do). In one an arrival is asked for late, when the
## ship can no longer stop short of the plane: it goes first (`GateDepartureOrder`). Getting into line has no time limit: the
## times are printed, and the hang guard (`hang_guard_s`) only catches a ship that never gets in line. A slow file.

## The side-on start: 600 m beside the axis lane, 600 m out.
const START := Vector3(600.0, 0.0, -600.0)
const CRUISE_MPS: float = 120.0
## A guard against a hull that never gets in line, s: not a design bound. This much, plus `HANG_GUARD_TURNS` of the hull's
## turn round (`GateFacing.turn_s`), so a fighter that hangs fails in minutes and a Saturn 8 still has its slow line-up.
const HANG_GUARD_MIN_S: float = 120.0
const HANG_GUARD_TURNS: float = 3.0
## One hull per turn-rate class, flown side-on: a fighter (about 1 rad/s), a shuttle (0.5), a light transport (0.25), a Saturn 4
## (0.1) and the slowest turner, a Saturn 8 tanker (0.02, with the weakest RCS).
const SIDE_ON_HULLS: Array[StringName] = [&"starfury_ally", &"ea_shuttle", &"skylark_transport", &"saturn_4_transport",
		&"saturn_8_tanker"]
## Freighters flown side-on again with half of their boxes and with none: lighter than their spec, so quicker.
const LIGHT_HULLS: Array[StringName] = [&"saturn_3_freighter", &"saturn_4_transport", &"saturn_8_tanker"]
## The heavy hulls' side-on crossing speeds, m/s; every other hull crosses at `CRUISE_MPS`.
const HEAVY_MPS: Dictionary = {&"saturn_3_freighter": 40.0, &"saturn_4_transport": 35.0, &"saturn_4_tanker": 30.0,
		&"saturn_8_transport": 18.0, &"saturn_8_tanker": 14.0, &"skylark_transport": 55.0, &"narn_transport": 55.0,
		&"centauri_brezebel": 55.0, &"brakiri_bokmai": 50.0, &"ea_panama": 18.0, &"ea_construction_tender": 45.0}
## The slowest turners, flown down the departure route as the traffic sends them.
const ROUTE_HULLS: Array[StringName] = [&"saturn_8_tanker", &"saturn_3_freighter"]
## The late arrival: asked for as the ship comes this near the gate, m (a Saturn 3 at cruise needs over 2 km to stop).
const LATE_ARRIVAL_M: float = 1500.0

const GateCrossingMeterRef = preload("res://tests/fixtures/gate_crossing_meter.gd")

var main: Main
var meter: Node = null


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	return SlowTests.skip_reason()


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()


## The hulls the gate flies: every pooled hull but the capitals and the player's own.
static func flown_hulls() -> Array[StringName]:
	var out: Array[StringName] = []
	for type: StringName in ShipCatalog.types():
		if type != ShipCatalog.PLAYER_TYPE and ShipCatalog.entry_text(type, "role") != "capital":
			out.append(type)
	return out


func test_the_tables_name_flown_hulls() -> void:
	var hulls: Array[StringName] = flown_hulls()
	assert_gt(hulls.size(), 20, "the catalog's hulls")
	for type: StringName in HEAVY_MPS.keys() + SIDE_ON_HULLS + ROUTE_HULLS:
		assert_has(hulls, type, "%s is a hull the gate flies" % type)


## The hang guard for a ship of `capability`, s.
static func hang_guard_s(capability: ShipCapability) -> float:
	return HANG_GUARD_MIN_S + HANG_GUARD_TURNS * GateFacing.turn_s(PI, capability)


func test_a_hull_of_each_turn_rate_goes_through_from_beside_the_mouth() -> void:
	await _side_on(SIDE_ON_HULLS)


func test_a_freighter_goes_through_with_half_its_boxes() -> void:
	await _side_on(LIGHT_HULLS, 0.5)


func test_a_freighter_goes_through_with_none_of_its_boxes() -> void:
	await _side_on(LIGHT_HULLS, 0.0)


# Each hull of `types` from beside the lane, one after the other, a cargo vessel with this `share` of its boxes on.
func _side_on(types: Array[StringName], share: float = 1.0) -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	for type: StringName in types:
		var at: UniversePos = main.world.to_universe(gate.global_transform * START)
		var made: Dictionary = BrainFactory.from_behaviour(ShipCatalog.civilian_behaviour(type), at, hash([type, 0]))
		if main.ships.free_count(type) < 1:
			main.ships.prepare(type, 1)  # a hitch, for the test only
		var c: Combatant = main.ships.acquire(String(type), at, Basis.IDENTITY, Vector3.ZERO, made["brain"] as PilotBrain, type)
		assert_not_null(c, "a %s from the pool" % type)
		if c == null:
			continue
		c.damageable.invulnerable = true
		var ship: Ship = c.ship
		if share < 1.0:
			var boxes: PackedStringArray = StationCall.blocks_on(ship)
			StationCall.record_blocks(ship, boxes.slice(0, floori(boxes.size() * share)))
			StationCall.show(ship)
			assert_lt(ship.mass, ship.spec.mass, "%s is lighter" % type)
		var capability: ShipCapability = ship.capability()
		var start_velocity := Vector3(-float(HEAVY_MPS.get(type, CRUISE_MPS)), 0.0, 0.0)
		var heading: Vector3 = gate.global_basis * start_velocity.normalized()
		ship.reset_to(Transform3D(Basis.looking_at(heading, gate.global_basis.y), gate.global_transform * START))
		ship.linear_velocity = main.world.rest_velocity() + gate.global_basis * start_velocity
		ship.angular_velocity = Vector3.ZERO
		var missed: int = gate.missed
		var crossings: int = (meter.get("crossings") as Array).size()
		var through: Array[bool] = [false]
		gate.traffic.ask_departure([ship] as Array[Node3D], func(_body: Node3D) -> void: through[0] = true,
				{"swallow_s": GateJump.SWALLOW_S})
		var guard: float = hang_guard_s(capability)
		var t: float = 0.0
		while t < guard and not through[0]:
			await get_tree().physics_frame
			t += 1.0 / 60.0
		var crossed: Array = meter.get("crossings")
		var at_plane: Dictionary = crossed.back() if crossed.size() > crossings else {}
		gut.p("%s side-on at the plane, %.0f t: %s" % [type, ship.mass / 1000.0, at_plane])
		assert_lte(float(at_plane.get("deg", INF)), GateFacing.JUMP_FACING_DEG, "%s's jump axis on the gate's at the plane" % type)
		gut.p("%s (mains %.1f, RCS %.1f m/s^2, turns %.2f rad/s, crossing at %.0f m/s): through in %.1f s" % [type,
				capability.a_main, minf(capability.a_rcs.x, capability.a_rcs.y), minf(capability.rate_max_rad.x,
				capability.rate_max_rad.y), -start_velocity.x, t])
		assert_true(through[0], "%s through within the %.0f s hang guard (now at %s)" % [type, guard,
				gate.local_of(ship.global_position)])
		assert_eq(gate.missed, missed, "%s never across the plane without being swallowed" % type)
		if not through[0]:
			gate.cancel_departure(ship)
		main.ships.release(c)  # out of play, so the next hull flies alone
		var wait: int = 0
		while gate.vortex.is_active() and wait < 60 * 30:  # each hull starts with the vortex shut, as in play
			await get_tree().physics_frame
			wait += 1


func test_a_saturn_8_tanker_on_the_departure_route_goes_through() -> void:
	await _down_the_route(ROUTE_HULLS[0])


func test_a_saturn_3_freighter_that_cannot_stop_goes_through_before_a_late_arrival() -> void:
	# Held back, it would fly on into the forming arrival vortex and be destroyed there: it goes first, the arrival after it.
	await _down_the_route(ROUTE_HULLS[1], LATE_ARRIVAL_M)


# A civilian of `type` joins the outbound run 7 km from the gate, as the traffic sends one, and flies the departure route at the
# traffic's cruise speed: through within its hang guard, its departure finished, never across the plane beside the mouth.
# With `arrival_at_m`, an arrival is asked for as the ship comes that near the gate; it opens once the ship is through.
func _down_the_route(type: StringName, arrival_at_m: float = -1.0) -> void:
	var gate: Jumpgate = await _launch()
	if gate == null:
		return
	var traffic: StationTraffic = main.traffic
	var length: float = traffic._run_length(traffic.plan.dock_in)
	var ends: float = minf(StationTraffic.RUN_END_M, length * 0.5)
	var c: Combatant = traffic._join_outbound(type, (length - 7000.0 - ends) / maxf(length - 2.0 * ends, 1.0), {})
	assert_not_null(c, "a %s on the run" % type)
	if c == null:
		return
	c.damageable.invulnerable = true
	var finished: int = traffic.undocked_count + traffic.freighters_done
	var asked: bool = false
	var arrived: Array[bool] = [false]
	var arrived_at: float = -1.0
	var through_at: float = -1.0
	var departed: int = gate.departed
	var t: float = 0.0
	var from_zone: float = -1.0
	var guard: float = hang_guard_s(ShipCapability.from_spec(c.ship.spec, c.ship.get_layout())) + 60.0  # and the run to the gate
	while t < guard and (through_at < 0.0 or asked and arrived_at < 0.0):
		await get_tree().physics_frame
		t += 1.0 / 60.0
		if through_at < 0.0 and gate.departed != departed:
			through_at = t
		if arrived[0] and arrived_at < 0.0:
			arrived_at = t
		var range_m: float = c.ship.global_position.distance_to(gate.global_position) if through_at < 0.0 else INF
		if from_zone < 0.0 and range_m < Jumpgate.LINE_UP_ZONE_M:
			from_zone = t
		if arrival_at_m > 0.0 and not asked and range_m < arrival_at_m:
			asked = true
			gate.traffic.ask_arrival(func() -> void: arrived[0] = true)
			assert_false(gate.arrival_first(), "it cannot stop short of the plane: the departure goes first")
	gut.p("%s down the route, at the plane: %s" % [type, meter.get("crossings")])
	assert_eq((meter.get("crossings") as Array).size(), 1, "%s crossed into the open mouth once" % type)
	assert_lte(float(meter.call("worst_deg")), GateFacing.JUMP_FACING_DEG, "%s's jump axis on the gate's at the plane" % type)
	gut.p("%s down the route: through %.1f s after joining it, %.1f s after reaching the gate's zone%s" % [type, through_at,
			through_at - from_zone, ", the late arrival out at %.1f s" % arrived_at if asked else ""])
	if arrival_at_m > 0.0:
		assert_true(asked, "an arrival was asked for")
		assert_gt(arrived_at, through_at, "the arrival came out after it went through")
	assert_eq(gate.departed, departed + 1, "%s went through within the %.0f s hang guard (now at %s)" % [type, guard,
			gate.local_of(c.ship.global_position)])
	assert_eq(traffic.undocked_count + traffic.freighters_done, finished + 1, "its departure finished (`on_through`)")
	assert_eq(gate.missed, 0, "%s never across the plane without being swallowed" % type)


func _launch() -> Jumpgate:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 5
	main.encounters = false
	main.encounter_pools_path = "res://data/encounters/free_flight.json"
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var gate: Jumpgate = main.gates.gate()
	if main.far_props.station == null or gate == null or not main.traffic.lanes_ready():
		pending("the station or the gate is not built here")
		return null
	main.combatant.damageable.invulnerable = true
	meter = GateCrossingMeterRef.attach(self, gate)
	return gate
