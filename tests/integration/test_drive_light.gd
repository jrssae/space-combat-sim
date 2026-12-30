extends GutTest
## The light painted on the drives, in the real main scene (docs/assets-capital/engine-light.md): while the ship coasts dim on a gravity
## drive, dark on a small craft's drive that burns, the paint's full light at full thrust, engine by engine, near and on the far mesh; a dead engine's goes out. Where nobody
## runs the engines (the hangar, the low-attention tier) it rests, and a piece broken off has none. Every hull that paints one brings the
## data it needs. How it looks is (H).

const HULLS: Array[StringName] = [&"centauri_vorchan", &"centauri_vorchan_ii", &"brakiri_avioki", &"centauri_primus", &"centauri_primus_driver", &"drazi_sunhawk", &"drazi_warbird", &"drakh_raider", &"drakh_carrier", &"vorlon_destroyer", &"vree_xill", &"vorlon_heavy_cruiser", &"varn_exile"]
const SMALL_CRAFT: Array[StringName] = [&"minbari_flyer", &"centauri_sentri"]
const REST: float = 0.2
const SPEED_UP: float = 4.0
const FAR_OFF_MPS: float = 400.0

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
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_speed(1.0)
	DebugConsole.flags.invulnerable = false


func _speed(times: float) -> void:
	Engine.physics_ticks_per_second = roundi(_rate_backup * times)
	Engine.time_scale = _scale_backup * times
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(times))


func _main(player: StringName = ShipCatalog.PLAYER_TYPE) -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.player_ship = player
	add_child_autofree(main)
	await wait_physics_frames(2)


# A capital 4 km ahead of the player, bow with the player's, holding its place.
func _spawn(type: StringName) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Test", main.world.rest_velocity())
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * 4000.0), main.ship.global_basis)
		_course(cap, 0.0)
		await wait_physics_frames(2)
	return cap


func _course(cap: CapitalShip, ahead_mps: float) -> void:
	cap.set_course(-cap.global_basis.z, (cap.linear_velocity if ahead_mps > 0.0 else main.world.rest_velocity()) - cap.global_basis.z * ahead_mps)


