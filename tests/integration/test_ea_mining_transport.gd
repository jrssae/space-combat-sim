extends TestSteps
## The mining transport in the real main scene, on its generated asset: it spawns under a civilian name, unarmed and without a jump
## engine, closed; ordered open it takes about 40 s to stand 84 m longer with its gears turning and its hold lit, holds still, and takes
## no craft on its collars; ordered shut it goes dark, still and closed, and flies on its mains again.

const TYPE: StringName = &"ea_mining_transport"
const GEARS: Array[StringName] = [&"gear_sun", &"gear_ring", &"gear_1", &"gear_2", &"gear_3"]
const OPEN_M: float = 83.9
const MOVE_S: float = 40.0
const SPEED_UP: float = 8.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	_at_speed(1.0)


func _at_speed(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(_rate_backup * times)
	Engine.time_scale = _scale_backup * times
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(times))


func _wait_s(seconds: float) -> void:
	_at_speed(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
	_at_speed(1.0)


func _spawn() -> CapitalShip:
	var spawned: ConsoleResult = DebugConsole.registry.execute_tokens(["capital", "spawn", String(TYPE), "4000"])
	assert_true(spawned.ok, spawned.error)
	var flight: CapitalFlight = CapitalFlight.of(main.world)
	if flight == null or flight.ships().is_empty():
		fail_test("the mining transport is generated (scripts/gen_assets.sh)")
		return null
	await wait_physics_frames(3)
	return flight.ships()[0]


func _part(cap: CapitalShip, part: StringName) -> CapitalRotor:
	for rotor: CapitalRotor in cap.rotors:
		if rotor.piece_name == String(part):
			return rotor
	return null


func test_it_spawns_named_unarmed_and_closed() -> void:
	var cap: CapitalShip = await _spawn()
	if cap == null:
		return
	assert_eq(ShipNames.pool_of(TYPE), &"earth_civilian")
	assert_false(cap.targetable.display_name.begins_with("EAS "), "no warship: %s" % cap.targetable.display_name)
	assert_eq(cap.spec.hull_max, 9000.0)
	assert_false(cap.can_open_jump_point(), "it travels by the gates")
	assert_eq(CapitalPropulsion.main_count(cap.layout), 4)
	assert_eq(cap.poses.parts.size(), 2, "the bow and the pins slide")
	assert_eq(cap.rotors.size(), 2 + GEARS.size())
	assert_true(cap.poses.is_shut())
	assert_false(cap.stands_open())


func test_it_opens_works_and_closes() -> void:
	var cap: CapitalShip = await _spawn()
	if cap == null:
		return
	var gear: CapitalRotor = _part(cap, &"gear_1")
	var bow: CapitalPosedPart = _part(cap, &"bow") as CapitalPosedPart
	assert_not_null(gear)
	assert_not_null(bow)
	if gear == null or bow == null:
		return
	var rest: float = gear.angle
	await _wait_s(2.0)
	assert_eq(gear.angle, rest, "nothing turns in a closed hold")
	assert_true(DebugConsole.registry.execute_tokens(["capital", "parts", "open"]).ok)
	await _wait_s(0.5 * MOVE_S)
	assert_true(cap.stands_open())
	assert_between(bow.angle, -0.6 * OPEN_M, -0.35 * OPEN_M, "about half way in 20 s")
	var dock: ShipDock = ShipDock.of(cap)
	assert_not_null(dock, "it has docking collars")
	if dock != null:
		assert_string_contains(dock.closed_reason(), "stands open")
	await _wait_s(0.5 * MOVE_S + 3.0)
	assert_almost_eq(bow.angle, -OPEN_M, 0.01)
	var turned: float = gear.angle
	await _wait_s(5.0)
	assert_almost_eq(absf(angle_difference(turned, gear.angle)), 0.5, 0.05, "the gears turn, slowly")
	cap.set_course(Vector3.FORWARD, main.world.rest_velocity() + Vector3(0.0, 0.0, -50.0))
	await _wait_s(5.0)
	assert_lt((cap.linear_velocity - main.world.rest_velocity()).length(), 1.0, "it does not fly while it stands open")
	assert_true(DebugConsole.registry.execute_tokens(["capital", "parts", "close"]).ok)
	await _wait_s(MOVE_S + 3.0)
	assert_false(cap.stands_open())
	assert_almost_eq(bow.angle, 0.0, 0.01)
	if dock != null:
		assert_false(dock.closed_reason().contains("stands open"))
	turned = gear.angle
	cap.set_course(Vector3.FORWARD, main.world.rest_velocity() + Vector3(0.0, 0.0, -10.0))
	await _wait_s(20.0)
	assert_almost_eq(gear.angle, turned, 1e-4, "and the gears stand")
	assert_gt((cap.linear_velocity - main.world.rest_velocity()).length(), 6.0, "closed, it flies")
