extends GutTest
## The transfer station at Io (400 m) in the real main scene, on its generated asset: it spawns from its catalog entry moored and unarmed, its ring turns
## once in 66 s with its thrusters' lights on it; shots and craft meet the ring where it stands and pass between its spokes; the bay's door
## follows the console and nothing docks there yet; pilots steer round it.

const STATION: StringName = &"io_transfer_station"
const TURN_S: float = 66.0
const FAR_M: float = 60000.0  # off the player and Babylon 5
const NEAR_M: float = 1500.0  # near enough that its ring's body moves
const SPEED_UP: float = 4.0
const DOOR_Z: float = -58.0
const CLEAR_R: float = 110.0  # between the hoops and the ring

var main: Main
var _rate: int = 60
var _scale: float = 1.0
var _steps: int = 8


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


func _fly(seconds: float, done: Callable = Callable(), speed_up: float = SPEED_UP) -> void:
	_pace(speed_up)
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	_pace(1.0)


func _post(off_m: float = FAR_M) -> CapitalShip:
	var post: CapitalShip = CapitalShip.create(STATION, Factions.EARTH_ALLIANCE, "IO TRANSFER", main.world.rest_velocity())
	assert_not_null(post, "%s is generated (scripts/gen_assets.sh)" % STATION)
	if post != null:
		main.world.spawn(post, main.world.to_universe(main.ship.global_position + Vector3(0.0, off_m, 0.0)))
		await wait_physics_frames(3)
	return post


# A place `r` from the axis at `degrees` on the ring as it stands now, in the station's frame.
func _on_ring(post: CapitalShip, r: float, degrees: float, z: float) -> Vector3:
	var a: float = deg_to_rad(degrees)
	return Basis(post.rotors[0].axis, post.rotors[0].angle) * Vector3(r * cos(a), r * sin(a), z)


func test_it_spawns_moored_and_unarmed_from_its_catalog_entry() -> void:
	var post: CapitalShip = await _post()
	if post == null:
		return
	assert_not_null(post.mooring)
	assert_eq([post.faction, post.capital_class, post.civilian], [Factions.EARTH_ALLIANCE, &"station", true])
	assert_eq(post.spec.hull_max, float(CapitalData.hull_entry(String(STATION))["hull"]), "the loadout's hull points")
	assert_eq(post.damage.sections.size(), 9)
	assert_eq((post.hardpoints()["weapons"] as Array).size(), 0)
	assert_false(FreeFlightShips.has(STATION), "nobody flies it")
	assert_false(ShipDescriptions.about(STATION).is_empty(), "it has a description")


func test_the_ring_turns_once_in_66_seconds_and_its_lights_with_it() -> void:
	var post: CapitalShip = await _post(NEAR_M)
	if post == null:
		return
	assert_eq(post.rotors.size(), 1)
	var ring: CapitalRotor = post.rotors[0]
	assert_almost_eq(TAU / absf(ring.spin_rad_s), TURN_S, 0.01)
	var before: float = ring.angle
	await _fly(4.0)
	assert_almost_eq(angle_difference(before, ring.angle), -TAU * 4.0 / TURN_S, 0.02, "counterclockwise to one who looks into the mouth")
	assert_eq(post.tip_lights.places.size(), 5, "the masts' and the houses' stand still")
	assert_eq(ring.tip_lights.places.size(), 6, "one a thruster")
	assert_eq(ring.tip_lights.get_parent(), ring.visual_pivot)
	assert_gt(ring.tip_lights.drawn(0).g, 0.5, "lit")
	post.lights.set_on(false)
	assert_eq([ring.tip_lights.drawn(0).g, post.tip_lights.drawn(0).g], [0.0, 0.0], "all out with the switch")


func test_the_console_puts_one_into_free_flight_and_works_its_door() -> void:
	for result: ConsoleResult in DebugConsole.registry.execute("capital spawn %s %.0f" % [STATION, NEAR_M]):
		assert_true(result.ok, result.error)
	await wait_physics_frames(3)
	var posts: Array[Node] = get_tree().get_nodes_in_group(Mooring.GROUP)
	assert_eq(posts.size(), 1)
	if posts.size() != 1:
		return
	var post: CapitalShip = (posts[0] as Mooring).ship
	assert_almost_eq(post.global_position.distance_to(main.ship.global_position), NEAR_M, 100.0)
	var door: BayDoorNode = post.bay_doors["bay_dock"]
	assert_eq(door.amount, 0.0, "shut")
	for step: Array in [["open", 1.0], ["close", 0.0]]:
		for result: ConsoleResult in DebugConsole.registry.execute("capital doors %s" % step[0]):
			assert_true(result.ok, result.error)
		await _fly(7.0, func() -> bool: return door.is_at_rest() and door.amount == step[1])
		assert_eq(door.amount, step[1], step[0])


