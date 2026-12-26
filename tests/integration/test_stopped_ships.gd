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


func test_a_ship_is_new_after_the_pool() -> void:
	var prey: RigidBody3D = _stopped(&"saturn_3_freighter", 1000.0)
	_look(90.0)
	assert_true(rule.is_lost(prey))
	tw.pool.release(tw.pool.combatant_of(prey))
	var again: Combatant = tw.pool.acquire("NEXT", tw.world.to_universe(Vector3(0.0, 0.0, -8000.0)), Basis.IDENTITY, Vector3.ZERO, null, &"saturn_3_freighter")
	assert_eq(again.ship, prey)
	assert_false(rule.is_lost(prey))
	assert_false(again.ship.adrift)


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