func _fly(seconds: float) -> void:
	_speed(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().process_frame
	_speed(1.0)


# The nodes that draw the drive's surface, near and far.
func _lit_nodes(cap: CapitalShip) -> Array[MeshInstance3D]:
	var nodes: Array[MeshInstance3D] = cap.hull_piece.outside_nodes()
	for rotor: CapitalRotor in cap.rotors:  # a drive ring that turns
		if rotor.picture != null:
			nodes.append_array(rotor.picture.outside_nodes())
	return nodes.filter(func(n: MeshInstance3D) -> bool: return not DriveLight.materials_of(n.mesh).is_empty())


func _engines(cap: CapitalShip) -> Array:
	return CapitalPlumes.engines_of(cap)


func _assert_shown(cap: CapitalShip, level: float, what: String) -> void:
	var nodes: Array[MeshInstance3D] = _lit_nodes(cap)
	# The Primus's throats are too deep in for its far mesh to show their paint: there its bright hearts are the light.
	var far: int = nodes.filter(cap.hull_piece.is_far_level).size()
	for rotor: CapitalRotor in cap.rotors:
		if rotor.picture != null:
			far += nodes.filter(rotor.picture.is_far_level).size()
	assert_eq(far, 0 if cap.tip_lights != null and cap.tip_lights.has_drive() else 1, "%s: the far mesh" % what)
	assert_gt(nodes.size() - far, 0, "%s: the hull, or those of its sections that hold a part of the drive" % what)
	for node: MeshInstance3D in nodes:
		for i: int in _engines(cap).size():
			assert_almost_eq(DriveLight.shown_on(node, i), level, 0.02, "%s: %s, engine %d" % [what, node.name, i])


func test_it_is_dim_coasting_and_full_under_thrust_near_and_far() -> void:
	await _main()
	for type: StringName in HULLS:
		var cap: CapitalShip = await _spawn(type)
		if cap == null:
			continue
		var plumes: CapitalPlumes = CapitalPlumes.of(cap)
		assert_not_null(plumes, "%s follows its engines" % type)
		if plumes == null:
			continue
		assert_null(plumes.multimesh, "%s: no plume" % type)
		await _fly(1.0)
		_assert_shown(cap, cap.spec.engine_idle_glow, "%s at rest" % type)
		assert_true(plumes.is_settled(), "%s: no work while nothing changes" % type)
		_course(cap, FAR_OFF_MPS)
		await _fly(2.0)
		_assert_shown(cap, 1.0, "%s under thrust" % type)
		cap.set_course(-cap.global_basis.z, cap.linear_velocity)
		await _fly(2.0)
		_assert_shown(cap, cap.spec.engine_idle_glow, "%s as it coasts" % type)
		cap.queue_free()
		await wait_physics_frames(2)


func test_a_dead_engine_goes_out_and_the_others_burn_on() -> void:
	await _main()
	for type: StringName in HULLS:
		var cap: CapitalShip = await _spawn(type)
		if cap == null:
			continue
		if CapitalPropulsion.is_own_drive(cap.hardpoints(), cap.spec):  # no engine to lose
			cap.queue_free()
			await wait_physics_frames(2)
			continue
		var dead: String = str(_engines(cap)[0]["name"])
		cap.damage.hit_part("engine:" + dead, 1.0e6)
		_course(cap, FAR_OFF_MPS)
		await _fly(2.0)
		for node: MeshInstance3D in _lit_nodes(cap):
			for i: int in _engines(cap).size():
				assert_almost_eq(DriveLight.shown_on(node, i), 0.0 if i == 0 else 1.0, 0.02, "%s: engine %d, the first dead" % [type, i])
		cap.queue_free()
		await wait_physics_frames(2)


func test_a_turn_with_one_sides_engine_brightens_that_side_of_the_players_own() -> void:
	await _main(&"centauri_vorchan")
	var cap: CapitalShip = (main.ship as FlownCapital).capital
	(main.ship as FlownCapital).set_assist(false)
	var engines: Array = _engines(cap)
	for right: bool in [true, false]:
		var source := main.input_source as FakeInputSource
		source.release_all()
		source.hold(InputAdapter.MAIN_RIGHT if right else InputAdapter.MAIN_LEFT)
		await _fly(1.5)
		var shown: Vector4 = _lit_nodes(cap)[0].get_instance_shader_parameter(DriveLight.LEVELS)
		for i: int in engines.size():
			var pushes: bool = (float(engines[i]["position"][0]) > 0.0) == right
			assert_almost_eq(shown[i], 1.0 if pushes else REST, 0.03, "%s trigger: %s" % ["right" if right else "left", engines[i]["name"]])


func test_the_primus_bright_hearts_follow_their_engines_and_its_other_lights_do_not() -> void:
	await _main()
	var cap: CapitalShip = await _spawn(&"centauri_primus")
	if cap == null:
		return
	var tips: CapitalTipLights = cap.tip_lights
	assert_true(tips.has_drive())
	await _fly(1.0)
	_assert_tips(tips, REST, "at rest")
	_course(cap, FAR_OFF_MPS)
	await _fly(2.0)
	_assert_tips(tips, 1.0, "under thrust")
	var shared: PackedColorArray = tips.resting_tints()
	for i: int in tips.tints.size():
		assert_almost_eq(shared[i].r, tips.tints[i].r * (REST if tips.engines[i] >= 0 else 1.0), 1e-4, "the tier's picture, shared by all, rests")


func _assert_tips(tips: CapitalTipLights, level: float, what: String) -> void:
	for i: int in tips.tints.size():
		assert_almost_eq(tips.drawn(i).r, tips.tints[i].r * (level if tips.engines[i] >= 0 else 1.0), 0.03, "%s: light %d" % [what, i])


func test_the_flyers_drive_follows_its_thrust() -> void:
	await _assert_small_drive(&"minbari_flyer")


func test_the_sentris_drive_follows_its_thrust() -> void:
	await _assert_small_drive(&"centauri_sentri")


func test_a_civilians_burning_nozzles_are_dark_until_it_thrusts() -> void:
	var seen: int = 0
	for type: StringName in ShipCatalog.data().ids():
		var spec: ShipSpec = null if ShipCatalog.is_capital(type) else ShipCatalog.spec_for(type)
		if spec == null or not spec.main_plumes or DriveLight.materials_of(MeshAssets.for_asset(spec.asset_id)).is_empty():
			continue
		seen += 1
		assert_eq(spec.engine_idle_glow, 0.0, "%s: dark as it coasts" % type)
		for material: ShaderMaterial in DriveLight.materials_of(MeshAssets.for_asset(spec.asset_id)):
			assert_eq(material.get_shader_parameter(DriveLight.REST), 0.0, "%s: dark in a picture nobody flies" % type)
		await _assert_small_drive(type)
	assert_gte(seen, 15, "the Saturns, the other transports and the shuttles")


func _assert_small_drive(type: StringName) -> void:
	var world := WorldFrame.new()
	add_child_autofree(world)
	var projectiles := Node3D.new()
	world.add_child(projectiles)
	var flyer: Combatant = ShipAssembly.build(ShipCatalog.spec_for(type), world, projectiles, {ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: str(type)})
	world.spawn(flyer.ship, world.to_universe(Vector3.ZERO))
	await wait_physics_frames(2)
	var rest: float = flyer.ship.spec.engine_idle_glow
	var hull := flyer.ship.get_node(^"Hull") as MeshInstance3D
	assert_false(DriveLight.materials_of(hull.mesh).is_empty(), "%s: its light is on a surface of its own" % type)
	flyer.ship.set_assist(false)
	for thrust: float in [0.0, 1.0, 0.0]:
		var command := FlightCommand.new()
		command.main_left = thrust
		command.main_right = thrust
		flyer.ship.set_flight_command(command)
		await wait_physics_frames(3)
		flyer.thrusters.advance(1.0)
		flyer.thrusters.advance(1.0)
		var shown: Vector4 = hull.get_instance_shader_parameter(DriveLight.LEVELS)
		for i: int in flyer.ship.get_layout().pod_count():
			assert_almost_eq(shown[i], rest if thrust == 0.0 else 1.0, 0.02, "%s: thrust %.0f, engine %d" % [type, thrust, i])
	flyer.thrusters.reset()
	assert_almost_eq((hull.get_instance_shader_parameter(DriveLight.LEVELS) as Vector4)[0], rest, 1e-4, "%s: back in play it starts as it coasts" % type)
	world.queue_free()  # one world at a time holds the core
	await wait_process_frames(2)


func test_a_piece_of_a_broken_ship_has_no_drive_light() -> void:
	for type: StringName in HULLS + SMALL_CRAFT:
		var spec: ShipSpec = ShipCatalog.hull_spec(type) if ShipCatalog.is_capital(type) else ShipCatalog.spec_for(type)
		var dir: String = Ship.asset_dir(spec)
		var hardpoints: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(spec.hardpoints_path()))
		var manifest: Dictionary = MeshAssets.read_manifest(spec.asset_id)
		var found: int = 0
		for chunk: Dictionary in hardpoints["chunks"]:
			var piece: Dictionary = (manifest.get("pieces", {}) as Dictionary).get(String(chunk.get("piece", CapitalSections.HULL)), {})
			var mesh: Mesh = MeshAssets.chunk_mesh(dir, chunk["mesh"], piece.get("mesh", {}))
			for material: ShaderMaterial in DriveLight.materials_of(mesh):
				found += 1
				assert_eq(float(material.get_shader_parameter(&"emission_energy")), 0.0, "%s: %s" % [type, chunk["mesh"]])
		assert_gt(found, 0, "%s: some piece carries the drive" % type)
		for material: ShaderMaterial in _whole_ships_lights(dir, manifest):
			assert_gt(float(material.get_shader_parameter(&"emission_energy")), 0.0, "%s: the whole ship's still shines" % type)