func test_its_bay_is_marked_for_docking_but_takes_nobody_yet() -> void:
	var post: CapitalShip = await _post()
	if post == null:
		return
	assert_null(post.hangar)
	var bay: Dictionary = post.hardpoints()["bays"][0]
	assert_eq(bay["berth_craft"], ["ea_shuttle", "ea_survey_shuttle"])
	var options: Dictionary = HangarRules.options(STATION)
	assert_eq(BayBerths.of(post.hardpoints(), options).count(), 0)
	options["takes_craft"] = true
	var berths: CarrierCradles = BayBerths.of(post.hardpoints(), options)
	assert_eq(berths.count(), 2, "the marks are there for the day it does")
	assert_true(BayBerths.are_middles(bay), "the platforms lie side by side along the bay's axis")
	assert_eq([berths.positions[0].x, berths.positions[1].x], [20.0, -20.0])
	for way: Vector3 in berths.out_axes:
		assert_eq(way, Vector3.FORWARD)


func test_shots_meet_the_ring_where_it_stands_and_pass_between_its_spokes_near_and_far() -> void:
	for off_m: float in [NEAR_M, FAR_M]:
		var post: CapitalShip = await _post(off_m)
		if post == null:
			return
		await _fly(7.0)  # an eighth of a turn and more
		var hits: Array[Array] = []
		post.section_hit.connect(func(section: String, info: HitInfo) -> void: hits.append([section, post.to_local(info.point)]))
		var bolt: WeaponSpec = WeaponSpec.of_weapon(&"ea_pulse_medium")
		# Each spot on the ring as it stands: how far out, at what angle, and the section there.
		for spot: Array in [[180.0, 30.0, "ring_1"], [180.0, 120.0, "ring_2"], [180.0, 205.0, "ring_3"], [180.0, 300.0, "ring_4"], [CLEAR_R, 45.0, "ring_1"], [CLEAR_R, 20.0, ""],
				[CLEAR_R, 110.0, ""]]:
			hits.clear()
			var lead: float = post.rotors[0].spin_rad_s * 0.13  # it turns on while the bolt is on its way
			var at: Vector3 = Basis(Vector3.BACK, lead) * _on_ring(post, spot[0], spot[1], -220.0)
			SimCore.current().add_bolt(post.to_global(at), post.linear_velocity + post.global_basis.z * 1500.0, Factions.RAIDERS, 0, bolt, SimClock.now())
			await _fly(0.5, func() -> bool: return not hits.is_empty(), 1.0)
			var found: Array = hits.map(func(hit: Array) -> String: return hit[0])
			assert_eq(found, [] if spot[2] == "" else [spot[2]], "%.0f m off, a bolt at %s" % [off_m, spot])
			if found.size() == 1 and spot[0] == 180.0:
				assert_almost_eq((hits[0][1] as Vector3).z, -19.0, 5.0, "on its face")
		post.leave_play()
		post.queue_free()
		await wait_physics_frames(2)


func test_shots_stop_at_the_shut_door_and_fly_into_the_open_bay() -> void:
	var post: CapitalShip = await _post()
	if post == null:
		return
	var hits: Array[Array] = []
	post.section_hit.connect(func(section: String, info: HitInfo) -> void: hits.append([section, post.to_local(info.point).z]))
	for open: bool in [false, true]:
		(post.bay_doors["bay_dock"] as BayDoorNode).snap(open)
		await wait_physics_frames(2)
		hits.clear()
		SimCore.current().add_bolt(post.to_global(Vector3(0.0, 2.0, -250.0)), post.linear_velocity + post.global_basis.z * 1500.0, Factions.RAIDERS, 0,
				WeaponSpec.of_weapon(&"ea_pulse_medium"), SimClock.now())
		await _fly(0.6, func() -> bool: return not hits.is_empty(), 1.0)
		assert_eq(hits.size(), 1)
		if hits.size() == 1:
			assert_eq(hits[0][0], "bay")
			assert_almost_eq(float(hits[0][1]), 43.0 if open else DOOR_Z, 4.0, "the hall's far end" if open else "on the leaves")


