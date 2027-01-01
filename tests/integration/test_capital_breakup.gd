extends GutTest
## A capital's staged break-up in the real main scene (M10-T11, D12.8, AC8's break-up clause): an Omega whose magazine blows
## plays its plan, the magazine first, the other sections walking outward and the reactor last, each a blast through the native
## batch that hurts what is near; its sections come apart as chunks with collision on their own motion and stay as wreckage;
## a death in the low-attention tier plays its blasts with no bodies; a Vorlon ship explodes in one blast; a Hyperion breaks up
## too; the console lists and clears the wrecks; a hulk's chunks stay as dark as the hulk; a chunk of the liner's turning band
## lays out its bars in its piece's frame, as the whole band does.

const SPEED_UP: float = 4.0

var main: Main
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var _radius_backup: float = 10000.0


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # the capitals are alone here: their hangars stay empty (M10-T17)


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame
	_radius_backup = float(Settings.get_value(&"tier_radius_m"))
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	main.raider_pool_size = 6
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	Settings.set_value(&"tier_radius_m", _radius_backup)
	DebugConsole.flags.invulnerable = false
	BlastResolver.set_hit_log(false)


# A capital of `type` for `faction` `ahead_m` along the player's nose, bow with the player's, at rest.
func _spawn(type: StringName, display_name: String, ahead_m: float, faction: StringName = Factions.EARTH_ALLIANCE) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var cap: CapitalShip = CapitalShip.create(type, faction, display_name, rest)
	assert_not_null(cap, "%s is generated (scripts/gen_assets.sh)" % type)
	if cap == null:
		return null
	var basis: Basis = main.ship.global_basis
	main.world.spawn(cap, main.world.to_universe(main.ship.global_position - basis.z * ahead_m), basis)
	cap.set_course(-basis.z, rest)
	return cap


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute_tokens(line.split(" ", false))


func _blow(cap: CapitalShip, section: String) -> void:
	assert_true(_run("capital focus %s" % String(cap.name)).ok)
	assert_true(_run("capital damage %s %.0f" % [section, cap.damage.sections[section].max_hp * 2.0]).ok)


func _wrecks() -> CapitalWrecks:
	return CapitalWrecks.of(main.world)


func _playing_of(label: String) -> CapitalBreakup:
	for b: CapitalBreakup in _wrecks().playing():
		if b.label == label:
			return b
	return null


func _raider_at(at: Vector3) -> Combatant:
	var before: Array[Combatant] = main.ships.alive(ShipPool.DEFAULT_TYPE).duplicate()
	assert_true(DebugConsole.registry.execute("spawn raider idle 900")[0].ok)
	for c: Combatant in main.ships.alive(ShipPool.DEFAULT_TYPE):
		if not before.has(c):
			c.ship.global_transform = Transform3D(main.ship.global_basis, at)
			c.ship.linear_velocity = main.world.rest_velocity()
			c.ship.angular_velocity = Vector3.ZERO
			return c
	return null


