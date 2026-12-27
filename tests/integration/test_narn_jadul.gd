extends GutTest
## The Narn Jadul station (3,100 m) in the real main scene, on its generated asset: it spawns from its catalog entry moored, with 12 heavy lasers
## and 12 particle turrets on the ends of its arms; the console puts one into free flight; shots and rays meet its hull and pass where there is
## none; an attacker is answered on every side of it, above and below, and none of its shots touches its own hull or a ship docked at an arm.

const JADUL: StringName = &"narn_jadul"
const LASER: String = "narn_heavy_laser"
const CANNON: String = "narn_twin_particle"
const TARGET: StringName = &"ea_omega"  # big enough to outlast the whole round
const FAR_M: float = 60000.0  # off the player and Babylon 5
const SPEED_UP: float = 4.0
## Where an attacker stands, in the station's frame, m: off an arm's end, between two arms, over the dome, and close under the city.
const ROUND: Dictionary = {"beside an arm's end": Vector3(1900.0, 60.0, -1500.0), "between two arms": Vector3(2300.0, -500.0, -1500.0),
		"over the dome": Vector3(150.0, 2600.0, 200.0), "under the city": Vector3(-300.0, -2900.0, 250.0)}
const IN_BERTH := Vector3(0.0, 0.0, -2300.0)
## Places no gun reaches while a ship is docked at that arm, in the station's frame, m.
const SHELTERS: Dictionary = {"behind the berth ahead": Vector3(73.0, -25.0, -3601.0), "in the berth ahead": Vector3(0.0, 0.0, -2700.0),
		"close under the berth to port": Vector3(-2194.0, -147.0, 1233.0)}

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


func _post() -> CapitalShip:
	var post: CapitalShip = CapitalShip.create(JADUL, &"narn", "JADUL", main.world.rest_velocity())
	assert_not_null(post, "%s is generated (scripts/gen_assets.sh)" % JADUL)
	if post != null:
		main.world.spawn(post, main.world.to_universe(Vector3(0.0, FAR_M, 0.0)))
	return post


# A raider ship, or one of `side`, at `at` in the station's frame that holds still and fires at nothing.
func _visitor(post: CapitalShip, at: Vector3, type: StringName = TARGET, side: StringName = Factions.RAIDERS) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, side, "VISITOR", main.world.rest_velocity())
	main.world.spawn(cap, main.world.to_universe(post.to_global(at)))
	cap.set_course(-cap.global_basis.z, main.world.rest_velocity())
	CapitalBeams.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold(cap, true)
	CapitalGuns.of(main.world).hold_interceptors(cap, true)
	return cap


func _note_attack(post: CapitalShip, by: CapitalShip) -> void:
	SimCore.current().core.note_attackers(PackedInt64Array([post.get_instance_id()]), PackedInt64Array([by.get_instance_id()]), SimClock.now())


func test_it_spawns_moored_from_its_catalog_entry_with_its_guns_at_the_arms_ends() -> void:
	var post: CapitalShip = _post()
	if post == null:
		return
	await wait_physics_frames(3)
	assert_not_null(post.mooring)
	assert_eq([post.faction, post.capital_class], [&"narn", &"station"])
	assert_eq(post.spec.hull_max, float(CapitalData.hull_entry(String(JADUL))["hull"]), "the loadout's hull points")
	assert_eq(post.damage.sections.size(), 16)
	var count: Dictionary = {}
	for m: Dictionary in BeamMounts.of_hardpoints(post.hardpoints(), JADUL) + CapitalGunMounts.of_hardpoints(post.hardpoints(), JADUL):
		count[m["weapon"]] = int(count.get(m["weapon"], 0)) + 1
		assert_gt((m["position"] as Vector3).length(), 1450.0, "%s stands at an arm's end" % m["name"])
	assert_eq(count, {LASER: 12, CANNON: 12})
	assert_eq(post.mooring.berths.size(), 36, "a berth an arm")
	assert_false(FreeFlightShips.has(JADUL), "nobody flies it")


