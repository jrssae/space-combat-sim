extends TestSteps
## Earthforce One in the real main scene, on her generated asset: unarmed, gate only, with 9,000 of hull.

const TYPE: StringName = &"ea_earthforce_one"
const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_at_speed(1.0)
	DebugConsole.flags.invulnerable = false


func _at_speed(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(_rate_backup * times)
	Engine.time_scale = _scale_backup * times
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(times))


func _spawn(type: StringName) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Test %s" % type, rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 6000.0), main.ship.global_basis)
		await wait_physics_frames(3)
	return cap


func test_unarmed_and_gate_only() -> void:
	var cap: CapitalShip = await _spawn(TYPE)
	if cap == null:
		return
	assert_eq(cap.hardpoints().get("weapons", []), [], "no guns")
	assert_false(cap.flight_spec.can_open_jump_point, "she needs a gate")
	assert_almost_eq(cap.damageable.hull.max_hp, 9000.0, 0.1)
