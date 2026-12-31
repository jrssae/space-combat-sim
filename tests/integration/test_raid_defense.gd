extends EncountersCase
## Babylon 5's Starfuries chase raiders that run only so far from the station, the gate, and the traffic's run between them
## (`RaidDefense`), then go back: a wing to its place off the station, a patrol to its route.

const POOLS: String = "res://tests/fixtures/encounters/capital.json"
const SHIPPED: String = "res://data/encounters/free_flight.json"

var station: Station
var gate: Jumpgate
var defense: RaidDefense


func _start() -> void:
	main = await _make_main(true, POOLS)
	_director().on = false
	main.services.ensure_pool(ShipPool.DEFAULT_TYPE, 8)
	main.services.ensure_pool(&"starfury_ally", 8)
	DebugConsole.flags.invulnerable = true
	station = main.services.traffic.station()
	gate = main.services.gates.gate()
	defense = _director().events.get_node(RaidDefense.NODE_NAME) as RaidDefense
	defense.chase_m = EncounterPools.parse(SHIPPED)["defenders_chase_m"]


# A place `off_m` straight out from the run: beside the station, beside the middle of the run, or behind the gate.
func _out(where: String, off_m: float) -> Vector3:
	var along: Vector3 = (gate.global_position - station.global_position).normalized()
	var side: Vector3 = along.cross(Vector3.UP).normalized()
	match where:
		"station":
			return station.global_position - along * off_m
		"run":
			return station.global_position.lerp(gate.global_position, 0.5) + side * off_m
	return gate.global_position + along * off_m


# A Starfury of Babylon 5's wing BETA, or of `wing`, at `at`.
func _beta(at: Vector3, wing: String = "BETA") -> Combatant:
	var wings: WingDirector = main.services.wings
	var place: Dictionary = wings.next_flight_place(wing, 1 if wing == "BETA" else 2, station.home_id)
	var callsign: String = wings.place_callsign(place)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": LaunchDirector.WING_PROFILE}, main.world.to_universe(at), 3)
	var c: Combatant = main.ships.acquire(callsign, main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), made["brain"], &"starfury_ally")
	assert_not_null(wings.take_place(place, c))
	return c


func _patrol(at: Vector3, route_to: Vector3) -> Combatant:
	var made: Dictionary = BrainFactory.from_behaviour(EncounterPlacer.ALLY_AI.duplicate(), main.world.to_universe(at), 4)
	var c: Combatant = main.ships.acquire("GAMMA 1", main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), made["brain"], &"starfury_ally")
	var route := Route.new()
	route.name = "PATROL"
	route.pace = Route.PACE_NONE
	route.yield_to_attack = true
	route.cruise_mps = 150.0
	route.add(main.world.to_universe(route_to))
	var path: BehaviourFollowPath = BehaviourFollowPath.attach(made["brain"], route)
	_director().ships.own.append({"combatant": c, "brain": made["brain"], "path": path, "index": -9, "kind": &"patrol"})
	return c


# A raid of one that runs, at `at`, away from the run.
func _runner(at: Vector3) -> Combatant:
	var made: Dictionary = BrainFactory.from_behaviour(EncounterPlacer.RAIDER_AI.duplicate(), main.world.to_universe(at), 5)
	var c: Combatant = main.ships.acquire("RAIDER 1", main.world.to_universe(at), Basis.IDENTITY, main.world.rest_velocity(), made["brain"], ShipPool.DEFAULT_TYPE)
	c.damageable.invulnerable = true
	var e: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + 700, &"raid")
	_director().ships.own.append({"combatant": c, "brain": made["brain"], "path": null, "index": e.index, "kind": &"raid"})
	_director().fear.rout(e)
	return c


# He looks on from beside `at`: ships far from him have no bodies to move about.
func _watch(at: Vector3) -> void:
	main.ship.reset_to(Transform3D(Basis.IDENTITY, at + Vector3(0.0, 2500.0, 0.0)))
	await wait_physics_frames(2)


func _pilot(c: Combatant) -> AiPilot:
	return (c.driver as AiPilotDriver).brain as AiPilot


func _off_m(c: Combatant) -> float:
	return RaidDefense.off_run_m(TierDirector.flying_position(c.ship), station.global_position, gate.global_position)


func _hunts(c: Combatant, prey: Combatant) -> bool:
	return c.ship.targeting.selected_id() == prey.targetable.get_instance_id()


