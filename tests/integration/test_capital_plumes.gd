extends GutTest
## A big ship's engines show its thrust, in the real main scene: every engine of each hull that burns lights its nozzle
## and draws its tail at its own seat while it burns, and coasting it draws nothing, or its idle glow. A dead engine is dark, a damaged reactor dims
## them all, a hulk's go out with its drive, the low-attention tier hides them and gives them back, and the player's own ship draws
## the same ones. A gravity drive gets them by its spec alone. Every hull that burns brings the data it needs. How it looks is (H).

const HULLS: Array[StringName] = [&"ea_omega", &"ea_nova", &"ea_asimov", &"ea_mining_transport", &"ea_earthforce_one", &"ea_explorer", &"ea_hyperion", &"capital_test_cruiser", &"isa_whitestar", &"narn_gquan", &"raider_strike_carrier", &"drazi_stormfalcon",
		&"ea_warlock", &"isa_victory"]
const CRUISER: StringName = &"capital_test_cruiser"
## The capitals that draw plumes; every other's hull still paints its engines' light, or its drive shows none.
const BURNING: Array[StringName] = [&"capital_test_cruiser", &"drazi_stormfalcon", &"ea_asimov", &"ea_earthforce_one", &"ea_explorer", &"ea_hyperion", &"ea_mining_transport", &"ea_nova", &"ea_omega", &"ea_warlock", &"isa_victory", &"isa_whitestar", &"narn_gquan", &"raider_strike_carrier"]
const SPEED_UP: float = 4.0
## Faster than any helm gets to in a test, so its mains stay at full.
const FAR_OFF_MPS: float = 400.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _radius_backup: float = 10000.0


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_radius_backup = float(Settings.get_value(&"tier_radius_m"))
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_speed(1.0)
	Settings.set_value(&"tier_radius_m", _radius_backup)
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
func _spawn(type: StringName, spec: ShipSpec = null) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "Test", main.world.rest_velocity(), spec)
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


func _burn(cap: CapitalShip, seconds: float = 2.0) -> void:
	_course(cap, FAR_OFF_MPS)
	await _fly(seconds)


func _levels(plumes: CapitalPlumes) -> Array[float]:
	var out: Array[float] = []
	for i: int in plumes.glow_count():
		out.append(plumes.glow_level(i) if plumes.glow_shown(i) else 0.0)
	return out


func _of_all(plumes: CapitalPlumes, level: float) -> Array[float]:
	var out: Array[float] = []
	out.resize(plumes.glow_count())
	out.fill(level)
	return out


func _kill(cap: CapitalShip, engine: String) -> void:
	cap.damage.hit_part("engine:" + engine, 1.0e6)


func test_which_capitals_burn() -> void:
	var burning: Array[StringName] = []
	for type: StringName in ShipCatalog.data().ids():
		if ShipCatalog.is_capital(type) and ShipCatalog.hull_spec(type).main_plumes:
			burning.append(type)
	burning.sort_custom(func(a: StringName, b: StringName) -> bool: return str(a) < str(b))
	assert_eq(burning, BURNING, "a new hull chooses, and its textures with it")


# What a hull must bring to burn, whichever hull it is (docs/assets-capital/engine-light.md).
func test_every_hull_that_burns_brings_its_bells_and_its_idle_glow() -> void:
	for type: StringName in ShipCatalog.data().ids():
		if not ShipCatalog.is_capital(type) or not ShipCatalog.hull_spec(type).main_plumes:
			continue
		var spec: ShipSpec = ShipCatalog.hull_spec(type)
		var file: String = FileAccess.get_file_as_string(spec.hardpoints_path())
		var hardpoints: Dictionary = JSON.parse_string(file) if not file.is_empty() else {}
		assert_false(hardpoints.is_empty(), "%s is generated (scripts/gen_assets.sh)" % type)
		assert_eq(missing_for_plumes(type, spec, hardpoints), PackedStringArray())


