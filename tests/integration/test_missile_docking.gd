extends TestSteps
## A fighter that docks has all its missiles again, the player's and a brain's alike: at Babylon 5, in a liner's berth, on a carrier's
## pad and through a carrier's bay. Being near is not enough. The racks themselves: `test_missile_racks`; big ships, which get
## nothing: `test_launch_tubes`.

const TYPE: StringName = &"ea_thunderbolt"
const ROUNDS: int = 6
const SPEED_UP: float = 8.0

var main: Main


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false


func after_each() -> void:
	_speed(false)
	DebugConsole.flags.invulnerable = false


func _speed(up: bool) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP) if up else 60
	Engine.time_scale = SPEED_UP if up else 1.0
	Engine.max_physics_steps_per_frame = 8


func _fly(seconds: float, done: Callable = Callable()) -> bool:
	_speed(true)
	var until: int = SimClock.ticks + roundi(seconds * 60.0)
	while SimClock.ticks < until and not (done.is_valid() and bool(done.call())):
		await get_tree().physics_frame
	_speed(false)
	return done.is_valid() and bool(done.call())


func _main(scenario: String, hull: StringName) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = scenario
	main.scenario_seed = 5
	main.raider_pool_size = 0
	main.waves_auto_start = false
	main.player_ship = hull
	add_child_autofree(main)
	await _ticks(3)
	DebugConsole.flags.invulnerable = true


# A Thunderbolt with a pilot at `at` (World), at rest there; `behaviour` its brain's.
func _thunderbolt(label: String, at: Vector3, behaviour: Dictionary) -> Combatant:
	main.ships.prepare(TYPE, main.ships.pool_size(TYPE) + 1)
	var place: UniversePos = main.world.to_universe(at)
	var made: Dictionary = BrainFactory.from_behaviour(behaviour, place, hash(label))
	assert_true(bool(made["ok"]), str(made.get("error", "")))
	return main.ships.acquire(label, place, main.ship.global_basis, main.ship.linear_velocity, made["brain"] as PilotBrain, TYPE)


# `ships` fire all they have, straight ahead.
func _spend(ships: Array[Combatant]) -> void:
	for c: Combatant in ships:
		CapitalGuns.of(main.world).native().set_rack_by_itself(c.ship.get_instance_id(), false)
	await _fly(30.0, func() -> bool:
		var left: int = 0
		for c: Combatant in ships:
			left += c.missiles.left
			if c.missiles.left > 0:
				c.missiles._racks.pull(c.ship.get_instance_id(), null)
		return left == 0)
	assert_eq(_left(ships), _each(ships, 0), "all fired")


func _left(ships: Array[Combatant]) -> Array:
	return ships.map(func(c: Combatant) -> Vector2i: return Vector2i(c.missiles.left, roundi(_in_the_core(c))))


# What the native rows say `c` has left.
func _in_the_core(c: Combatant) -> float:
	return (CapitalGuns.of(main.world).native().rack_state(c.ship.get_instance_id()) as PackedFloat64Array)[0]


func _each(ships: Array[Combatant], n: int) -> Array:
	return ships.map(func(_c: Combatant) -> Vector2i: return Vector2i(n, n))


func test_babylon_5_reloads_the_player_and_a_wingman() -> void:
	await _main("res://data/scenarios/station_dock.json", TYPE)
	if main.far_props.station == null:
		pending("the babylon5_station_ref asset is not generated")
		return
	var wingman: Combatant = _thunderbolt("BRAVO 1", main.ship.global_position + main.ship.global_basis.x * 150.0,
			{"type": "ai", "profile": "ally_starfury"})
	wingman.home = main.combatant.home
	var ships: Array[Combatant] = [main.combatant, wingman]
	await _spend(ships)
	assert_eq(main.docking.start_wingman(wingman), "")
	assert_eq(main.docking.start_player(), "")
	assert_true(await _fly(200.0, func() -> bool: return main.docking.player_visit().state == DockVisit.State.LANE), "on the lane")
	assert_eq(_left(ships), _each(ships, 0), "none for being near")
	var home: Array[bool] = [false]
	main.docking.player_docked.connect(func() -> void: home[0] = true)
	assert_true(await _fly(400.0, func() -> bool: return home[0] and not main.controls_locked()), "the player is in and out again")
	assert_true(await _fly(400.0, func() -> bool: return main.docking.visit_of(wingman.display_name) == null), "and so is the wingman")
	assert_eq(_left(ships), _each(ships, ROUNDS))


