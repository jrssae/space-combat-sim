extends TestSteps
## The fighters told to follow their carrier into its jump point pass through its hull on their way. Called off, left behind by a
## point that shut, or back in their pool they meet it again, and a dock's own hold on one stays as it was.

var main: Main = null
var cap: CapitalShip = null
var crew: Array[Combatant] = []
var leave: CarrierLeave = null
var point: JumpVortex = null


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	DebugConsole.flags.invulnerable = true
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	main.ally_pool_size = 2
	add_child_autofree(main)
	await _ticks(2)
	var rest: Vector3 = main.world.rest_velocity()
	cap = CapitalShip.create(&"ea_hyperion", Factions.EARTH_ALLIANCE, "LEAVING", rest)
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position + Vector3(0.0, 4000.0, 0.0)), Basis.IDENTITY)
	cap.set_course(Vector3.ZERO, rest)
	crew = []
	crew.assign(main.ships.alive(ShipPool.ALLY_TYPE))
	assert_eq(crew.size(), 2)
	leave = CarrierLeave.new(cap, func() -> Array[Combatant]: return crew)
	await _ticks(2)
	point = CapitalBrains.attach(main.world)._jump_pool().open_with(Transform3D(cap.global_basis.rotated(cap.global_basis.y, PI),
			cap.global_position - cap.global_basis.z * 1500.0), VortexFit.for_ship(100.0), JumpVortex.Direction.DEPARTURE)


func after_each() -> void:
	DebugConsole.flags.invulnerable = false


# How many of the crew pass through the ship now.
func _passing() -> int:
	return crew.filter(func(c: Combatant) -> bool: return c.ship.get_collision_exceptions().has(cap)).size()


func _told(crosses_in_s: float) -> void:
	leave.follow_point(point, CarrierJumps.attach(main.world), crosses_in_s)
	assert_eq(_passing(), 2, "told to follow, they pass through the ship")
	leave.stage = CarrierLeave.Stage.GOING


func test_called_off_they_meet_the_ship_again() -> void:
	_told(30.0)
	leave.cancel()
	assert_eq(_passing(), 0)


func test_a_docks_own_hold_outlasts_the_call_off() -> void:
	crew[0].ship.add_collision_exception_with(cap)
	_told(30.0)
	leave.cancel()
	assert_eq(_passing(), 1, "the one in the dock's hands")
	crew[0].ship.remove_collision_exception_with(cap)
	assert_eq(_passing(), 0)


func test_left_behind_by_a_point_that_shut_they_meet_the_ship_again() -> void:
	_told(12.0)
	point.collapse(&"lost")  # before their turn comes
	for i: int in 1200:
		if _passing() == 0:
			break
		await get_tree().physics_frame
	assert_eq(_passing(), 0)


func test_back_in_the_pool_a_craft_is_solid_to_everyone() -> void:
	_told(30.0)
	crew[0].ship.add_collision_exception_with(crew[1].ship)
	main.ships.release(crew[0])
	assert_eq(crew[0].ship.get_collision_exceptions().size(), 0)