func test_the_console_puts_one_into_free_flight() -> void:
	for result: ConsoleResult in DebugConsole.registry.execute("capital spawn %s 8000" % JADUL):
		assert_true(result.ok, result.error)
	await wait_physics_frames(3)
	var posts: Array[Node] = get_tree().get_nodes_in_group(Mooring.GROUP)
	assert_eq(posts.size(), 1)
	if posts.size() == 1:
		var post: CapitalShip = (posts[0] as Mooring).ship
		assert_eq(post.capital_class, &"station")
		assert_almost_eq(post.global_position.distance_to(main.ship.global_position), 8000.0, 100.0)


func test_rays_meet_its_hull_and_nothing_beside_it() -> void:
	var post: CapitalShip = _post()
	if post == null:
		return
	await wait_physics_frames(3)
	var space: PhysicsDirectSpaceState3D = post.get_world_3d().direct_space_state
	var hit := func(from: Vector3, to: Vector3) -> Variant:
		var found: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(post.to_global(from), post.to_global(to)))
		return post.to_local(found["position"]) if found.get("collider") == post else null
	for turn: float in [0.0, TAU / 3.0, -TAU / 3.0]:
		var arm: Basis = Basis(Vector3.UP, turn)
		var deck: Variant = hit.call(arm * Vector3(20.0, 900.0, -1000.0), arm * Vector3(20.0, -900.0, -1000.0))
		assert_true(deck is Vector3 and absf((deck as Vector3).y) < 160.0, "an arm's deck: %s" % deck)
		var tip: Variant = hit.call(arm * Vector3(0.0, 6.0, -3000.0), arm * Vector3(0.0, 6.0, -1000.0))
		assert_true(tip is Vector3 and absf((tip as Vector3).length() - 1676.0) < 25.0, "its end: %s" % tip)
		assert_null(hit.call(arm * Vector3(0.0, 2000.0, 1200.0), arm * Vector3(0.0, -2000.0, 1200.0)), "the open space between two arms")
	var dome: Variant = hit.call(Vector3(60.0, 1500.0, 60.0), Vector3(60.0, 0.0, 60.0))
	assert_true(dome is Vector3 and (dome as Vector3).y > 150.0, "the dome: %s" % dome)
	assert_true(hit.call(Vector3(0.0, -3000.0, 0.0), Vector3(0.0, 0.0, 0.0)) is Vector3, "the keel")


func test_an_attacker_is_answered_on_every_side_and_no_shot_meets_its_own_hull() -> void:
	var post: CapitalShip = _post()
	if post == null:
		return
	await wait_physics_frames(3)
	var visitor: CapitalShip = _visitor(post, ROUND.values()[0])
	await _fly(4.0)
	assert_eq(visitor.damage.hull_fraction(), 1.0, "it never fires first")
	for where: String in ROUND:
		visitor.global_position = post.to_global(ROUND[where])
		visitor.reset_physics_interpolation()
		await _fly(2.0)
		var before: float = visitor.damage.hull_fraction()
		_note_attack(post, visitor)
		await _fly(20.0, func() -> bool: return visitor.damage.hull_fraction() < before - 0.01)
		assert_lt(visitor.damage.hull_fraction(), before - 0.01, where)
	assert_eq(post.damage.hull_fraction(), 1.0, "its own hull is untouched")


func test_a_ship_docked_at_an_arm_is_never_hit() -> void:
	var post: CapitalShip = _post()
	if post == null:
		return
	await wait_physics_frames(3)
	var docked: CapitalShip = _visitor(post, IN_BERTH, &"narn_gquan", &"narn")
	docked.global_basis = post.global_basis.rotated(post.global_basis.y, PI)
	var beyond: CapitalShip = _visitor(post, Vector3(0.0, 40.0, -4300.0))
	await wait_physics_frames(3)
	assert_eq(post.mooring.closed_berths(), 1)
	_note_attack(post, beyond)
	await _fly(20.0)
	assert_eq(post.mooring.free_sides(), PackedStringArray(["raiders"]), "its guns are free")
	assert_eq(docked.damage.hull_fraction(), 1.0, "but keep out of the berth, though an attacker lies right behind it")