# What `type` lacks, each line saying what to add.
static func missing_for_plumes(type: StringName, spec: ShipSpec, hardpoints: Dictionary) -> PackedStringArray:
	var out := PackedStringArray()
	for engine: Dictionary in hardpoints.get("engines", []):
		var throat: Dictionary = engine.get("throat", {})
		if not throat.has_all(["half_m", "floor", "depth_m"]):
			out.append("%s %s: no `throat`; give the engine's hardpoint cp.throat(half width, half height, floor's share, depth) and build the hull again"
					% [type, engine.get("name", "?")])
	if CapitalPropulsion.is_gravitic(spec) and spec.engine_idle_glow <= 0.0:
		out.append("%s: a gravity drive keeps a little light when it coasts; set `engine_idle_glow` above 0 in its .tres, or `main_plumes` to false" % type)
	return out


func test_a_hull_that_forgets_them_is_told_what_to_add() -> void:
	var spec := ShipSpec.new()
	spec.propulsion = CapitalPropulsion.GRAVITIC
	var bare: Dictionary = {"engines": [{"name": "engine_r"}]}
	var told: PackedStringArray = missing_for_plumes(&"new_hull", spec, bare)
	assert_eq(told.size(), 2)
	assert_string_contains(told[0], "cp.throat(")
	assert_string_contains(told[1], "engine_idle_glow")
	spec.engine_idle_glow = 0.2
	bare["engines"][0]["throat"] = {"half_m": [1.0, 1.0], "floor": 0.8, "depth_m": 1.0}
	assert_eq(missing_for_plumes(&"new_hull", spec, bare), PackedStringArray())


# Godot hands a material its fade by distance in ALPHA: a shader that writes it goes out in one frame at the far end instead.
func test_the_shader_leaves_the_fade_by_distance_alone() -> void:
	var code: String = PlumeMeshes.CAPITAL_SHADER.code
	var writes := RegEx.create_from_string("\\bALPHA\\s*[-+*/]?=[^=]")
	assert_null(writes.search(code), "no write to ALPHA")
	assert_eq(CapitalPlumes.SEEN_TO_M - CapitalPlumes.FADE_M, 9000.0, "the fade starts")
	assert_eq(CapitalPlumes.SEEN_TO_M + CapitalPlumes.FADE_M, 10000.0, "and ends where the tier begins")


func test_the_heart_of_the_light_is_white_unless_the_hull_says_otherwise() -> void:
	assert_eq(ShipSpec.new().engine_heart_white, 1.0)
	var red: Color = Color(1.9, 0.1, 0.16)
	var white: ShaderMaterial = PlumeMeshes.capital_material(red) as ShaderMaterial
	var pink: ShaderMaterial = PlumeMeshes.capital_material(red, 0.5) as ShaderMaterial
	assert_eq(float(white.get_shader_parameter(&"heart_white")), 1.0)
	assert_eq(float(pink.get_shader_parameter(&"heart_white")), 0.5)
	assert_ne(white, pink, "two hearts, two materials")
	assert_same(PlumeMeshes.capital_material(red, 0.5), pink, "one light, one material")


func test_a_tilted_engines_mouth_stands_upright() -> void:
	assert_true(CapitalPlumes.seat_basis(Vector3.BACK).is_equal_approx(Basis(Vector3.RIGHT, Vector3.BACK, Vector3.DOWN)))
	for exhaust: Vector3 in [Vector3(0.0, 0.3, 1.0).normalized(), Vector3(0.4, -0.2, 1.0).normalized(), Vector3.RIGHT]:
		var basis: Basis = CapitalPlumes.seat_basis(exhaust)
		assert_almost_eq(basis.x.y, 0.0, 1e-6, "its width level")
		assert_gt(absf(basis.z.y), 0.9, "its height up the ship")
		assert_almost_eq(basis.y, exhaust, Vector3.ONE * 1e-6)
		assert_almost_eq(basis.determinant(), 1.0, 1e-5)
	assert_almost_eq(CapitalPlumes.seat_basis(Vector3.UP).determinant(), 1.0, 1e-5, "straight up: any width will do")