# The materials of the drive's surfaces on every piece of an unbroken ship.
func _whole_ships_lights(dir: String, manifest: Dictionary) -> Array[ShaderMaterial]:
	var out: Array[ShaderMaterial] = DriveLight.materials_of(MeshAssets.for_asset(String(manifest["asset_id"])))
	for piece: Dictionary in (manifest.get("pieces", {}) as Dictionary).values():
		for material: Material in MeshAssets.piece_materials(dir, piece.get("mesh", {})).values():
			if material is ShaderMaterial and (material as ShaderMaterial).shader == DriveLight.SHADER:
				out.append(material)
	return out


# What a hull whose drive's light is painted, or that makes no plume, must bring, whichever hull it is.
func test_every_painted_drive_follows_its_thrust() -> void:
	for type: StringName in ShipCatalog.data().ids():
		var spec: ShipSpec = ShipCatalog.hull_spec(type) if ShipCatalog.is_capital(type) else ShipCatalog.spec_for(type)
		if spec == null:
			continue
		var manifest: Dictionary = MeshAssets.read_manifest(spec.asset_id)
		var surfaces: Array = (manifest.get("mesh", {}) as Dictionary).get("surfaces", []).duplicate()
		for piece: Dictionary in (manifest.get("pieces", {}) as Dictionary).values():  # a drive ring that turns is a piece of its own
			surfaces.append_array((piece.get("mesh", {}) as Dictionary).get("surfaces", []))
		var drives: Array = surfaces.filter(func(s: Dictionary) -> bool: return DriveLight.wants(s) and not DriveLight.follows_beam(s))
		var rests: bool = drives.any(func(s: Dictionary) -> bool: return float(s.get("rest", REST)) > 0.0)
		assert_eq(missing_for_a_drive(type, spec, not drives.is_empty(), rests), PackedStringArray())