func test_an_attacker_finds_no_shelter_at_an_empty_berth() -> void:
	var post: CapitalShip = _post()
	if post == null:
		return
	await wait_physics_frames(3)
	var visitor: CapitalShip = _visitor(post, SHELTERS.values()[0])
	for where: String in SHELTERS:
		visitor.global_position = post.to_global(SHELTERS[where])
		visitor.reset_physics_interpolation()
		await _fly(2.0)
		var before: float = visitor.damage.hull_fraction()
		_note_attack(post, visitor)
		await _fly(20.0, func() -> bool: return visitor.damage.hull_fraction() < before - 0.01)
		assert_lt(visitor.damage.hull_fraction(), before - 0.01, where)
		assert_eq(post.mooring.closed_berths(), 0, where)
	assert_eq(post.damage.hull_fraction(), 1.0, "its own hull is untouched")


# A fighter at `from` in the station's frame, flying at `to` at `mps`; `steers` has a pilot in it. The station and wherever it was met go to `met`.
func _passer(post: CapitalShip, from: Vector3, to: Vector3, mps: float, steers: bool, met: Array[Vector3]) -> Combatant:
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, main.world, main.projectiles, {
			ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: "Passer", ShipAssembly.OPT_FORCE_ASSIST: steers, ShipAssembly.OPT_AI: steers})
	var at: Vector3 = post.to_global(from)
	var way: Vector3 = post.to_global(to) - at
	main.world.spawn(c.ship, main.world.to_universe(at), Basis.looking_at(way.normalized(), post.global_basis.z if absf(way.normalized().y) > 0.9 else post.global_basis.y))
	c.ship.linear_velocity = main.world.rest_velocity() + way.normalized() * mps
	if steers:
		var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury",
				"patrol": {"cruise_mps": mps, "waypoints": [[way.x, way.y, way.z], [2.0 * way.x, 2.0 * way.y, 2.0 * way.z]]}}, main.world.to_universe(at), 7)
		assert_true(made["ok"], made["error"])
		c.driver.brain = made["brain"]
	c.ship.contact_monitor = true
	c.ship.max_contacts_reported = 4
	c.ship.body_entered.connect(func(body: Node) -> void:
		if body == post:
			met.append(post.to_local(c.ship.global_position)))
	return c


func test_pilots_sent_straight_through_it_never_touch_it() -> void:
	var post: CapitalShip = _post()
	if post == null:
		return
	await wait_physics_frames(3)
	var met: Array[Vector3] = []
	# Through an arm, the hanging city, the core and the dome.
	var ways: Array = [[Vector3(-1500.0, 0.0, -700.0), Vector3(1500.0, 0.0, -700.0)], [Vector3(-1500.0, -300.0, -1300.0), Vector3(1500.0, -500.0, 100.0)],
			[Vector3(300.0, -300.0, 2500.0), Vector3(-100.0, -300.0, -1500.0)], [Vector3(-300.0, 1800.0, 300.0), Vector3(200.0, -1800.0, -200.0)]]
	var avoided: Dictionary = {}
	var passers: Array[Combatant] = []
	for way: Array in ways:
		passers.append(_passer(post, way[0], way[1], 120.0, true, met))
	await _fly(35.0, func() -> bool:
		for i: int in passers.size():
			if passers[i].driver.avoiding:
				avoided[i] = true
		return false)
	assert_eq(avoided.size(), ways.size(), "each saw it in its way")
	assert_eq(met, [] as Array[Vector3])


func test_a_ram_meets_the_hull_and_nothing_beside_it() -> void:
	var post: CapitalShip = _post()
	if post == null:
		return
	await wait_physics_frames(3)
	var on_deck: Array[Vector3] = []
	var beside: Array[Vector3] = []
	_passer(post, Vector3(0.0, 400.0, -1000.0), Vector3(0.0, -400.0, -1000.0), 100.0, false, on_deck)
	var free: Combatant = _passer(post, Vector3(260.0, 400.0, -1000.0), Vector3(260.0, -400.0, -1000.0), 100.0, false, beside)
	for i: int in 480:
		await wait_physics_frames(1)
		if post.to_local(free.ship.global_position).y < -300.0:
			break
	assert_gt(on_deck.size(), 0, "one flies into the arm")
	if not on_deck.is_empty():
		assert_between(on_deck[0].y, -20.0, 140.0, "at its deck")
	assert_eq(beside, [] as Array[Vector3], "one 60 m beside it flies by")
	assert_lt(post.to_local(free.ship.global_position).y, -300.0)
