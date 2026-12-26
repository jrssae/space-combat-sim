extends TierHandoverCase
## A freighter is flown by the mass it has now, its cargo pods counted: its pilot, the flight assist and the far tier plan with
## what its thrust gives a loaded hull, so it stops where it means to. The Brakiri Bokmai is the hull whose pods weigh
## something. Its load may change at any time (loaded, unloaded, one pod off, handed out again by the pool, parked far away),
## and an empty hull flies by its spec itself. Real pooled ships, real physics frames.

const BOKMAI: StringName = &"brakiri_bokmai"
## Where the ships start from, near the player, so all are flown in full.
const START: Vector3 = Vector3(-3000.0, 0.0, 6000.0)


## Flies ahead and stops at a point `to_go_m` on, on its retros, with the margin a patrol plans with.
class StopBrain extends PilotBrain:
	var stop_at_z: float = 0.0
	## The furthest it came past the point before it first stood still, m.
	var past_m: float = 0.0
	var stopped: bool = false

	func think(p: Perception, _dt: float) -> PilotCommand:
		var to_go: float = p.position.z - stop_at_z
		if not stopped:
			past_m = maxf(past_m, -to_go)
			stopped = -p.velocity.z < 1.2
		var cmd := PilotCommand.new()
		var speed: float = signf(to_go) * minf(StoppingDistance.speed_for_mps(absf(to_go), p.capability.a_retro, 0.8), 400.0)
		cmd.flight = DockAutopilot.lane(p.position, p.velocity, p.basis, Vector3(p.position.x, p.position.y, 0.0), Vector3.FORWARD,
				speed, p.capability)
		return cmd


func before_each() -> void:
	super.before_each()
	if CargoPods.of(player.ship) == null and Hardpoints.load_file(ShipCatalog.spec_for(BOKMAI).hardpoints_path()).valid:
		pool.prepare(BOKMAI, 4)


func _skipped() -> bool:
	if Hardpoints.load_file(ShipCatalog.spec_for(BOKMAI).hardpoints_path()).valid:
		return false
	pending("the brakiri_bokmai asset is not generated (scripts/gen_assets.sh)")
	return true


func _freighter(display_name: String, pods: int, at: Vector3, brain: PilotBrain = null, velocity: Vector3 = Vector3.ZERO) -> Combatant:
	var c: Combatant = pool.acquire(display_name, world.to_universe(at), Basis.IDENTITY, velocity, brain, BOKMAI)
	assert_not_null(c, "a Bokmai from the pool")
	c.cargo_pods.set_count(pods)
	return c


# What a hull of the Bokmai's spec can do at `ship`'s mass and inertia, from the numbers alone.
func _able_at_its_mass(ship: Ship) -> ShipCapability:
	var weighed: ShipSpec = ship.spec.duplicate()
	weighed.mass = ship.mass
	weighed.inertia = ship.inertia
	return ShipCapability.from_spec(weighed, ship.get_layout())


# --- it stops where it means to --------------------------------------------------------------------------------------


func test_a_loaded_freighter_told_to_stop_at_a_point_stops_there_as_an_empty_one_does() -> void:
	if _skipped():
		return
	var brains: Array[StopBrain] = []
	for i: int in 2:
		var brain := StopBrain.new()
		var c: Combatant = _freighter("STOP %d" % i, 3 * i, START + Vector3(800.0 * i, 0.0, 0.0), brain, Vector3(0.0, 0.0, -30.0))
		brain.stop_at_z = c.ship.global_position.z - 700.0
		brains.append(brain)
	var ticks: int = 0
	while not (brains[0].stopped and brains[1].stopped) and ticks < 60 * 90:
		await _ticks(10)
		ticks += 10
	gut.p("past the point: empty %.2f m, loaded %.2f m" % [brains[0].past_m, brains[1].past_m])
	assert_true(brains[0].stopped and brains[1].stopped, "both came to a stop")
	assert_lt(brains[0].past_m, 3.0, "the empty one at its point")
	assert_lt(brains[1].past_m, 3.0, "and so the loaded one, though it brakes at two thirds of the rate")


