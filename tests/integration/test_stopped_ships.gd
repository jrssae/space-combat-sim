extends RaidCase
## What becomes of a ship raiders have stopped (`StoppedShips`): one call for help, lost when raiders stay with it too long, under
## way again once it is left alone. The rule missions read as they read a destroyed ship.

var services: GameServices = null
var rule: StoppedShips = null
var lost: Array[Node3D] = []


# A stopped ship of `type`, a raider `raider_m` from it, and the rule watching.
func _stopped(type: StringName, raider_m: float) -> RigidBody3D:
	_open(1)
	services = GameServices.new()
	services.world = tw.world
	services.ships = tw.pool
	services.ship = tw.player.ship
	CapitalFlight.attach(tw.world)
	rule = StoppedShips.new()
	rule.services = services
	rule.set_physics_process(false)
	add_child_autofree(rule)
	lost = []
	rule.ship_lost.connect(func(body: Node3D) -> void: lost.append(body))
	var at := Vector3(0.0, 0.0, -8000.0)
	var prey: RigidBody3D = _prey(type, at)
	var raider: Combatant = tw.fighter(RAIDER, "RAIDER 1", at + Vector3(raider_m, 0.0, 0.0), 1)
	raider.driver.brain = null
	_stop(prey)
	return prey


func _stop(prey: RigidBody3D) -> void:
	if prey is CapitalShip:
		for name: String in (prey as CapitalShip).damage.engines:
			(prey as CapitalShip).damage.hit_part("engine:" + name, 1.0e4)
	else:
		tw.pool.combatant_of(prey).parts.engine_hp = 0.0
		tw.pool.combatant_of(prey).parts._tell()


func _look(seconds: float) -> void:
	for i: int in roundi(seconds / StoppedShips.CHECK_S):
		rule.check(StoppedShips.CHECK_S)


func test_a_ship_held_by_raiders_is_lost_and_says_so_once() -> void:
	var prey: RigidBody3D = _stopped(&"saturn_3_freighter", 1000.0)
	_look(1.0)
	assert_string_contains(rule.last_line, "PREY", "it calls for help")
	assert_false(rule.is_lost(prey), "there is time to free it")
	rule.last_line = ""
	_look(float(rule.rules["lost_after_s"]) - 2.0)
	assert_eq(lost, [])
	_look(2.0)
	assert_eq(lost, [prey] as Array[Node3D])
	assert_true(rule.is_lost(prey))
	_look(60.0)
	assert_eq(lost.size(), 1, "counted once")
	assert_eq(rule.last_line, "", "and it calls once")
	assert_true((prey as Ship).adrift)


func test_a_ship_counted_lost_stays_stopped() -> void:
	for type: StringName in [&"saturn_3_freighter", &"ea_asimov"]:
		var prey: RigidBody3D = _stopped(type, 1000.0)
		_look(float(rule.rules["lost_after_s"]) + 1.0)
		assert_true(rule.is_lost(prey) and StoppedShips.is_given_up(prey))
		for raider: Combatant in tw.pool.alive(RAIDER):
			raider.damageable.kill()
		rule.last_line = ""
		_look(float(rule.rules["freed_after_s"]) + 10.0)
		assert_true(StoppedShips.cannot_move(prey), "%s: nobody frees it any more" % type)
		assert_eq(rule.last_line, "", "and it says nothing of engines")
		_close()


func test_in_free_flight_the_lost_leave_once_he_is_far_from_them() -> void:
	var first: RigidBody3D = _stopped(&"saturn_3_freighter", 1000.0)
	services.encounter_director = autofree(EncounterDirector.new())
	services.audio = autofree(AudioDirector.new())
	_look(61.0)
	assert_true(rule.is_lost(first))
	services.ship.global_position = first.global_position + Vector3(0.0, 0.0, 15000.0)
	_look(1.0)
	assert_not_null(tw.pool.combatant_of(first).driver, "it lies there as long as he is near")
	services.ship.global_position = first.global_position + Vector3(0.0, 0.0, 21000.0)
	_look(1.0)
	assert_null(tw.pool.combatant_of(first), "back in its pool")


func test_a_ship_left_alone_gets_under_way_again() -> void:
	for type: StringName in [&"saturn_3_freighter", &"ea_asimov"]:
		var prey: RigidBody3D = _stopped(type, 9000.0)
		assert_true(StoppedShips.cannot_move(prey), "%s is stopped" % type)
		_look(float(rule.rules["freed_after_s"]) - 1.0)
		assert_true(StoppedShips.cannot_move(prey))
		_look(1.0)
		assert_false(StoppedShips.cannot_move(prey), "%s is under way" % type)
		assert_false(rule.is_lost(prey))
		if prey is CapitalShip:
			assert_eq((prey as CapitalShip).damage.engine_share(), 1.0)
			assert_almost_eq((prey as CapitalShip).damage.engines.values()[0].fraction() as float, float(rule.rules["engines_back"]), 0.001)
		_close()


