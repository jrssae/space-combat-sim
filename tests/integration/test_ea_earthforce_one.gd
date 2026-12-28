extends TestSteps
## Earthforce One in the real main scene, on her generated asset: unarmed, gate only, with 9,000 of hull; and her
## death, whose fire eats through each section before it lets go: her columns first, her saucer last, and no hole before its time.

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


# Kills `cap` as the console does and hands back its break-up, just started.
func _kill(cap: CapitalShip) -> CapitalBreakup:
	cap.damageable.kill(HitInfo.CAUSE_CONSOLE)
	await wait_physics_frames(2)
	var wrecks: CapitalWrecks = CapitalWrecks.of(main.world)
	assert_not_null(wrecks, "the death is a break-up")
	return wrecks.playing()[-1] if wrecks != null and not wrecks.playing().is_empty() else null


func test_unarmed_and_gate_only() -> void:
	var cap: CapitalShip = await _spawn(TYPE)
	if cap == null:
		return
	assert_eq(cap.hardpoints().get("weapons", []), [], "no guns")
	assert_false(cap.flight_spec.can_open_jump_point, "she needs a gate")
	assert_almost_eq(cap.damageable.hull.max_hp, 9000.0, 0.1)


func test_the_fire_opens_before_a_section_goes_and_only_grows() -> void:
	var cap: CapitalShip = await _spawn(TYPE)
	if cap == null:
		return
	var b: CapitalBreakup = await _kill(cap)
	if b == null:
		return
	var wrecks: CapitalWrecks = CapitalWrecks.of(main.world)
	var bodies: Array = wrecks.bodies_of(b).duplicate()
	assert_eq(b.names[b.plan.order[-1]], "saucer", "the saucer goes last")
	assert_true(b.names[b.plan.order[0]].begins_with("column_"), "a column first")
	assert_eq(b.blasts, 0, "nothing has blown yet: she burns first")
	assert_eq(b.burnt(b.plan.order[-1]), 0.0, "the saucer is whole at first")
	var before := PackedFloat64Array()
	before.resize(b.names.size())
	var fires: int = wrecks.fires
	_at_speed(SPEED_UP)
	while b.wreck.age_s < b.plan.span_s() + 1.0:
		await get_tree().physics_frame
		for i: int in b.names.size():
			if b.burnt(i) < before[i]:
				fail_test("%s healed" % b.names[i])
			before[i] = b.burnt(i)
	_at_speed(1.0)
	for i: int in b.names.size():
		assert_gt(before[i], 0.3, "%s burned through" % b.names[i])
	assert_eq(b.blasts, b.names.size(), "each section blew as it went")
	assert_gt(wrecks.fires, fires, "flames were drawn")
	var first: int = b.plan.order[0]
	var chunk: CapitalChunk = bodies[first]
	var material := chunk.mesh_instance.get_active_material(0) as ShaderMaterial
	assert_eq(material.shader, HullBurn.PAINT, "the skin is drawn by its burning twin")
	assert_almost_eq(float(chunk.mesh_instance.get_instance_shader_parameter(HullBurn.LEVEL)), b.burnt(first), 0.05)
	assert_eq(float(chunk.mesh_instance.get_instance_shader_parameter(HullBurn.LIGHTS)), 0.0, "her lights are out")


func test_a_hull_not_in_the_table_never_burns() -> void:
	var cap: CapitalShip = await _spawn(&"ea_asimov")
	if cap == null:
		return
	var b: CapitalBreakup = await _kill(cap)
	if b == null:
		return
	assert_null(b.fire)
	assert_eq(b.flame(), Color.WHITE)
	for chunk: CapitalChunk in CapitalWrecks.of(main.world).bodies_of(b).filter(func(c: Variant) -> bool: return c != null):
		assert_false(chunk.mesh_instance != null and chunk.mesh_instance.has_meta(HullBurn.LEVEL), "%s keeps its own shader" % chunk.section)