func test_a_magazine_blowing_plays_the_plan_outward_with_the_reactor_last() -> void:
	var cap: CapitalShip = _spawn(&"ea_omega", "EAS Agamemnon", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	var deaths: Array[HitInfo] = []
	main.director.capital_destroyed.connect(func(_c: CapitalBody, info: HitInfo) -> void: deaths.append(info))
	var started: int = BlastResolver.blasts
	_blow(cap, "magazine")
	assert_eq(deaths.size(), 1, "destroyed")
	assert_not_null(_wrecks(), "the world's wrecks")
	var b: CapitalBreakup = _playing_of("EAS Agamemnon")
	assert_not_null(b, "its break-up plays")
	if b == null:
		return
	var sources: Array[String] = []
	_wrecks().blast_set_off.connect(func(_at: Vector3, spec: BlastSpec, _b: CapitalBreakup) -> void: sources.append(String(spec.source)))
	assert_eq(b.names[b.plan.order[0]], "magazine", "the magazine went first")
	assert_eq(b.blasts, 1, "its blast at once")
	assert_eq(BlastResolver.blasts - started, 1, "landed in the death's tick")
	assert_almost_eq(deaths[0].blast_energy_j, b.first_spec.energy_j(), 1.0, "the death carries the magazine's blast")
	assert_eq(b.names[b.plan.order[b.plan.order.size() - 1]], "reactor", "the reactor goes last")
	var bodies: Array = _wrecks().bodies_of(b)
	assert_eq(bodies.size(), b.names.size(), "a chunk a section")
	for i: int in bodies.size():
		assert_eq((bodies[i] as CapitalChunk).is_held(), b.parts[i].leaves_s > 0.0, "%s: held until it may leave" % b.names[i])
	var t0: float = SimClock.now()
	await _fly(b.plan.span_s() + 1.0, func() -> bool: return b.wreck.finished())
	assert_true(b.wreck.finished(), "every section let go")
	assert_almost_eq(SimClock.now() - t0, b.plan.span_s(), 0.1, "on the plan's time")
	var expected: int = 0
	for kind: String in b.plan.blast_kind:
		expected += 1 if kind != "" else 0
	assert_eq(b.blasts, expected, "a blast a section")
	assert_eq(sources.size(), expected - 1, "the secondary blasts, one by one")
	assert_true(sources[sources.size() - 1].contains("reactor"), "the reactor's blast last (%s)" % sources[sources.size() - 1])


func test_its_secondary_blasts_hurt_what_is_near_later() -> void:
	var cap: CapitalShip = _spawn(&"ea_omega", "EAS Agamemnon", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	# A raider 400 m off the stern: past the magazine's reach, inside the reactor's.
	var stern: Vector3 = cap.global_transform * Vector3(0.0, 0.0, cap.half_extents().z + 400.0)
	var raider: Combatant = _raider_at(stern)
	await wait_physics_frames(2)
	_blow(cap, "magazine")
	await wait_physics_frames(2)
	assert_false(raider.damageable.hull.destroyed, "the magazine's blast does not reach it")
	var b: CapitalBreakup = _playing_of("EAS Agamemnon")
	await _fly(b.plan.span_s() + 1.0, func() -> bool: return b.wreck.finished())
	assert_true(raider.damageable.hull.destroyed or raider.damageable.hull.fraction() < 1.0, "a later blast reaches it")


func test_the_chunks_fly_apart_on_their_own_motion_with_collision_and_stay() -> void:
	var cap: CapitalShip = _spawn(&"ea_omega", "EAS Agamemnon", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	_blow(cap, "fuel")
	var b: CapitalBreakup = _playing_of("EAS Agamemnon")
	var bodies: Array = _wrecks().bodies_of(b)
	var chunks: Array[CapitalChunk] = []
	for chunk: Variant in bodies:
		if chunk != null:
			chunks.append(chunk as CapitalChunk)
	assert_gt(chunks.size(), 6)
	var start: Array[float] = []
	for chunk: CapitalChunk in chunks:
		assert_gt(chunk.get_child_count(), 1, "%s: its mesh and its section's collision" % chunk.section)
		assert_eq(chunk.collision_layer, CollisionLayers.layer_of(&"held_wreck" if chunk.is_held() else &"capital"))
		assert_eq(chunk.linear_damp, 0.0, "no damping")
		start.append(chunk.global_position.distance_to(chunks[0].global_position))
		for other: CapitalChunk in chunks:
			if other != chunk:
				assert_true(chunk.get_collision_exceptions().has(other), "sisters never collide")
	await _fly(b.plan.span_s() + 3.0)
	for i: int in chunks.size():
		assert_true(is_instance_valid(chunks[i]), "it stays as wreckage")
		assert_false(chunks[i].is_held(), "loose")
		assert_false(chunks[i].freeze, "on its own motion")
		assert_eq(chunks[i].collision_layer, CollisionLayers.layer_of(&"capital"), "and in the way of warships")
	var apart: int = 0
	for i: int in range(1, chunks.size()):
		apart += 1 if chunks[i].global_position.distance_to(chunks[0].global_position) > start[i] + 1.0 else 0
	assert_gt(apart, chunks.size() / 2, "they drift apart")


func test_the_pieces_keep_their_way_when_the_world_frame_takes_a_speed() -> void:
	var cap: CapitalShip = _spawn(&"ea_omega", "EAS Agamemnon", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	_blow(cap, "fuel")
	var b: CapitalBreakup = _playing_of("EAS Agamemnon")
	main.world.auto_boost_speed_mps = 0.0
	await _fly(b.plan.span_s() * 0.5)
	var held: int = _chunks_of(b).filter(func(c: CapitalChunk) -> bool: return c.is_held()).size()
	assert_between(held, 1, _chunks_of(b).size() - 1, "some are loose, some still held")
	for dv: Vector3 in [Vector3(900.0, -200.0, 500.0), Vector3(-300.0, 0.0, 800.0)]:
		await get_tree().process_frame  # after a tick: there the held wreck and the bodies are of the same instant
		var from_s: float = SimClock.now()
		var loose: Array[CapitalChunk] = _chunks_of(b).filter(func(c: CapitalChunk) -> bool: return not c.is_held())
		var from: Array[PackedFloat64Array] = [_way(b.wreck.origin, b.wreck.velocity)]
		for chunk: CapitalChunk in loose:
			from.append(_way(chunk.global_position, chunk.linear_velocity))
		main.world.boost(dv)
		await wait_physics_frames(30)
		await get_tree().process_frame
		var seconds: float = SimClock.now() - from_s
		var now: Array[PackedFloat64Array] = [_way(b.wreck.origin, b.wreck.velocity)]
		for chunk: CapitalChunk in loose:
			now.append(_way(chunk.global_position, chunk.linear_velocity))
		var off_m: float = 0.0
		for k: int in from.size():
			for axis: int in 3:
				off_m = maxf(off_m, absf(now[k][axis] - from[k][axis] - from[k][axis + 3] * seconds))
		assert_lt(off_m, 1.0, "the wreck and its %d loose pieces fly on as before" % loose.size())
		for chunk: CapitalChunk in _chunks_of(b):
			if chunk.is_held():
				var part: CapitalWreckPart = b.parts[_wrecks().bodies_of(b).find(chunk)]
				assert_almost_eq(chunk.global_position, b.held_at(part).origin, Vector3.ONE * 0.5, "%s is still on the wreck" % chunk.section)


# Where something at `at` that flies at `velocity` (both of the World) is against the anchor and how fast it goes there.
func _way(at: Vector3, velocity: Vector3) -> PackedFloat64Array:
	var u: UniversePos = main.world.to_universe(at)
	var frame: PackedFloat64Array = main.world.origin_velocity
	return PackedFloat64Array([u.x, u.y, u.z, velocity.x + frame[0], velocity.y + frame[1], velocity.z + frame[2]])


func test_a_death_in_the_tier_plays_its_blasts_with_no_bodies() -> void:
	Settings.set_value(&"tier_radius_m", 10000.0)
	var cap: CapitalShip = _spawn(&"ea_omega", "EAS Achilles", 15000.0)
	if cap == null:
		return
	await _fly(1.0, func() -> bool: return cap.is_tier_parked())
	assert_true(cap.is_tier_parked(), "(15 km: a tier row)")
	assert_true(cap.damageable.kill())
	var b: CapitalBreakup = _playing_of("EAS Achilles")
	assert_not_null(b)
	if b == null:
		return
	assert_true(_wrecks().bodies_of(b).is_empty(), "no bodies far away")
	assert_eq(b.names[b.plan.order[0]], "reactor", "a console kill blows from the reactor, as M10-T09's death does")
	await _fly(b.plan.span_s() + 1.0, func() -> bool: return b.wreck.finished())
	assert_gt(b.blasts, 5, "its blasts still land")


func test_a_vorlon_ship_explodes_in_one_blast() -> void:
	var cap: CapitalShip = _spawn(&"ea_omega", "Vorlon test", 6000.0, &"vorlons")
	if cap == null:
		return
	await wait_physics_frames(3)
	assert_true(cap.scuttle())
	await wait_physics_frames(3)
	var b: CapitalBreakup = _playing_of("Vorlon test")
	assert_not_null(b, "it blew")
	if b == null:
		return
	await _fly(b.plan.span_s() + 0.5, func() -> bool: return b.wreck.finished())
	assert_eq(b.blasts, 1, "one blast, the ancients' row")
	assert_true(String(b.first_spec.source).begins_with("ancients"), b.first_spec.source)


func test_a_hyperion_breaks_up_too() -> void:
	var cap: CapitalShip = _spawn(&"ea_hyperion", "EAS Hyperion", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	_blow(cap, "magazine")
	var b: CapitalBreakup = _playing_of("EAS Hyperion")
	assert_not_null(b)
	if b == null:
		return
	assert_eq(_wrecks().bodies_of(b).size(), b.names.size() + 4, "each side's three bay frames fly on their own")
	await _fly(b.plan.span_s() + 1.0, func() -> bool: return b.wreck.finished())
	assert_eq(b.names[b.plan.order[b.plan.order.size() - 1]], "reactor")
	assert_gt(b.blasts, 5)


func test_the_console_lists_and_clears_the_wrecks() -> void:
	var cap: CapitalShip = _spawn(&"ea_omega", "EAS Agamemnon", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	_blow(cap, "magazine")
	var listed: ConsoleResult = _run("wrecks")
	assert_true(listed.ok)
	assert_string_contains("\n".join(listed.lines), "EAS Agamemnon")
	assert_gt(int(str(DebugConsole.registry.read("breakups.chunks").get("value"))), 6)
	assert_true(_run("wrecks clear").ok)
	assert_eq(_wrecks().chunk_count(), 0)
	assert_eq(str(DebugConsole.registry.read("breakups.playing").get("value")), "1", "the plan plays on with no bodies")


func _chunks_of(b: CapitalBreakup) -> Array[CapitalChunk]:
	var out: Array[CapitalChunk] = []
	for chunk: Variant in _wrecks().bodies_of(b):
		if chunk != null:
			out.append(chunk as CapitalChunk)
	return out


# The glow strengths drawn on `node`'s surfaces, summed (the ones its own copies carry, else the shared ones).
func _glow(node: MeshInstance3D) -> float:
	var sum: float = 0.0
	for i: int in node.mesh.get_surface_count():
		var energies: Dictionary = CapitalHulkLights._energies(node.get_active_material(i))
		for key: StringName in energies:
			sum += float(energies[key])
	return sum


func test_a_chunk_cut_open_has_an_inside_of_torn_metal() -> void:
	var ship: CapitalShip = _spawn(&"ea_omega", "EAS Hector", 6000.0)
	if ship == null:
		return
	var mesh: Mesh = ship.chunk_mesh("bridge")
	assert_not_null(mesh)
	if mesh == null:
		return
	var torn: int = 0
	for i: int in mesh.get_surface_count():
		var material: Material = mesh.surface_get_material(i)
		if material != TornMetalMaterial.shared():
			assert_false(TornMetalMaterial.wants(material.resource_name), "a torn surface never keeps the importer's material")
			continue
		torn += 1
		assert_ne(mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_TEX_UV, 0, "its UV tells the lip from the wall")
	assert_eq(torn, 1, "one surface of torn metal")


func test_no_shadow_or_vorlon_hull_leaves_debris_and_every_other_hull_does() -> void:
	for type: StringName in ShipCatalog.types():
		var ancient: bool = ShipCatalog.faction_for(type) in [&"shadows", &"vorlons"]
		assert_eq(CapitalData.leaves_pieces(type), not ancient, String(type))
	for type: StringName in [&"vorlon_heavy_cruiser", &"vorlon_destroyer"]:
		var ship: CapitalShip = _spawn(type, "Lost %s" % type, 9000.0)
		if ship == null:
			return
		await wait_physics_frames(2)
		ship.damageable.kill()
		var lost: CapitalBreakup = _playing_of("Lost %s" % type)
		assert_not_null(lost)
		if lost == null:
			return
		await _fly(lost.plan.span_s() + 1.5)
		assert_eq(main.world.find_children("*", "CapitalChunk", true, false).size(), 0, "%s: nothing is left of it" % type)


func test_a_blown_up_ships_chunks_are_dark_and_its_sisters_stay_lit() -> void:
	# Hulls whose lights are of different kinds: windows and floods, an organic hull's, a skin's lit drive faces.
	for type: StringName in [&"ea_omega", &"minbari_sharlin", &"drakh_carrier"]:
		var ship: CapitalShip = _spawn(type, "Lost %s" % type, 6000.0)
		var sister: CapitalShip = _spawn(type, "Sister %s" % type, 60000.0)
		if ship == null or sister == null:
			return
		await wait_physics_frames(2)
		var before: float = _glow_under(sister.hull_piece)
		assert_gt(_glow_under(ship.hull_piece), 0.0, "%s is lit while it lives" % type)
		ship.damageable.kill()
		var lost: CapitalBreakup = _playing_of("Lost %s" % type)
		assert_not_null(lost)
		if lost == null:
			return
		var could: float = 0.0
		for chunk: CapitalChunk in _chunks_of(lost):
			assert_eq(_glow_under(chunk), 0.0, "%s %s: no glow left" % [type, chunk.section])
			for node: Node in chunk.find_children("*", "MeshInstance3D", true, false):
				for i: int in (node as MeshInstance3D).mesh.get_surface_count():
					for energy: Variant in CapitalHulkLights._energies((node as MeshInstance3D).mesh.surface_get_material(i)).values():
						could += float(energy)
		assert_gt(could, 0.0, "%s: its chunks had glowing surfaces to put out" % type)
		assert_eq(_glow_under(sister.hull_piece), before, "%s: the sister's materials are left alone" % type)


# The glow of every mesh under `root`.
func _glow_under(root: Node) -> float:
	var sum: float = 0.0
	for node: Node in root.find_children("*", "MeshInstance3D", true, false):
		if (node as MeshInstance3D).mesh != null:
			sum += _glow(node as MeshInstance3D)
	return sum


func test_a_band_chunk_lays_out_its_bars_in_its_pieces_frame() -> void:
	var cap: CapitalShip = _spawn(&"ea_asimov", "Asimov test", 8000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	cap.damageable.kill()
	var b: CapitalBreakup = _playing_of("Asimov test")
	assert_not_null(b)
	if b == null:
		return
	var band: Dictionary = (MeshAssets.read_manifest("ea_asimov").get("pieces", {}) as Dictionary).get("band", {})
	var band_box := AABB(_vec(band.get("aabb_min")), _vec(band.get("aabb_max")) - _vec(band.get("aabb_min")))
	var habitat: CapitalChunk = null
	for chunk: CapitalChunk in _chunks_of(b):
		if chunk.section == "habitat":
			habitat = chunk
	assert_not_null(habitat, "the band's section comes apart as a chunk")
	if habitat == null or habitat.mesh_instance == null:
		return
	# Moved by their offsets, its fragments' meshes lie where the band does in its own frame: the bars' sphere about its origin.
	var placed := AABB()
	for chunk: CapitalChunk in _chunks_of(b):
		if chunk.section != "habitat":
			continue
		var offset: Variant = chunk.mesh_instance.get_instance_shader_parameter(CapitalChunk.PIECE_OFFSET)
		assert_true(offset is Vector3 and (offset as Vector3).length() > 1.0, "the chunk's mesh is told where its piece's origin is")
		if not offset is Vector3:
			return
		var mine: AABB = chunk.mesh_instance.mesh.get_aabb()
		mine.position += offset as Vector3
		placed = mine if placed.size == Vector3.ZERO else placed.merge(mine)
	assert_almost_eq(placed.get_center().x, band_box.get_center().x, 1.0)
	assert_almost_eq(placed.get_center().y, band_box.get_center().y, 1.0)
	assert_almost_eq(placed.position.z, band_box.position.z, 2.0, "the band's fore rim, but for the torn lip")
	assert_almost_eq(placed.end.z, band_box.end.z, 2.0, "the band's aft rim, but for the torn lip")
	var barred: int = 0
	for i: int in habitat.mesh_instance.mesh.get_surface_count():
		var material: ShaderMaterial = habitat.mesh_instance.get_active_material(i) as ShaderMaterial
		if material == TornMetalMaterial.of("ea_asimov"):
			continue
		if material != null and float(material.get_shader_parameter(&"bar_radius")) > 0.0:
			barred += 1
			assert_true(material.shader.code.contains("piece_offset"), "its shader reads the offset")
	assert_gt(barred, 0, "the chunk is drawn with the band's barred material")


func test_a_shell_comes_apart_in_fragments_that_part_from_each_other() -> void:
	var cap: CapitalShip = _spawn(&"ea_asimov", "Asimov test", 8000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	cap.damageable.kill()
	var b: CapitalBreakup = _playing_of("Asimov test")
	var shell: Array[CapitalChunk] = _of_section(b, "habitat")
	assert_eq(shell.size(), 4, "the turning band's shell")
	if shell.size() != 4:
		return
	var whole: float = cap.mass * float((cap.sections.by_name["habitat"] as Dictionary)["hull_share"])
	var mass: float = 0.0
	var shapes: int = 0
	for chunk: CapitalChunk in shell:
		assert_true(chunk.is_held(), "held together with the wreck")
		mass += chunk.mass
		shapes += chunk.find_children("*", "CollisionShape3D", false, false).size()
	assert_almost_eq(mass / whole, 1.0, 1e-3, "they share the section's mass")
	assert_eq(shapes, _shape_count(cap, "habitat"), "and its collision, each shape once")
	var index: int = b.names.find("habitat")
	await _fly(b.plan.release_s[index] + 1.0, func() -> bool: return b.wreck.is_released(index))
	await wait_physics_frames(2)
	for chunk: CapitalChunk in shell:
		assert_false(chunk.is_held(), "they let go at once")
	var apart: Array[float] = _distances(shell)
	await _fly(6.0)
	var later: Array[float] = _distances(shell)
	for i: int in apart.size():
		assert_gt(later[i], apart[i] + 1.0, "pair %d parts" % i)


func test_the_rods_in_the_mining_transports_sphere_go_with_its_fragments() -> void:
	var cap: CapitalShip = _spawn(&"ea_mining_transport", "Mining test", 8000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	cap.damageable.kill()
	var b: CapitalBreakup = _playing_of("Mining test")
	assert_eq(_of_section(b, "pins").size(), 0, "no body of their own")
	assert_eq(_of_section(b, "sphere_fore").size() + _of_section(b, "sphere_aft").size(), 4, "the sphere in four")
	var pins: int = b.names.find("pins")
	assert_eq(b.carried_by[pins], b.names.find("sphere_aft"))
	assert_eq(b.plan.blast_kind[pins], "", "and no blast where they were")
	var pictures: int = 0
	var shapes: int = 0
	for chunk: CapitalChunk in _of_section(b, "sphere_aft"):
		shapes += chunk.find_children("*", "CollisionShape3D", false, false).size()
		for picture: Node in chunk.find_children("*", "MeshInstance3D", false, false):
			if picture == chunk.mesh_instance:
				continue
			pictures += 1
			var at: Vector3 = (picture as MeshInstance3D).transform * (picture as MeshInstance3D).mesh.get_aabb().get_center()
			assert_true(chunk.box.grow(5.0).has_point(at), "the rods stand in the fragment that carries them")
	assert_eq(pictures, 2, "some in each half")
	assert_eq(shapes, _shape_count(cap, "sphere_aft") + _shape_count(cap, "pins"))
	await _fly(b.plan.span_s() + 1.0, func() -> bool: return b.wreck.finished())
	assert_true(b.wreck.finished())


func test_what_moved_to_a_neighbor_flies_with_it() -> void:
	var cap: CapitalShip = _spawn(&"ea_nova", "Nova test", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	cap.damageable.kill()
	var b: CapitalBreakup = _playing_of("Nova test")
	var shapes: int = 0
	for chunk: CapitalChunk in _chunks_of(b):
		shapes += chunk.find_children("*", "CollisionShape3D", false, false).size()
	var all: int = 0
	for section: String in b.names:
		all += _shape_count(cap, section)
	for pair: CapitalGunPair in cap.gun_pairs:
		all += (pair.remains()["shapes"] as Array).size()
	var chunk_shapes: Dictionary = {}
	var halves: int = 0
	for raw: Dictionary in cap.hardpoints()["chunks"]:
		chunk_shapes[raw["name"]] = raw["shapes"]
		halves += (raw.get("cut", []) as Array).size()
	assert_gt(halves, 0, "the tear goes through some")
	assert_eq(shapes, all + halves / 2, "every shape is on one chunk, one the tear parts by half on two")
	assert_true((chunk_shapes["bow"] as Dictionary).has("bridge"), "the bow takes the plates of the bridge that stand on it")


func test_the_wrecks_of_five_colored_hulls_are_tinted() -> void:
	for id: String in ["minbari_sharlin", "isa_whitestar", "brakiri_avioki", "narn_gquan", "drakh_carrier"]:
		assert_ne(TornMetalMaterial.of(id), TornMetalMaterial.shared(), id + ": its own metal, not the gray")


func test_a_hulls_torn_metal_has_its_own_tint() -> void:
	var sharlin: CapitalShip = _spawn(&"minbari_sharlin", "Sharlin test", 6000.0, &"minbari")
	if sharlin == null:
		return
	assert_same(TornMetalMaterial.of("ea_omega"), TornMetalMaterial.shared(), "gray for a hull with no tint")
	var blue: ShaderMaterial = TornMetalMaterial.of("minbari_sharlin")
	assert_ne(blue, TornMetalMaterial.shared())
	var wall: Color = blue.get_shader_parameter(&"burnt")
	assert_gt(wall.b, 1.8 * wall.r, "blue")
	assert_lt(wall.get_luminance(), 0.25, "and dark")
	var found: int = 0
	var mesh: Mesh = sharlin.chunk_mesh("core")
	for i: int in mesh.get_surface_count():
		found += 1 if mesh.surface_get_material(i) == blue else 0
	assert_eq(found, 1, "its pieces wear it")


func _of_section(b: CapitalBreakup, section: String) -> Array[CapitalChunk]:
	return _chunks_of(b).filter(func(chunk: CapitalChunk) -> bool: return chunk.section == section)


func _shape_count(cap: CapitalShip, section: String) -> int:
	for entry: Dictionary in cap.sections.pieces:
		if str(entry["name"]) == section:
			return (entry["shapes"] as Array).size()
	return 0


static func _distances(chunks: Array[CapitalChunk]) -> Array[float]:
	var out: Array[float] = []
	for i: int in chunks.size():
		for k: int in range(i + 1, chunks.size()):
			out.append(chunks[i].global_position.distance_to(chunks[k].global_position))
	return out


static func _vec(row: Variant) -> Vector3:
	return Vector3(float(row[0]), float(row[1]), float(row[2])) if row is Array and (row as Array).size() == 3 else Vector3.ZERO


func test_a_ship_that_dies_turning_lets_every_piece_go_in_the_end() -> void:
	var cap: CapitalShip = _spawn(&"raider_strike_carrier", "Turning test", 6000.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	cap.angular_velocity = Vector3(0.0, deg_to_rad(18.0), 0.0)
	cap.damageable.kill()
	var b: CapitalBreakup = _playing_of("Turning test")
	var turned: float = b.wreck.spin.length()
	assert_almost_eq(rad_to_deg(turned), 18.0, 1.0, "it turns as the ship did")
	await _fly(b.plan.span_s() + 1.0)
	assert_true(_chunks_of(b).any(func(chunk: CapitalChunk) -> bool: return chunk.is_held()), "carried round after its last blast")
	await _fly(60.0, func() -> bool: return not _wrecks().playing().has(b))
	assert_false(_wrecks().playing().has(b), "it ends")
	for chunk: CapitalChunk in _chunks_of(b):
		assert_false(chunk.is_held(), "%s flies free" % chunk.section)
	assert_lt(b.wreck.spin.length(), 0.8 * turned, "the wreck turns slower with its pieces further out")
