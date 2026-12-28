extends GutTest
## The Earth asteroid base (185 m) and the mining colony on the same rock, in the real main scene on their generated assets: both are moored
## stations with their own guns; a Starfury flies in at one end of each of the base's five bays and out at the other, and the colony's are
## rock; shots and rams meet the hull and nothing beside it; pilots fly round it; an attacker is answered from the guns' side of the rock;
## the far mesh takes over; and both use one set of the rock's maps.

const BASE: StringName = &"ea_asteroid_base"
const COLONY: StringName = &"ea_asteroid_colony"
const GUNS: Dictionary = {BASE: ["ea_pulse_medium", 6], COLONY: ["civil_turret_light", 4]}
## The bays' middles across and up, m, in the station's frame, and how far over it a craft flies: the shuttle doors' hinge stands in the
## middle bay's floor.
const BAYS: Array[Vector2] = [Vector2(-34.7, -30.86), Vector2(3.03, -30.86), Vector2(40.96, -30.86), Vector2(-17.5, -14.25), Vector2(19.4, -14.25)]
const RISE_M: float = 1.1
const FAR_M: float = 60000.0  # off the player and Babylon 5
const SPEED_UP: float = 4.0
const STARFURY: String = "res://assets/ships/starfury_aurora.tres"

var main: Main
var _rate: int = 60
var _scale: float = 1.0
var _steps: int = 8


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
	_rate = Engine.physics_ticks_per_second
	_scale = Engine.time_scale
	_steps = Engine.max_physics_steps_per_frame
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.scenario_seed = 3
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_pace(1.0)
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()


func _pace(speed_up: float) -> void:
	Engine.physics_ticks_per_second = _rate if speed_up == 1.0 else roundi(60.0 * speed_up)
	Engine.time_scale = _scale if speed_up == 1.0 else speed_up
	Engine.max_physics_steps_per_frame = maxi(_steps, roundi(speed_up))


func _fly(seconds: float, done: Callable = Callable()) -> void:
	_pace(SPEED_UP)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_pace(1.0)


func _post(type: StringName, at := Vector3(0.0, FAR_M, 0.0)) -> CapitalShip:
	var post: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, "OUTPOST", main.world.rest_velocity())
	assert_not_null(post, "%s is generated (scripts/gen_assets.sh)" % type)
	if post != null:
		main.world.spawn(post, main.world.to_universe(at))
		await wait_physics_frames(3)
	return post


# A Starfury at `at` flying `velocity` against the station, both in its frame, its own pilot off; what it touches goes into `met`.
func _craft(post: CapitalShip, at: Vector3, velocity: Vector3, met: Array[Node], ai: bool = false) -> Combatant:
	var c: Combatant = ShipAssembly.build(load(STARFURY) as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "Passer",
		ShipAssembly.OPT_FORCE_ASSIST: ai,
		ShipAssembly.OPT_AI: ai,
	})
	main.world.spawn(c.ship, main.world.to_universe(post.to_global(at)), post.global_basis * Basis.looking_at(velocity.normalized(), Vector3.UP))
	c.ship.linear_velocity = main.world.anchored_velocity() + post.global_basis * velocity
	c.ship.contact_monitor = true
	c.ship.max_contacts_reported = 4
	c.ship.body_entered.connect(func(body: Node) -> void: met.append(body))
	return c


# Whether `body` is the station's: its buildings, or a piece of it such as the rock.
func _is_its_own(body: Object, post: CapitalShip) -> bool:
	return body == post or post.rotors.has(body)


func _ray(post: CapitalShip, from: Vector3, to: Vector3) -> Variant:
	var found: Dictionary = post.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(post.to_global(from), post.to_global(to)))
	return post.to_local(found["position"]) if _is_its_own(found.get("collider"), post) else null


# A raider's bolt from `from` flying `way`, in the station's frame.
func _bolt(post: CapitalShip, from: Vector3, way: Vector3) -> void:
	var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	main.projectiles.add_child(bolt)
	bolt.configure(WeaponSpec.new())
	bolt.faction = Factions.RAIDERS
	bolt.launch(post.to_global(from), main.world.anchored_velocity() + post.global_basis * way.normalized() * 900.0, SimClock.now())