func test_the_shipped_limit_is_twenty_kilometers() -> void:
	assert_eq(float(EncounterPools.parse(SHIPPED)["defenders_chase_m"]), 20000.0)
	assert_eq(float(EncounterPools.parse(POOLS)["defenders_chase_m"]), 0.0, "a file without it sets no limit")


func test_how_far_off_is_measured_from_the_station_the_run_and_the_gate() -> void:
	var gate_at := Vector3(0.0, 0.0, -50000.0)
	assert_almost_eq(RaidDefense.off_run_m(Vector3(0.0, 0.0, 9000.0), Vector3.ZERO, gate_at), 9000.0, 1.0, "behind the station")
	assert_almost_eq(RaidDefense.off_run_m(Vector3(0.0, 8000.0, -25000.0), Vector3.ZERO, gate_at), 8000.0, 1.0, "beside the run")
	assert_almost_eq(RaidDefense.off_run_m(Vector3(0.0, 0.0, -57000.0), Vector3.ZERO, gate_at), 7000.0, 1.0, "behind the gate")
	assert_almost_eq(RaidDefense.off_run_m(Vector3(0.0, 0.0, -5000.0), Vector3.ZERO, Vector3.ZERO), 5000.0, 1.0, "no gate")


func test_they_chase_inside_and_turn_back_outside_each_of_the_three() -> void:
	for where: String in ["station", "run", "gate"]:
		await _start()
		await _watch(_out(where, 18000.0))
		var fighter: Combatant = _beta(_out(where, 15000.0))
		var raider: Combatant = _runner(_out(where, 16500.0))
		await _fly(4.0)
		assert_true(_hunts(fighter, raider), "%s: chases it" % where)
		assert_null(_pilot(fighter).context.guard_post, "%s: with no post to hold it" % where)
		fighter.ship.reset_to(Transform3D(Basis.IDENTITY, _out(where, 20500.0)))
		raider.ship.reset_to(Transform3D(Basis.IDENTITY, _out(where, 22000.0)))
		await _fly(3.0)
		assert_eq(defense.turned_back(), 1, "%s: breaks off" % where)
		assert_false(_hunts(fighter, raider), "%s: and leaves it alone" % where)
		# Inside again, with the raider still in sight, it does not turn round.
		await _fly(20.0, func() -> bool: return _off_m(fighter) < 19800.0)
		assert_lt(_off_m(fighter), 20000.0, "%s: on its way back" % where)
		await _fly(3.0)
		assert_false(_hunts(fighter, raider), "%s: it goes on home" % where)
		assert_eq(defense.turned_back(), 1)
		main.free()


func test_home_again_a_fighter_is_free() -> void:
	await _start()
	await _watch(_out("station", 20500.0))
	var fighter: Combatant = _beta(_out("station", 20500.0))
	_runner(_out("station", 22000.0))
	await _fly(3.0)
	assert_eq(defense.turned_back(), 1)
	var post: UniversePos = _pilot(fighter).context.guard_post
	var place: Vector3 = main.world.universe_to_local(post)
	assert_gt(place.distance_to(station.global_position), station.clear_reach(place - station.global_position) + 2000.0, "its place is clear of the hull")
	fighter.ship.reset_to(Transform3D(Basis.IDENTITY, place + (_out("station", 9000.0) - place).normalized() * 3000.0))
	await wait_physics_frames(2)
	await _watch(place)
	await _fly(60.0, func() -> bool: return defense.turned_back() == 0)
	assert_eq(defense.turned_back(), 0, "flew there")
	assert_lt(TierDirector.flying_position(fighter.ship).distance_to(main.world.universe_to_local(post)), RaidDefense.HOME_M + 200.0)
	assert_null(_pilot(fighter).context.guard_post, "and waits for the next raid as before")


func test_one_that_is_hit_out_there_fights_back() -> void:
	await _start()
	await _watch(_out("run", 21000.0))
	var fighter: Combatant = _beta(_out("run", 20500.0))
	var raider: Combatant = _runner(_out("run", 22000.0))
	await _fly(3.0)
	assert_eq(defense.turned_back(), 1)
	raider.ship.reset_to(Transform3D(Basis.IDENTITY, _out("run", 22000.0)))
	(fighter.driver as AiPilotDriver)._note_hit(HitInfo.CAUSE_BOLT, raider.ship.get_instance_id())
	await _fly(10.0, func() -> bool: return _hunts(fighter, raider))
	assert_eq(defense.turned_back(), 0)
	assert_true(_hunts(fighter, raider), "it dodges, then turns on whoever shoots")
	await _fly(RaidDefense.DEFEND_S + 2.0)
	assert_eq(defense.turned_back(), 1, "and goes home once that is over")