func test_the_call_says_only_what_is_true_of_the_ship() -> void:
	for type: StringName in [&"saturn_3_freighter", &"ea_asimov"]:
		var prey: RigidBody3D = _stopped(type, 9000.0)
		_look(1.0)
		assert_string_contains(rule.last_line, "engines", "%s: its engines are out" % type)
		_look(float(rule.rules["freed_after_s"]))
		assert_false(StoppedShips.cannot_move(prey))
		assert_has((rule.rules["under_way_lines"] as Array).map(func(line: String) -> String: return line.format({"NAME": "PREY"})),
				rule.last_line, "%s: under way again, it says so" % type)
		_close()
	_stopped(&"saturn_3_freighter", 9000.0)
	var wreck: CapitalShip = _prey(&"ea_asimov", Vector3(3000.0, 0.0, -8000.0)) as CapitalShip
	wreck.damage.is_disabled = true
	assert_true(wreck.is_hulk() and wreck.damage.engine_share() > 0.0, "a wreck with its engines whole")
	_look(1.0)
	assert_false(rule.last_line.contains("engines"), "it claims no lost engine: %s" % rule.last_line)
	_close()


func test_a_ship_is_new_after_the_pool() -> void:
	var prey: RigidBody3D = _stopped(&"saturn_3_freighter", 1000.0)
	_look(90.0)
	assert_true(rule.is_lost(prey))
	tw.pool.release(tw.pool.combatant_of(prey))
	var again: Combatant = tw.pool.acquire("NEXT", tw.world.to_universe(Vector3(0.0, 0.0, -8000.0)), Basis.IDENTITY, Vector3.ZERO, null, &"saturn_3_freighter")
	assert_eq(again.ship, prey)
	assert_false(rule.is_lost(prey))
	assert_false(again.ship.adrift)
	_stop(prey)
	_look(1.0)
	assert_string_contains(rule.last_line, "NEXT")
	assert_eq(rule._book.speaker(rule.queue._waiting.back().line.speaker).name, "NEXT", "and it speaks as the ship it is now")


func test_a_capital_that_is_gone_is_forgotten(freed: bool = use_parameters([false, true])) -> void:
	var prey: RigidBody3D = _stopped(&"ea_asimov", 1000.0)
	_look(1.0)
	assert_eq(rule._entries.size(), 1)
	var speakers: int = rule._book.speaker_ids().size()
	if freed:
		tw.capitals.erase(prey)
		prey.queue_free()
		await _seconds(0.1)
	else:
		(prey as CapitalShip).damageable.kill()
	_look(1.0)
	assert_eq(rule._entries.size(), 0)
	assert_eq(rule._book.speaker_ids().size(), speakers - 1, "and nobody speaks for it any more")


func test_the_pilot_reads_that_it_is_disabled() -> void:
	var prey: RigidBody3D = _stopped(&"saturn_3_freighter", 1000.0)
	var info: TargetInfo = (prey.get_node(^"Targetable") as Targetable).to_target_info()
	assert_true(info.disabled)
	var input := HudInput.new()
	input.target = TargetingSystem.compute_readout(info, Vector3.ZERO, Vector3.ZERO)
	var frame: HudFrame = HudLayout.compute(input)
	assert_string_contains(frame.target_iff, "DISABLED")
	(tw.pool.combatant_of(prey)).parts.restore()
	assert_false((prey.get_node(^"Targetable") as Targetable).to_target_info().disabled)


# --- its crew -----------------------------------------------------------------------------------------------------------

const FIELD_SEED: int = 5
const ROCK_AHEAD_M: float = 1300.0


# Rocks for 3 km ahead of `at`, one of them dead ahead.
func _rocks_ahead(at: Vector3) -> Array[Dictionary]:
	var rng := RandomNumberGenerator.new()
	rng.seed = FIELD_SEED
	var out: Array[Dictionary] = [GeneratedRocks.round_rock(Vector3(5.0, 0.0, -ROCK_AHEAD_M), 90.0)]
	while out.size() < 40:
		var place := Vector3(rng.randf_range(-900.0, 900.0), rng.randf_range(-900.0, 900.0), rng.randf_range(-3200.0, -600.0))
		if out.all(func(r: Dictionary) -> bool: return (r["offset"] as Vector3).distance_to(place) > 400.0):
			out.append(GeneratedRocks.mixed_rock(place, rng.randf_range(30.0, 90.0), out.size()))
	var field := AsteroidBelt.new()
	tw.world.add_child(field)
	field.position = at
	field.build_rocks(out, tw.world.get_world_3d().space, tw.world)
	return out


func test_a_stopped_freighter_among_rocks_comes_to_rest_unharmed() -> void:
	if GeneratedRocks.missing(self):
		return
	var at := Vector3(0.0, 0.0, -8000.0)
	_open(0)
	var prey := _prey(&"saturn_3_freighter", at) as Ship
	var rocks: Array[Dictionary] = _rocks_ahead(at)
	await _seconds(0.5)
	_stop(prey)
	_fast()
	var hull: float = _hull(prey).hp
	var room: Array[float] = [INF]
	var took_s: float = await _until(func() -> bool:
		for rock: Dictionary in rocks:
			room[0] = minf(room[0], prey.global_position.distance_to(at + (rock["offset"] as Vector3)) - float(rock["radius"]))
		return _hull(prey).destroyed or prey.linear_velocity.length() < 1.0, 120.0)
	gut.p("a stopped Saturn 3 lies still after %.0f s, %.0f m on, %.0f m off the nearest rock" % [took_s, prey.global_position.distance_to(at), room[0]])
	assert_gt(took_s, 20.0, "it has only its thrusters")
	assert_lt(prey.linear_velocity.length(), 1.0, "it comes to rest")
	assert_eq(_hull(prey).hp, hull, "unharmed")
	assert_gt(room[0], 10.0, "clear of every rock")
	assert_gt(at.z - prey.global_position.z, ROCK_AHEAD_M, "it had to pass the one ahead")
	assert_true(prey.adrift, "and its engines are still out")