func test_both_forms_are_moored_stations_with_their_own_guns() -> void:
	for type: StringName in [BASE, COLONY]:
		var post: CapitalShip = await _post(type, Vector3(3000.0 if type == BASE else -3000.0, FAR_M, 0.0))
		if post == null:
			return
		assert_not_null(post.mooring, type)
		assert_eq([post.faction, post.capital_class], [&"earth_alliance", &"station"])
		assert_eq(post.spec.hull_max, float(CapitalData.hull_entry(String(type))["hull"]))
		var mounts: Array = CapitalGunMounts.of_hardpoints(post.hardpoints(), type)
		assert_eq(mounts.map(func(m: Dictionary) -> String: return str(m["weapon"])).count(GUNS[type][0]), GUNS[type][1], type)
		assert_eq(mounts.size(), GUNS[type][1])
		assert_false(post.can_open_jump_point())
		assert_false(FreeFlightShips.has(type), "nobody flies it")


func test_the_console_puts_either_into_free_flight() -> void:
	for type: StringName in [BASE, COLONY]:
		var said: String = str(DebugConsole.registry.execute("capital spawn %s 3000" % type).map(func(r: ConsoleResult) -> Variant: return r.lines))
		await wait_physics_frames(3)
		var posts: Array = get_tree().get_nodes_in_group(Mooring.GROUP).filter(func(m: Mooring) -> bool: return m.ship.type_id == type)
		assert_eq(posts.size(), 1, said)


func test_a_starfury_flies_through_every_bay_of_the_base() -> void:
	var post: CapitalShip = await _post(BASE)
	if post == null:
		return
	for bay: Vector2 in BAYS:
		for way: float in [1.0, -1.0]:
			var met: Array[Node] = []
			var c: Combatant = _craft(post, Vector3(bay.x, bay.y + RISE_M, -110.0 * way), Vector3(0.0, 0.0, 60.0 * way), met)
			await _fly(3.8)
			assert_eq(met, [] as Array[Node], "bay %s" % bay)
			assert_gt(post.to_local(c.ship.global_position).z * way, 90.0, "out at the other end of bay %s" % bay)
			c.ship.queue_free()


func test_rays_and_shots_meet_the_hull_and_pass_the_open_bays_and_the_space_beside_it() -> void:
	var post: CapitalShip = await _post(BASE)
	if post == null:
		return
	for bay: Vector2 in BAYS:
		assert_null(_ray(post, Vector3(bay.x, bay.y + RISE_M, -300.0), Vector3(bay.x, bay.y + RISE_M, 300.0)), "bay %s is open" % bay)
	assert_true(_ray(post, Vector3(0.0, 10.0, -300.0), Vector3(0.0, 10.0, 300.0)) is Vector3, "the rock over the bays")
	assert_true(_ray(post, Vector3(10.0, 300.0, -14.0), Vector3(10.0, 0.0, -14.0)) is Vector3, "the top tower")
	for beside: Vector3 in [Vector3(105.0, 0.0, 0.0), Vector3(-105.0, 0.0, 0.0), Vector3(60.0, 70.0, 0.0), Vector3(-60.0, 70.0, 0.0), Vector3(0.0, -95.0, 0.0)]:
		assert_null(_ray(post, beside - Vector3(0.0, 0.0, 300.0), beside + Vector3(0.0, 0.0, 300.0)), "nothing at %s" % beside)
	_bolt(post, Vector3(BAYS[0].x, BAYS[0].y + RISE_M, -200.0), Vector3.BACK)
	_bolt(post, Vector3(105.0, 0.0, -200.0), Vector3.BACK)
	await _fly(1.0)
	assert_eq(post.damage.hull_fraction(), 1.0, "shots through a bay and past the rock")
	_bolt(post, Vector3(0.0, 10.0, -200.0), Vector3.BACK)
	await _fly(1.0)
	assert_lt(post.damage.hull_fraction(), 1.0, "a shot at the rock")


func test_the_colonys_bays_are_rock() -> void:
	var post: CapitalShip = await _post(COLONY)
	if post == null:
		return
	for bay: Vector2 in BAYS:
		for way: float in [1.0, -1.0]:
			var hit: Variant = _ray(post, Vector3(bay.x, bay.y, -300.0 * way), Vector3(bay.x, bay.y, 300.0 * way))
			assert_true(hit is Vector3 and absf((hit as Vector3).z) > 20.0, "bay %s is shut at its mouth: %s" % [bay, hit])