func test_every_engine_burns_at_its_seat_and_coasting_draws_nothing_or_its_idle_glow() -> void:
	await _main()
	for type: StringName in HULLS:
		var cap: CapitalShip = await _spawn(type)
		if cap == null:
			continue
		var plumes: CapitalPlumes = CapitalPlumes.of(cap)
		var engines: Array = cap.hardpoints()["engines"]
		var at_rest: float = cap.spec.engine_idle_glow
		assert_eq(plumes.glow_count(), engines.size(), "%s: one an engine" % type)
		await _fly(1.0)
		_assert_levels(plumes, at_rest, "%s at rest" % type)
		assert_eq(plumes.multimesh.visible_instance_count, 0 if at_rest == 0.0 else -1, "%s: a dark ship draws nothing" % type)
		await _burn(cap)
		for i: int in engines.size():
			var engine: Dictionary = engines[i]
			var label: String = "%s %s" % [type, engine["name"]]
			assert_almost_eq(plumes.glow_level(i), 1.0, 0.02, "%s burns" % label)
			var seat: Transform3D = plumes.instance_transform(i)
			var at: Array = engine["position"]
			assert_almost_eq(seat.origin, Vector3(at[0], at[1], at[2]), Vector3.ONE * 0.01, "%s: at its seat" % label)
			assert_almost_eq(seat.basis.y, Vector3.BACK * CapitalPlumes.LENGTH_PER_RADIUS * float(engine["radius_m"]), Vector3.ONE * 0.1, "%s: its tail aft, for its nozzle" % label)
			var half: Array = engine["throat"]["half_m"]
			assert_almost_eq(Vector2(seat.basis.x.length(), seat.basis.z.length()), Vector2(half[0], half[1]), Vector2.ONE * 0.01, "%s: as wide and high as its mouth" % label)
		assert_eq(plumes.multimesh.visible_instance_count, -1)
		assert_string_contains(str(plumes.describe()), "%d of %d lit" % [engines.size(), engines.size()])
		cap.set_course(-cap.global_basis.z, cap.linear_velocity)  # fast enough: it coasts
		await _fly(2.0)
		_assert_levels(plumes, at_rest, "%s as it coasts" % type)
		cap.queue_free()
		await wait_physics_frames(2)


func _assert_levels(plumes: CapitalPlumes, level: float, what: String) -> void:
	for i: int in plumes.glow_count():
		assert_almost_eq(plumes.glow_level(i), level, 0.01, "%s: engine %d" % [what, i])


func test_a_dead_engine_is_dark_and_a_damaged_reactor_dims_the_rest() -> void:
	await _main()
	var cap: CapitalShip = await _spawn(&"ea_omega")
	if cap == null:
		return
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	var names: Array = (cap.hardpoints()["engines"] as Array).map(func(e: Dictionary) -> String: return e["name"])
	await _burn(cap)
	var starboard: Array = names.filter(func(n: String) -> bool: return n.ends_with("_r"))
	_kill(cap, starboard[0])
	await _burn(cap, 1.0)
	for i: int in names.size():
		assert_almost_eq(plumes.glow_level(i), 0.0 if names[i] == starboard[0] else 1.0, 0.02, "%s, one engine dead" % names[i])
	_kill(cap, starboard[1])
	await _burn(cap, 1.0)
	for i: int in names.size():
		assert_eq(plumes.glow_shown(i), not starboard.has(names[i]), "%s, one side dead" % names[i])
	cap.damage.hit_part("reactor", 0.6 * (cap.damage.sections["reactor"] as CapitalSection).max_hp)
	assert_almost_eq(cap.damage.power(), 0.5, 1e-6, "the reactor under half")
	await _burn(cap, 1.0)
	for i: int in names.size():
		if not starboard.has(names[i]):
			assert_between(plumes.glow_level(i), 0.2, 0.51, "%s at the power left" % names[i])
	for engine: String in names:
		_kill(cap, engine)
	await _burn(cap, 1.0)
	assert_eq(_levels(plumes), _of_all(plumes, 0.0), "every engine dead")