# What `type` lacks, each line saying what to change. `rests`: its `drive` surface keeps some light in a picture nobody flies.
static func missing_for_a_drive(type: StringName, spec: ShipSpec, painted: bool, rests: bool) -> PackedStringArray:
	var out := PackedStringArray()
	if spec.dark_drive:
		if painted:
			out.append("%s: a dark drive shows no light, and its hull has a `drive` surface; build it without, or set `dark_drive` to false" % type)
		if spec.main_plumes or spec.engine_idle_glow > 0.0:
			out.append("%s: a dark drive has no plume and no glow at rest; set `main_plumes` to false and leave out `engine_idle_glow`" % type)
		return out
	if painted and spec.main_plumes and not ShipCatalog.is_capital(type):
		if rests or spec.engine_idle_glow > 0.0:
			out.append("%s: a drive that burns is dark as it coasts; give the material of its throats `drive_rest=0.0` and leave out `engine_idle_glow`" % type)
		return out
	if painted and spec.main_plumes:
		out.append("%s: its hull has a `drive` surface and it draws plumes; set `main_plumes` to false, or build its nozzles dark" % type)
	if painted and spec.engine_idle_glow <= 0.0:
		out.append("%s: a drive that glows keeps a little light when it coasts; set `engine_idle_glow` above 0" % type)
	if not painted and not spec.main_plumes and spec.engine_idle_glow > 0.0:
		out.append("%s: nothing is on a `drive` surface; give the material its light is painted with `drive=True` and build the hull again" % type)
	return out


func test_a_hull_that_forgets_something_is_told_what() -> void:
	var spec := ShipSpec.new()
	assert_eq(missing_for_a_drive(&"ea_omega", spec, true, true).size(), 2, "a capital's plumes light its nozzles themselves")
	assert_string_contains(missing_for_a_drive(&"new_hull", spec, true, true)[0], "drive_rest")
	assert_eq(missing_for_a_drive(&"new_hull", spec, true, false), PackedStringArray(), "a small craft's burning throats")
	spec.main_plumes = false
	spec.engine_idle_glow = REST
	assert_eq(missing_for_a_drive(&"new_hull", spec, true, true), PackedStringArray())
	assert_string_contains(missing_for_a_drive(&"new_hull", spec, false, false)[0], "drive=True")
	spec.dark_drive = true
	assert_eq(missing_for_a_drive(&"new_hull", spec, true, true).size(), 2)
	spec.engine_idle_glow = 0.0
	assert_eq(missing_for_a_drive(&"new_hull", spec, false, false), PackedStringArray())


# The Shadows' drives give no light: every hull of theirs says so in its data.
func test_every_shadow_hull_has_a_dark_drive() -> void:
	var seen: int = 0
	for type: StringName in ShipCatalog.data().ids():
		if not String(type).begins_with("shadow_"):
			continue
		var spec: ShipSpec = ShipCatalog.hull_spec(type) if ShipCatalog.is_capital(type) else ShipCatalog.spec_for(type)
		if spec == null:
			continue
		seen += 1
		assert_true(spec.dark_drive, "%s: set `dark_drive` to true" % type)
	assert_gt(seen, 2, "the battlecrabs at least")