func test_a_starfury_that_rams_the_rock_is_stopped_by_it() -> void:
	var post: CapitalShip = await _post(BASE)
	if post == null:
		return
	var met: Array[Node] = []
	var c: Combatant = _craft(post, Vector3(-40.0, 25.0, -160.0), Vector3(0.0, 0.0, 60.0), met)
	var at: UniversePos = main.world.to_universe(post.global_position)
	await _fly(4.0)
	assert_true(met.any(_is_its_own.bind(post)), "it met the rock")
	assert_true(not is_instance_valid(c.ship) or post.to_local(c.ship.global_position).z < 0.0, "and did not come through")
	assert_almost_eq(at.offset_to(main.world.to_universe(post.global_position)).length(), 0.0, 1.0, "the base stays where it is")


func test_a_pilot_flies_round_it() -> void:
	var post: CapitalShip = await _post(BASE)
	if post == null:
		return
	var met: Array[Node] = []
	var from := Vector3(0.0, 5.0, -1500.0)
	var c: Combatant = _craft(post, from, Vector3(0.0, 0.0, 120.0), met, true)
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury",
			"patrol": {"cruise_mps": 120.0, "waypoints": [[0.0, 0.0, 3500.0], [0.0, 0.0, 7000.0]]}}, main.world.to_universe(c.ship.global_position), 7)
	assert_true(made["ok"], made["error"])
	c.driver.brain = made["brain"]
	await _fly(45.0, func() -> bool: return post.to_local(c.ship.global_position).z > 400.0)
	assert_gt(post.to_local(c.ship.global_position).z, 400.0, "it went by the base")
	assert_eq(met, [] as Array[Node], "and touched nothing")


func test_its_guns_answer_an_attacker_and_never_hit_its_own_rock() -> void:
	for type: StringName in [BASE, COLONY]:
		var post: CapitalShip = await _post(type, Vector3(4000.0 if type == BASE else -4000.0, FAR_M, 0.0))
		if post == null:
			return
		var visitor: CapitalShip = CapitalShip.create(&"ea_omega", Factions.RAIDERS, "VISITOR", main.world.rest_velocity())
		main.world.spawn(visitor, main.world.to_universe(post.to_global(Vector3(150.0, 700.0, -900.0))))
		visitor.set_course(-visitor.global_basis.z, main.world.rest_velocity())
		CapitalBeams.of(main.world).hold(visitor, true)
		CapitalGuns.of(main.world).hold(visitor, true)
		CapitalGuns.of(main.world).hold_interceptors(visitor, true)
		await _fly(4.0)
		assert_eq(visitor.damage.hull_fraction(), 1.0, "%s never fires first" % type)
		SimCore.current().core.note_attackers(PackedInt64Array([post.get_instance_id()]), PackedInt64Array([visitor.get_instance_id()]), SimClock.now())
		await _fly(20.0, func() -> bool: return visitor.damage.hull_fraction() < 1.0)
		assert_lt(visitor.damage.hull_fraction(), 1.0, "%s answers" % type)
		assert_eq(post.damage.hull_fraction(), 1.0, "%s: its own hull is untouched" % type)
		visitor.queue_free()
		SimCore.current().core.set_grid_free(Factions.EARTH_ALLIANCE, &"", false)  # the two share the leave to fire


func test_every_piece_has_a_far_mesh_and_both_forms_use_one_set_of_rock_maps() -> void:
	var rocks: Array[Resource] = []
	for type: StringName in [BASE, COLONY]:
		var post: CapitalShip = await _post(type, Vector3(3000.0 if type == BASE else -3000.0, FAR_M, 0.0))
		if post == null:
			return
		assert_not_null(post.hull_piece.far_node, type)
		for rotor: CapitalRotor in post.rotors:
			if rotor is CapitalGunPair:
				continue
			var piece := rotor.visual_pivot.get_child(0) as RenderPiece
			assert_not_null(piece.far_node, "%s %s" % [type, rotor.piece_name])
			assert_eq(rotor.spin_rad_s, 0.0, "it stands still")
		var rock: Dictionary = MeshAssets.read_manifest(String(type))["pieces"]["rock"]["mesh"]["surfaces"][0]
		rocks.append(MeshAssets.map_at(ShipSpec.ASSET_ROOT.path_join(String(type)).path_join(String(rock["albedo"]))))
	assert_not_null(rocks[0])
	assert_same(rocks[0], rocks[1], "the card holds the rock's maps once")