func test_a_scuttled_ship_goes_dark_with_its_drive() -> void:
	await _main()
	var cap: CapitalShip = await _spawn(&"ea_omega")
	if cap == null:
		return
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	await _burn(cap)
	assert_true(cap.scuttle())
	await _fly(cap.hulk_stages.cold_s + 1.0)
	assert_true(cap.hulk_stages.is_cold())
	assert_eq(_levels(plumes), _of_all(plumes, 0.0))


func test_the_tier_hides_them_and_gives_them_back() -> void:
	await _main()
	var cap: CapitalShip = await _spawn(&"ea_omega")
	if cap == null:
		return
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	var passes: FramePasses = FramePasses.of(plumes)
	await _burn(cap)
	assert_true(passes.has_plumes(plumes))
	cap.park_for_tier()
	assert_false(passes.has_plumes(plumes), "a parked ship costs the frame nothing")
	assert_false(plumes.is_visible_in_tree())
	cap.unpark_from_tier(cap.global_transform, cap.linear_velocity, Vector3.ZERO)
	assert_true(passes.has_plumes(plumes))
	await _burn(cap)
	assert_almost_eq(plumes.glow_level(0), 1.0, 0.02)


func test_the_players_own_draws_its_capitals() -> void:
	await _main(&"ea_omega")
	var seat := main.ship as FlownCapital
	var plumes: CapitalPlumes = CapitalPlumes.of(seat.capital)
	assert_same(main.combatant.thrusters, plumes)
	assert_eq(plumes.nozzle_light(0).priority, LightEmitter.PRIORITY_PLAYER_OWN, "its lights come first")
	seat.set_assist(false)
	main.debug_throttle = 1.0
	await _fly(1.5)
	assert_almost_eq(plumes.glow_level(0), 1.0, 0.02)
	main.debug_throttle = 0.0
	await _fly(1.5)
	assert_eq(_levels(plumes), _of_all(plumes, 0.0), "off the throttle it is dark")


func test_a_gravity_drive_has_them_by_its_spec_alone() -> void:
	await _main()
	var spec: ShipSpec = ShipCatalog.hull_spec(CRUISER).duplicate() as ShipSpec
	spec.propulsion = CapitalPropulsion.GRAVITIC
	spec.gravitic_fraction = 0.5
	assert_eq(ShipSpec.new().engine_idle_glow, 0.0, "a hull that says nothing goes dark")
	spec.engine_idle_glow = 0.2
	var cap: CapitalShip = await _spawn(CRUISER, spec)
	if cap == null:
		return
	var plumes: CapitalPlumes = CapitalPlumes.of(cap)
	await _fly(1.0)
	assert_almost_eq(plumes.glow_level(0), 0.2, 0.01, "coasting it keeps its glow")
	assert_almost_eq(plumes.instance_color(0).b, 0.2, 1e-5, "which the shader draws no tail for")
	await _burn(cap)
	assert_almost_eq(plumes.glow_level(0), 1.0, 0.02)
	_kill(cap, str(cap.hardpoints()["engines"][0]["name"]))
	await _burn(cap, 1.0)
	assert_false(plumes.glow_shown(0), "dead, not even that")


func test_a_hull_that_says_so_draws_none() -> void:
	await _main()
	var cap: CapitalShip = await _spawn(&"minbari_sharlin")
	if cap != null:
		assert_null(CapitalPlumes.of(cap))
	assert_push_error_count(0)


func test_a_rectangular_mouth_is_told_to_the_shader_in_its_floor() -> void:
	assert_almost_eq(CapitalPlumes.bell_floor({"floor": 0.94, "square": true}), 2.94, 1e-5)
	assert_almost_eq(CapitalPlumes.bell_floor({"floor": 0.94}), 0.94, 1e-5, "an oval one is as it was")
	assert_eq(CapitalPlumes.bell_floor({}), CapitalPlumes.DEFAULT_FLOOR)