func test_a_liners_berth_reloads_a_visitor_once_it_rests_there() -> void:
	await _main("res://data/scenarios/liner_dock.json", ShipCatalog.PLAYER_TYPE)
	var liner := main.scenario_capitals[0] as CapitalShip
	liner.hangar.auto = false
	var why: Array[String] = []
	var visitor: Combatant = main.ship_docks.send_craft(liner.dock, TYPE, -1, why)
	assert_not_null(visitor, "a Thunderbolt is sent in: %s" % [why])
	if visitor == null:
		return
	var ships: Array[Combatant] = [visitor]
	await _spend(ships)
	var early: Array[int] = [0]
	assert_true(await _fly(300.0, func() -> bool:
		early[0] += visitor.missiles.left if liner.dock.dockings == 0 else 0
		return liner.dock.docked_count() == 1), "it rests in the bay: %s" % [liner.dock.describe_visits()])
	assert_eq(early[0], 0, "none before it is docked")
	assert_eq(_left(ships), _each(ships, ROUNDS))


func test_a_carriers_pad_reloads_the_fighter_on_it() -> void:
	await _main(ScenarioLoader.FREE_FLIGHT_PATH, ShipCatalog.PLAYER_TYPE)
	var carrier: CapitalShip = CapitalShip.create(&"raider_strike_carrier", Factions.EARTH_ALLIANCE, "Carrier", main.world.rest_velocity())
	main.world.spawn(carrier, main.world.to_universe(main.ship.global_position + Vector3.UP * 5000.0), Basis.IDENTITY)
	await _ticks(3)
	var fighter: Combatant = _thunderbolt("BRAVO 1", carrier.global_position + Vector3.UP * 1500.0, {"type": "idle", "hold": false})
	var ships: Array[Combatant] = [fighter]
	await _spend(ships)
	assert_true(carrier.pads.dock_now(fighter.ship))
	assert_eq(carrier.pads.launch_all(), 1)
	assert_true(await _fly(60.0, func() -> bool: return carrier.pads.docked_count() == 0 and carrier.pads.busy_count() == 0), "out again")
	assert_eq(_left(ships), _each(ships, ROUNDS))


## Its own fighters, sent out, emptied, called home and sent out again.
func test_a_carriers_own_fighters_go_out_again_with_all_of_them() -> void:
	await _main(ScenarioLoader.FREE_FLIGHT_PATH, &"ea_hyperion")
	var hangar: CapitalHangar = (main.ship as FlownCapital).capital.hangar
	hangar.auto = false
	for lanes: Array in [hangar.cradles.crafts, hangar.cradles.launching, hangar.cradles.recovering]:
		for i: int in lanes.size():  # no hull brings Thunderbolts yet: here they use the Starfuries' bays
			var types: PackedStringArray = lanes[i]
			if types.has("starfury_ally"):
				types.append(String(TYPE))
			lanes[i] = types
	hangar.stock = {TYPE: 2}
	hangar.prepare_pool()
	for again: bool in [false, true]:
		assert_eq(hangar.launch(TYPE, 2), 2)
		assert_true(await _fly(120.0, func() -> bool: return hangar.out_count() == 2 and not hangar.is_launching()), "both out")
		var ships: Array[Combatant] = []
		for entry: Dictionary in hangar.craft_out():
			ships.append(entry["combatant"] as Combatant)
		assert_eq(_left(ships), _each(ships, ROUNDS))
		if again:
			return
		await _spend(ships)
		hangar.recall_all()
		assert_true(await _fly(200.0, func() -> bool: return hangar.recoveries == 2), "both home")
