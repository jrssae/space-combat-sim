extends GutTest
## The Narn Jastat station (2 000 m, five blades round an open ring) in the real main scene, on its generated asset: the console puts it
## into play as a station that stays where it is; shots stop on its blades and its hub and pass through the ring's openings and between
## the blades; a pilot whose way leads through a blade flies round it, and one whose way leads between two of them flies on; far off it
## is drawn as its far mesh. Its ten mounts, each a twin cannon and a heavy laser, never fire first and answer an attacker on every side,
## and no shot of theirs touches its own hull or a ship docked at one of its ports.

const JASTAT: StringName = &"narn_jastat"
const TURN: float = TAU / 5.0  # from one blade to the next, round to port
const AHEAD_M: float = 20000.0
const SPEED_UP: float = 4.0
const CANNON: String = "narn_twin_particle"
const LASER: String = "narn_heavy_laser"
const TARGET: StringName = &"ea_omega"  # big enough to outlast the whole round
## Where an attacker stands, in the station's frame, m: off a blade's end and level with it, over the hub, under it, and off the gap
## between two blades, above and below.
const ROUND: Dictionary = {"off a blade's end": Vector3(0.0, 30.0, -3200.0), "over the hub": Vector3(200.0, 2600.0, 300.0), "under the hub": Vector3(-200.0, -2600.0, -300.0),
		"over a gap": Vector3(-1300.0, 900.0, -1800.0), "under a gap": Vector3(1300.0, -900.0, -1800.0)}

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
	main.raider_pool_size = 2
	add_child_autofree(main)
	await wait_physics_frames(2)
	DebugConsole.flags.invulnerable = true


func after_each() -> void:
	_normal_speed()
	DebugConsole.flags.invulnerable = false


func _normal_speed() -> void:
	Engine.physics_ticks_per_second = _rate
	Engine.time_scale = _scale
	Engine.max_physics_steps_per_frame = _steps


func _station() -> CapitalShip:
	var post: CapitalShip = CapitalShip.create(JASTAT, &"narn", "Jastat", main.world.rest_velocity())
	assert_not_null(post, "%s is generated (scripts/gen_assets.sh)" % JASTAT)
	if post != null:
		main.world.spawn(post, main.world.to_universe(main.ship.global_position - main.ship.global_basis.z * AHEAD_M), main.ship.global_basis)
		await wait_physics_frames(3)
	return post


## A place `out` from the hub's axis and `up` from the blades' middle plane, `turns` blades round to port of the one ahead, in its frame.
func _at(turns: float, out: float, up: float = 0.0) -> Vector3:
	return Vector3(0.0, up, -out).rotated(Vector3.UP, turns * TURN)


## The section each shot straight down on a place of the blades' plane lands on, "" where it flies through.
func _hits_from_above(post: CapitalShip, places: Array[Vector3]) -> Array[String]:
	var core: Object = SimCore.for_tree(get_tree()).core
	var out: Array[String] = []
	for place: Vector3 in places:
		var met: Array[String] = [""]
		var taken: Callable = func(info: HitInfo) -> void: met[0] = str(info.get_meta(CapitalShip.SECTION_META))
		post.damageable.hit_taken.connect(taken)
		var bolt: int = core.add_bolt(post.global_transform * (place + Vector3.UP * 500.0), TierDirector.flying_velocity(post) - post.global_basis.y * 3000.0,
				Factions.EARTH_ALLIANCE, 0, SimCore.KIND_BOLT, 0.4, 50.0, Color.WHITE, 255, 3.0, SimClock.now())
		core.set_bolt_hits(bolt, 200)
		await wait_physics_frames(24)
		post.damageable.hit_taken.disconnect(taken)
		out.append(met[0])
	return out


func _fly(seconds: float, done: Callable = Callable()) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps, roundi(SPEED_UP))
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_normal_speed()


## A ship at `at` in the station's frame that holds still and fires at nothing: a raider, or one of `side`.
func _visitor(post: CapitalShip, at: Vector3, type: StringName = TARGET, side: StringName = Factions.RAIDERS) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, side, "Visitor", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(post.to_global(at)))
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold_interceptors(cap, true)
	return cap


func _note_attack(post: CapitalShip, by: CapitalShip) -> void:
	SimCore.current().core.note_attackers(PackedInt64Array([post.get_instance_id()]), PackedInt64Array([by.get_instance_id()]), SimClock.now())


