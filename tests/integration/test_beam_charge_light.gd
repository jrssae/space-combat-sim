extends GutTest
## The light that follows a big ship's beam (the Stormfalcon's bulb), in the real main scene: it rests while nothing charges, swells to
## the paint's full light while the solar cannon charges and fires, near and on the far mesh, and sinks back. A ship with no such
## surface has none, and a piece broken off is dark. That it goes out with the ship's lights is `test_lights_out.gd`'s.

const TYPE: StringName = &"drazi_stormfalcon"
const NONE: Array[StringName] = [&"ea_omega", &"drakh_raider"]
const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	CapitalHangar.stocked_on_spawn = false
	DebugConsole.flags.invulnerable = true
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)


func after_each() -> void:
	_speed(1.0)
	CapitalHangar.stocked_on_spawn = true
	DebugConsole.flags.invulnerable = false


func _speed(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(_rate_backup * times)
	Engine.time_scale = _scale_backup * times
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(times))


func _spawn(type: StringName, faction: StringName, ahead_m: float) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, faction, String(type), main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * ahead_m), main.ship.global_basis)
		cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	return cap


# The level each node that draws the surface shows.
func _shown(cap: CapitalShip) -> Array[float]:
	var out: Array[float] = []
	for node: MeshInstance3D in cap.hull_piece.outside_nodes():
		if not DriveLight.materials_of(node.mesh).is_empty():
			out.append((node.get_instance_shader_parameter(DriveLight.LEVELS) as Vector4)[0])
	return out


# Flies until `done` says so, `seconds` at most; whether it did.
func _fly_until(seconds: float, done: Callable) -> bool:
	_speed(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds and not bool(done.call()):
		await get_tree().process_frame
	_speed(1.0)
	return bool(done.call())


func test_it_rests_swells_with_the_solar_cannon_and_sinks_back() -> void:
	var cap: CapitalShip = _spawn(TYPE, &"drazi", 2000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var light: BeamChargeLight = BeamChargeLight.of(cap)
	assert_not_null(light, "its bulb follows its beam")
	if light == null:
		return
	assert_eq(_shown(cap).size(), 2, "the hull and its far mesh")
	for level: float in _shown(cap):
		assert_almost_eq(level, BeamChargeLight.REST, 1e-3, "at rest")
	var target: CapitalShip = _spawn(&"ea_hyperion", Factions.RAIDERS, 5500.0)
	target.damageable.invulnerable = true
	CapitalGuns.of(main.world).hold(target, true)
	CapitalBeams.of(main.world).hold(target, true)
	assert_true(await _fly_until(60.0, light.is_charging), "the cannon finds the target")
	assert_true(await _fly_until(4.0, func() -> bool: return light.level == 1.0), "and the bulb swells while it charges and fires")
	for level: float in _shown(cap):
		assert_almost_eq(level, 1.0, 1e-3, "near and far")
	CapitalBeams.of(main.world).hold(cap, true)
	assert_true(await _fly_until(12.0, func() -> bool: return light.level == BeamChargeLight.REST), "then sinks back")


func test_only_a_hull_with_the_surface_has_one() -> void:
	for type: StringName in NONE:
		var cap: CapitalShip = _spawn(type, ShipCatalog.faction_for(type), 3000.0)
		assert_null(BeamChargeLight.of(cap), "%s" % type)
		cap.queue_free()
		await wait_physics_frames(2)


func test_a_piece_broken_off_is_dark() -> void:
	var spec: ShipSpec = ShipCatalog.hull_spec(TYPE)
	var hardpoints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(spec.hardpoints_path()))
	var found: int = 0
	for chunk: Dictionary in hardpoints["chunks"]:
		for material: ShaderMaterial in DriveLight.materials_of(MeshAssets.chunk_mesh(Ship.asset_dir(spec), chunk["mesh"])):
			found += 1
			assert_eq(float(material.get_shader_parameter(&"emission_energy")), 0.0, "%s" % chunk["mesh"])
	assert_gt(found, 0, "the bulb is one of the pieces")