func test_a_patrol_goes_back_to_its_route() -> void:
	await _start()
	await _watch(_out("run", 21000.0))
	var fighter: Combatant = _patrol(_out("run", 20500.0), _out("run", 5000.0))
	var raider: Combatant = _runner(_out("run", 22000.0))
	await _fly(4.0)
	assert_eq(defense.turned_back(), 1)
	assert_false(_hunts(fighter, raider))
	assert_eq(str(_pilot(fighter).describe().get("behaviour", "")), "follow_path")
	await _fly(20.0, func() -> bool: return _off_m(fighter) < 19500.0)
	assert_lt(_off_m(fighter), 19500.0, "it flies its route")
	assert_eq(defense.turned_back(), 1, "and does not turn round as it crosses the line")


func test_raiders_that_do_not_run_and_a_file_without_a_limit() -> void:
	await _start()
	await _watch(_out("run", 21000.0))
	var fighter: Combatant = _beta(_out("run", 24000.0))
	var made: Dictionary = BrainFactory.from_behaviour(EncounterPlacer.RAIDER_AI.duplicate(), main.world.to_universe(_out("run", 25500.0)), 5)
	var fighting: Combatant = main.ships.acquire("RAIDER 9", main.world.to_universe(_out("run", 25500.0)), Basis.IDENTITY, main.world.rest_velocity(), made["brain"],
			ShipPool.DEFAULT_TYPE)
	fighting.damageable.invulnerable = true
	var far: Combatant = _runner(_out("run", -30000.0))
	await _fly(4.0)
	assert_true(_hunts(fighter, fighting), "one that fights is fought anywhere")
	assert_eq(defense.turned_back(), 0)
	main.ships.release(fighting)
	defense.chase_m = 0.0
	far.ship.reset_to(Transform3D(Basis.IDENTITY, _out("run", 25500.0)))
	await _fly(4.0)
	assert_eq(defense.turned_back(), 0, "no limit, nobody turns back")


func test_the_players_own_wing_is_his() -> void:
	await _start()
	var his: Wing = main.services.wings.player_wing()
	if his == null:
		his = main.services.wings.create_wing("ALPHA", main.combatant)
	await _watch(_out("run", 21000.0))
	_beta(_out("run", 20500.0), his.name)
	_runner(_out("run", 22000.0))
	await _fly(3.0)
	assert_eq(defense.turned_back(), 0, "a flight of %s chases as far as he likes" % his.name)


func test_one_under_orders_or_docking_is_left_alone() -> void:
	await _start()
	await _watch(_out("run", 21000.0))
	var fighter: Combatant = _beta(_out("run", 20500.0))
	_runner(_out("run", 22000.0))
	main.services.wings.flights_of("BETA")[0].order = AiContext.Order.FORM_ON_ME
	await _fly(3.0)
	assert_eq(defense.turned_back(), 0, "one under orders keeps them")
	main.services.wings.flights_of("BETA")[0].order = AiContext.Order.ENGAGE_AT_WILL
	(_pilot(fighter)).context.carrier_wing = true
	await _fly(2.0)
	assert_eq(defense.turned_back(), 0, "as does one the docking flies")


func test_outside_free_flight_there_is_no_such_rule() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = "res://data/scenarios/combat_sandbox.json"
	add_child_autofree(main)
	await wait_physics_frames(2)
	assert_null(FreeFlightEvents.of(main.services), "its owner is the encounters' alone")


func test_asking_who_runs_makes_no_node_for_carriers() -> void:
	await _start()
	var jumps: Node = main.world.get_node_or_null(NodePath(CarrierJumps.NODE_NAME))
	if jumps != null:
		main.world.remove_child(jumps)
		autofree(jumps)
	assert_true(_director().fear.running_ids().is_empty(), "nobody runs")
	assert_null(main.world.get_node_or_null(NodePath(CarrierJumps.NODE_NAME)), "and the World has no more children than before")