func test_a_native_pilot_told_to_hold_stops_there_with_a_load_it_took_on_in_flight() -> void:
	if _skipped():
		return
	var host: Object = NativeBrains.host(get_tree())
	var past: PackedFloat64Array = []
	for pods: int in [0, 3]:
		var at := START + Vector3(1500.0, 0.0, 0.0)
		var c: Combatant = _freighter("HOLD %d" % pods, 0, at, _ai_brain(at, 7))
		await _ticks(6)  # its slot is bound to the empty hull
		c.cargo_pods.set_count(pods)
		var hold: UniversePos = world.to_universe(at + Vector3(0.0, 0.0, -1500.0))
		var floats: PackedFloat64Array = LaneOrder.hold(world, world.universe_to_local(hold), Vector3.ZERO, Vector3.ZERO)
		host.set_lane_orders(floats, PackedInt64Array([c.ship.get_instance_id()]))
		var furthest: float = -INF
		var fastest: float = 0.0
		for tick: int in 60 * 90:
			await _ticks(1)
			furthest = maxf(furthest, (world.universe_to_local(hold) - c.ship.global_position).z)
			fastest = maxf(fastest, c.ship.linear_velocity.length())
			if fastest > 20.0 and c.ship.linear_velocity.z > -1.2:
				break
		host.set_lane_orders(PackedFloat64Array(), PackedInt64Array())
		past.append(furthest)
		gut.p("%d pods: %.2f m past its waiting point, fastest %.1f m/s" % [pods, furthest, fastest])
		assert_gt(fastest, 20.0, "it flew there")
		pool.release(c)
		await _ticks(2)
	assert_lt(past[1], past[0] + 2.0, "the loaded one goes no further than the empty one")


# --- every change of the pods ------------------------------------------------------------------------------------------


func test_what_the_ship_plans_with_follows_every_change_of_its_pods() -> void:
	if _skipped():
		return
	var c: Combatant = _freighter("LOADS", 3, START, IdleBrain.new())
	var ship: Ship = c.ship
	var held: ShipCapability = GateDepartureOrder.capability_of(ship)
	await _ticks(3)
	for pods: int in [3, 0, 2, 1, 3]:
		c.cargo_pods.set_count(pods)
		_assert_flown_as_weighed(ship, held, "%d pods" % pods)
		assert_almost_eq(ship.mass, ship.spec.mass + pods * c.cargo_pods.pod_mass_kg, 1.0, "%d pods weigh what they do" % pods)
	c.cargo_pods.set_count(0)
	assert_same(ship.flown_spec(), ship.spec, "an empty hull is flown by its spec itself")
	var others: Array[Combatant] = []
	while pool.free_count(BOKMAI) > 0:
		others.append(_freighter("OTHER", 0, START + Vector3(500.0 * (others.size() + 1), 0.0, 0.0)))
	pool.release(c)
	var again: Combatant = pool.acquire("AGAIN", world.to_universe(START), Basis.IDENTITY, Vector3.ZERO, IdleBrain.new(), BOKMAI)
	assert_same(again, c, "the same ship from the pool")
	_assert_flown_as_weighed(again.ship, held, "handed out again")
	assert_almost_eq(again.ship.mass, ship.spec.mass + 3.0 * c.cargo_pods.pod_mass_kg, 1.0, "with every pod")
	assert_eq(ShipCatalog.spec_for(BOKMAI).mass, ship.spec.mass, "the type's own numbers stay")


func _assert_flown_as_weighed(ship: Ship, held: ShipCapability, what: String) -> void:
	var able: ShipCapability = _able_at_its_mass(ship)
	assert_eq(PilotWire.native_capability(held), PilotWire.native_capability(able), "%s: what a holder plans with" % what)
	assert_eq(ship.flown_spec().mass, ship.mass, "%s: the mass it is flown by" % what)
	assert_eq(ship.flown_spec().inertia, ship.inertia, "%s: and the inertia" % what)


func test_ships_with_the_same_load_share_one_flown_spec() -> void:
	if _skipped():
		return
	var a: Combatant = _freighter("A", 2, START)
	var b: Combatant = _freighter("B", 2, START + Vector3(500.0, 0.0, 0.0))
	assert_same(a.ship.flown_spec(), b.ship.flown_spec())
	assert_ne(a.ship.flown_spec(), a.ship.spec)