# A fighter at `from` in the station's frame, flying at `to` at `mps`; `steers` has a pilot in it. Wherever it met the station goes to `met`.
func _passer(post: CapitalShip, from: Vector3, to: Vector3, mps: float, steers: bool, met: Array[Vector3]) -> Combatant:
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, main.world, main.projectiles, {
			ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: "Passer", ShipAssembly.OPT_FORCE_ASSIST: steers, ShipAssembly.OPT_AI: steers})
	var at: Vector3 = post.to_global(from)
	var way: Vector3 = post.to_global(to) - at
	main.world.spawn(c.ship, main.world.to_universe(at), Basis.looking_at(way.normalized(), post.global_basis.y))
	c.ship.linear_velocity = main.world.rest_velocity() + way.normalized() * mps
	if steers:
		var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury",
				"patrol": {"cruise_mps": mps, "waypoints": [[way.x, way.y, way.z], [2.0 * way.x, 2.0 * way.y, 2.0 * way.z]]}}, main.world.to_universe(at), 7)
		assert_true(made["ok"], made["error"])
		c.driver.brain = made["brain"]
	c.ship.contact_monitor = true
	c.ship.max_contacts_reported = 4
	c.ship.body_entered.connect(func(body: Node) -> void:
		if body == post or body == post.rotors[0]:
			met.append(post.to_local(c.ship.global_position)))
	return c


func test_a_craft_flies_between_the_spokes_and_strikes_the_ring() -> void:
	var post: CapitalShip = await _post(NEAR_M)
	if post == null:
		return
	assert_true(post.rotors[0].moving, "near the player its body turns in Jolt")
	var through: Array[Vector3] = []
	var struck: Array[Vector3] = []
	var lead: float = post.rotors[0].spin_rad_s * 1.5
	var gap: Vector3 = Basis(Vector3.BACK, lead) * _on_ring(post, CLEAR_R, 0.0, -300.0)
	var skin: Vector3 = Basis(Vector3.BACK, lead) * _on_ring(post, 180.0, 0.0, -300.0)
	var free: Combatant = _passer(post, gap, gap + Vector3(0.0, 0.0, 600.0), 200.0, false, through)
	_passer(post, skin, skin + Vector3(0.0, 0.0, 600.0), 200.0, false, struck)
	await _fly(2.8, Callable(), 1.0)
	assert_eq(through, [] as Array[Vector3])
	assert_gt(post.to_local(free.ship.global_position).z, 150.0, "one flies through between two spokes")
	assert_gt(struck.size(), 0, "one flies into the ring")
	if not struck.is_empty():
		assert_between(struck[0].z, -45.0, 0.0, "at its face")


func test_pilots_sent_straight_through_it_never_touch_it() -> void:
	var post: CapitalShip = await _post()
	if post == null:
		return
	var met: Array[Vector3] = []
	# Through the ring from its side, along the axis into the mouth, and slantwise through the spokes.
	var ways: Array = [[Vector3(-1200.0, 10.0, 0.0), Vector3(1200.0, 0.0, 0.0)], [Vector3(20.0, 0.0, -1300.0), Vector3(0.0, 0.0, 1300.0)],
			[Vector3(900.0, 500.0, 900.0), Vector3(-900.0, -400.0, -900.0)]]
	var avoided: Dictionary = {}
	var passers: Array[Combatant] = []
	for way: Array in ways:
		passers.append(_passer(post, way[0], way[1], 120.0, true, met))
	await _fly(28.0, func() -> bool:
		for i: int in passers.size():
			if passers[i].driver.avoiding:
				avoided[i] = true
		return false)
	assert_eq(avoided.size(), ways.size(), "each saw it in its way")
	assert_eq(met, [] as Array[Vector3])


func test_beaten_it_stays_where_it_is_as_a_dark_wreck() -> void:
	var post: CapitalShip = await _post()
	if post == null:
		return
	var at: Vector3 = post.position
	assert_true(post.scuttle())
	await _fly(12.0)
	assert_true(is_instance_valid(post) and post.is_hulk(), "it does not fall apart in stages")
	if is_instance_valid(post):
		assert_lt(post.position.distance_to(at), 1.0)
		assert_eq(post.rotors[0].tip_lights.drawn(0).g, 0.0, "its ring's lights are out with it")