func test_the_console_puts_it_into_play_where_it_stays() -> void:
	var lines: String = str(DebugConsole.registry.execute("capital spawn %s 6000" % JASTAT).map(func(r: ConsoleResult) -> Variant: return r.lines))
	await wait_physics_frames(3)
	var posts: Array[Node] = get_tree().get_nodes_in_group(Mooring.GROUP)
	assert_eq(posts.size(), 1, lines)
	if posts.size() != 1:
		return
	var post: CapitalShip = (posts[0] as Mooring).ship
	assert_eq([post.type_id, post.capital_class], [JASTAT, &"station"])
	assert_false(FreeFlightShips.has(JASTAT), "nobody flies it")
	assert_eq(post.faction, &"narn")
	assert_eq(post.spec.hull_max, float(CapitalData.hull_entry(String(JASTAT))["hull"]), "the loadout's hull points")
	assert_eq(post.damage.sections.size(), 8, "the hub, the core, the ring and five blades take damage")
	assert_true(post.targetable.to_target_info().station, "a station to the sensors")
	var at: UniversePos = main.world.to_universe(post.global_position)
	post.apply_central_impulse(Vector3(1.0e12, 0.0, 0.0))
	await wait_physics_frames(30)
	assert_almost_eq(at.offset_to(main.world.to_universe(post.global_position)).length(), 0.0, 1.0, "nothing pushes it")


func test_shots_stop_on_blades_and_hub_and_pass_through_the_openings() -> void:
	var post: CapitalShip = await _station()
	if post == null:
		return
	var solid: Array[Vector3] = [Vector3.ZERO, _at(0.0, 700.0), _at(1.0, 450.0), _at(2.0, 900.0), _at(3.0, 700.0), _at(4.0, 600.0)]
	var hits: Array[String] = await _hits_from_above(post, solid)
	assert_eq(hits.slice(1), ["blade_ahead", "blade_port", "blade_port_aft", "blade_starboard_aft", "blade_starboard"] as Array[String])
	assert_true(hits[0] in ["hub", "core"], "the crown stops one: %s" % hits[0])
	var open: Array[Vector3] = []
	for k: int in 5:
		open.append(_at(k, 100.0))  # through the ring, before a blade's neck
		open.append(_at(k + 0.5, 300.0))  # between the ring and the link
		open.append(_at(k + 0.5, 700.0))  # between two blades
	assert_eq(await _hits_from_above(post, open), Array(open.map(func(_p: Vector3) -> String: return ""), TYPE_STRING, &"", null), "nothing stops these")


## A pilot at `from` bound for `to` (the station's frame), at `mps`.
func _pilot(post: CapitalShip, from: Vector3, to: Vector3, mps: float) -> Combatant:
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "Passer",
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	var at: Vector3 = post.global_transform * from
	var way: Vector3 = post.global_basis * (to - from)
	main.world.spawn(c.ship, main.world.to_universe(at), Basis.looking_at(way.normalized(), post.global_basis.z))
	c.ship.linear_velocity = main.world.rest_velocity() + way.normalized() * mps
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury",
			"patrol": {"cruise_mps": mps, "waypoints": [[way.x, way.y, way.z], [2.0 * way.x, 2.0 * way.y, 2.0 * way.z]]}}, main.world.to_universe(at), 7)
	assert_true(made["ok"], made["error"])
	c.driver.brain = made["brain"]
	return c


func test_a_pilot_flies_round_a_blade_and_straight_on_between_two() -> void:
	var post: CapitalShip = await _station()
	if post == null:
		return
	var core: Object = SimCore.for_tree(get_tree()).core
	for turns: float in [0.0, 0.5]:
		var middle: Vector3 = _at(turns, 760.0)
		var lean: Vector3 = Vector3(400.0, 1200.0, 0.0).rotated(Vector3.UP, turns * TURN)
		var c: Combatant = _pilot(post, middle + lean, middle - 2.5 * lean, 150.0)
		var met: Array[String] = []
		c.ship.contact_monitor = true
		c.ship.max_contacts_reported = 4
		c.ship.body_entered.connect(func(body: Node) -> void: met.append(String(body.name)))
		var seen: Dictionary = {"nearest": INF, "off": -1.0, "below": false}  # `off`: how far from its line it goes through the blades' level
		await _fly(60.0, func() -> bool:
			var local: Vector3 = post.to_local(c.ship.global_position)
			seen["nearest"] = minf(seen["nearest"], float(core.surface_distance(post.get_instance_id(), c.ship.global_position)))
			if local.y < 0.0 and seen["off"] < 0.0:
				seen["off"] = Vector2(local.x - middle.x, local.z - middle.z).length()
			seen["below"] = local.y < -500.0
			return seen["below"])
		assert_true(seen["below"], "it gets past at %.1f turns" % turns)
		assert_eq(met, [] as Array[String], "and touches nothing")
		assert_gt(seen["nearest"], 5.0, "clear of the hull")
		if turns == 0.0:
			assert_gt(seen["off"], 150.0, "it went round the blade")
		else:
			assert_lt(seen["off"], 150.0, "it had no reason to go round")
		c.ship.queue_free()
		await wait_physics_frames(2)