# --- the paths that fly it -----------------------------------------------------------------------------------------------


func test_the_flight_batch_and_the_ships_own_model_brake_and_turn_a_loaded_hull_alike() -> void:
	if _skipped():
		return
	var brake := FlightCommand.new()
	brake.brake = true
	var ships: Array[Ship] = []
	for i: int in 2:
		var c: Combatant = _freighter("PATH %d" % i, 0, START + Vector3(1000.0 * i, 0.0, 0.0), null, Vector3(3.0, -2.0, -1.0))
		c.ship.batched = i == 0
		await _ticks(2)
		ships.append(c.ship)
		c.cargo_pods.set_count(3)
	for ship: Ship in ships:
		ship.linear_velocity = Vector3(1.0, -0.8, -1.0)
		ship.angular_velocity = Vector3(0.02, 0.05, 0.0)
	for tick: int in 60:
		for ship: Ship in ships:
			ship.set_flight_command(brake)
		await _ticks(1)
	assert_eq(ships[0].flight_path(), &"native")
	assert_eq(ships[1].flight_path(), &"gdscript")
	assert_lt(ships[0].linear_velocity.distance_to(ships[1].linear_velocity), 1e-4, "the same velocity after a second")
	assert_lt(ships[0].angular_velocity.distance_to(ships[1].angular_velocity), 1e-5, "and the same spin")
	# Unsaturated, the brake sheds `brake_gain_k` of the speed a second whatever the hull weighs.
	var left: float = pow(1.0 - ships[0].spec.brake_gain_k / 60.0, 60.0)
	assert_almost_eq(ships[0].linear_velocity.z, -left, 0.02, "the brake asks for the loaded hull's force")


func test_a_loaded_freighter_far_away_flies_in_the_tier_by_its_loaded_mass_and_by_a_load_changed_there() -> void:
	if _skipped():
		return
	tier.set_physics_process(false)
	var c: Combatant = _freighter("FAR", 3, Vector3(0.0, 0.0, -14000.0), ThrustBrain.new())
	await _ticks(6)
	var id: int = c.ship.get_instance_id()
	assert_true(tier.demote_body(id), "parked")
	var thrust: float = 0.4 * 4.0 * c.ship.spec.pod_main_thrust * 0.5
	for pods: int in [3, 0, 2]:
		c.cargo_pods.set_count(pods)
		await _ticks(6)
		var before: Vector3 = sim.core.tier_state(id)["velocity"]
		await _ticks(60)
		var gained: float = ((sim.core.tier_state(id)["velocity"] as Vector3) - before).length()
		assert_almost_eq(gained, thrust / (c.ship.spec.mass + pods * c.cargo_pods.pod_mass_kg), 0.1, "%d pods" % pods)
	assert_true(tier.promote_body(id), "back in play")
	assert_eq(c.ship.flown_spec().mass, c.ship.mass)


# --- the same with one thread and six ------------------------------------------------------------------------------------


func test_loaded_freighters_fly_the_same_with_one_thread_and_six() -> void:
	if _skipped():
		return
	var runs: Array[PackedInt64Array] = []
	for threads: int in [1, 6]:
		Settings.set_value(&"perf_threads", threads)
		await _rebuild()
		pool.prepare(BOKMAI, 4)
		for i: int in 4:
			var at := START + Vector3(900.0 * i, 0.0, 0.0)
			_freighter("T%d" % i, i, at, _ai_brain(at, 11 + i), Vector3(0.0, 0.0, -20.0))
		var digests := PackedInt64Array()
		for tick: int in 300:
			if tick == 120:
				for c: Combatant in pool.alive(BOKMAI):
					c.cargo_pods.set_count(3 - c.cargo_pods.count)
			await get_tree().physics_frame
			digests.append(int(sim.core.rows_digest()))
		runs.append(digests)
	assert_eq(SeededBattle.first_difference(runs[0], runs[1]), -1, "the same rows every tick")