func test_far_off_its_hull_gives_way_to_the_far_mesh() -> void:
	var post: CapitalShip = await _station()
	if post == null:
		return
	var lod: Dictionary = MeshAssets.far_lod_of(JASTAT)
	assert_false(lod.is_empty(), "the manifest lists a far level")
	var far: MeshInstance3D = null
	var near_faces: int = 0
	for node: Node in post.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if is_equal_approx(mesh.visibility_range_begin, float(lod["from_m"])) and mesh.visibility_range_begin > 0.0:
			far = mesh
		elif mesh.mesh != null:
			near_faces += mesh.mesh.get_faces().size() / 3
	assert_not_null(far)
	if far != null:
		assert_lt(far.mesh.get_faces().size() / 3, near_faces / 10, "a fraction of the hull's triangles")


func test_its_ten_mounts_answer_on_every_side_and_never_meet_its_own_hull() -> void:
	var post: CapitalShip = await _station()
	if post == null:
		return
	var mounts: Array[Dictionary] = CapitalGunMounts.of_hardpoints(post.hardpoints(), JASTAT)
	var lasers: Array[Dictionary] = BeamMounts.of_hardpoints(post.hardpoints(), JASTAT)
	assert_eq([mounts.size(), lasers.size()], [10, 10])
	assert_true(mounts.all(func(m: Dictionary) -> bool: return m["weapon"] == CANNON), "a twin cannon each")
	assert_true(lasers.all(func(m: Dictionary) -> bool: return m["weapon"] == LASER), "and a heavy laser over it")
	assert_eq(post.mooring.berths.size(), 5 * 12, "a berth a docking port")
	var visitor: CapitalShip = _visitor(post, ROUND.values()[0])
	await _fly(4.0)
	assert_eq(visitor.damage.hull_fraction(), 1.0, "it never fires first")
	for where: String in ROUND:
		visitor.global_position = post.to_global(ROUND[where])
		visitor.reset_physics_interpolation()
		await _fly(2.0)
		var before: float = visitor.damage.hull_fraction()
		_note_attack(post, visitor)
		await _fly(20.0, func() -> bool: return visitor.damage.hull_fraction() < before - 0.005)
		assert_lt(visitor.damage.hull_fraction(), before - 0.005, where)
	assert_eq(post.damage.hull_fraction(), 1.0, "its own hull is untouched")


func test_a_ship_docked_at_a_port_is_never_hit() -> void:
	var post: CapitalShip = await _station()
	if post == null:
		return
	var docked: CapitalShip = _visitor(post, _at(0.5, 290.0), &"vorlon_destroyer", &"narn")
	docked.global_basis = post.global_basis.rotated(post.global_basis.y, 0.5 * TURN)
	var hits: Array[int] = [0]
	docked.damageable.hit_taken.connect(func(_info: HitInfo) -> void: hits[0] += 1)
	var over: CapitalShip = _visitor(post, _at(0.5, 290.0, 2200.0))
	await wait_physics_frames(4)
	assert_eq(post.mooring.closed_berths(), 1, "its berth is kept clear, the empty ones are not")
	_note_attack(post, over)
	await _fly(20.0)
	assert_eq(post.mooring.free_sides(), PackedStringArray([String(Factions.RAIDERS)]), "its guns are free")
	assert_lt(over.damage.hull_fraction(), 1.0, "and fire at the enemy straight over the port")
	assert_eq(hits[0], 0, "but nothing meets the ship that is docked there")
