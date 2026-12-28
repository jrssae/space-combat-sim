extends GutTest
## Pilots beside big ships in the real main scene: a ship that keeps pace behind a moving capital's turning drum has nothing to
## avoid (the drum goes with its ship), and one whose way leads through the pieces of a broken-up capital flies round them, whatever
## the World's own frame does.

const PACE_MPS: float = 100.0
const FRAME_MPS: float = 300.0

var main: Main


func before_all() -> void:
	CapitalHangar.stocked_on_spawn = false  # the capitals are alone here


func after_all() -> void:
	CapitalHangar.stocked_on_spawn = true


func before_each() -> void:
	get_tree().paused = false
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
	DebugConsole.flags.invulnerable = false


# An Omega `ahead_m` along the player's nose, bow with the player's, flying on at `mps`.
func _omega(ahead_m: float, mps: float) -> CapitalShip:
	var rest: Vector3 = main.world.rest_velocity()
	var nose: Vector3 = -main.ship.global_basis.z
	var cap: CapitalShip = CapitalShip.create(&"ea_omega", Factions.EARTH_ALLIANCE, "EAS Agamemnon", rest + nose * mps)
	assert_not_null(cap, "ea_omega is generated (scripts/gen_assets.sh)")
	if cap != null:
		main.world.spawn(cap, main.world.to_universe(main.ship.global_position + nose * ahead_m), main.ship.global_basis)
		cap.set_course(nose, rest + nose * mps)
	return cap


# A friend of the Omega's at `at`, bound for `to` at `mps` against the frame.
func _pilot(at: Vector3, to: Vector3, mps: float) -> Combatant:
	var c: Combatant = ShipAssembly.build(load("res://assets/ships/starfury_aurora.tres") as ShipSpec, main.world, main.projectiles, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE,
		ShipAssembly.OPT_DISPLAY_NAME: "Passer",
		ShipAssembly.OPT_FORCE_ASSIST: true,
		ShipAssembly.OPT_AI: true,
	})
	var way: Vector3 = to - at
	main.world.spawn(c.ship, main.world.to_universe(at), Basis.looking_at(way.normalized(), main.ship.global_basis.y))
	c.ship.linear_velocity = main.world.rest_velocity() + way.normalized() * mps
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": "ally_starfury",
			"patrol": {"cruise_mps": mps, "waypoints": [[way.x, way.y, way.z], [2.0 * way.x, 2.0 * way.y, 2.0 * way.z]]}},
			main.world.to_universe(at), 7)
	assert_true(made["ok"], made["error"])
	c.driver.brain = made["brain"]
	return c


func test_a_drum_ahead_of_a_ship_at_its_own_pace_is_no_threat() -> void:
	var cap: CapitalShip = _omega(3000.0, PACE_MPS)
	if cap == null:
		return
	await wait_physics_frames(3)
	var drum: CapitalRotor = cap.rotors[0]
	var nose: Vector3 = -cap.global_basis.z
	# Behind the drum and inside the ring it sweeps: a drum taken as standing still would be a wall right ahead.
	var at: Vector3 = drum.global_position + cap.global_basis.y * 0.8 * drum.reach_m - nose * 400.0
	var c: Combatant = _pilot(at, at + nose * 30000.0, PACE_MPS)
	var avoided: int = 0
	for i: int in 120:
		await wait_physics_frames(1)
		avoided += 1 if c.driver.avoiding else 0
	assert_eq(avoided, 0, "ticks it avoided the drum it keeps pace with")


func test_a_pilot_flies_round_the_pieces_of_a_wreck() -> void:
	await _flies_past_a_piece(0.0)


# The pieces are bodies in the World's frame, and the pilots think against its anchor.
func test_a_pilot_flies_round_the_pieces_while_the_world_frame_moves() -> void:
	await _flies_past_a_piece(-FRAME_MPS)


# A pilot whose way leads through the biggest piece of a broken-up Omega gets past and touches none, the World's frame moving at
# `frame_mps` along its way. The others are taken away: along the spine they drift so close together that a pilot
# between two still scrapes one.
func _flies_past_a_piece(frame_mps: float) -> void:
	var cap: CapitalShip = _omega(3000.0, 0.0)
	if cap == null:
		return
	await wait_physics_frames(3)
	for line: String in ["capital focus %s" % String(cap.name), "capital damage fuel %.0f" % (cap.damage.sections["fuel"].max_hp * 2.0)]:
		assert_true(DebugConsole.registry.execute_tokens(line.split(" ", false)).ok, line)
	var wrecks: CapitalWrecks = null
	for i: int in 1200:
		await wait_physics_frames(1)
		wrecks = CapitalWrecks.of(main.world)
		if wrecks != null and wrecks.chunk_count() > 0 and wrecks.playing().is_empty():
			break
	assert_not_null(wrecks)
	if wrecks == null:
		return
	var host: Object = NativeBrains.host(get_tree())
	assert_eq(int(host.wreck_count()), wrecks.chunk_count(), "the pilots see every piece")
	var biggest: CapitalChunk = null
	for chunk: Node in wrecks.get_children():
		if chunk is CapitalChunk and (biggest == null or (chunk as CapitalChunk).box.get_volume() > biggest.box.get_volume()):
			biggest = chunk
	for chunk: Node in wrecks.get_children():
		if chunk is CapitalChunk and chunk != biggest:
			chunk.queue_free()
	await wait_physics_frames(2)
	if frame_mps != 0.0:
		main.world.auto_boost_speed_mps = 0.0
		main.world.boost(main.ship.global_basis.x * frame_mps)
		await wait_physics_frames(3)
		assert_almost_eq(main.world.rest_velocity().length(), absf(frame_mps), 1.0, "the frame is off its anchor")
	var from: Vector3 = biggest.global_position - main.ship.global_basis.x * 1500.0
	var c: Combatant = _pilot(from, biggest.global_position + main.ship.global_basis.x * 3000.0, 120.0)
	var met: Array[String] = []
	c.ship.contact_monitor = true
	c.ship.max_contacts_reported = 4
	c.ship.body_entered.connect(func(body: Node) -> void: met.append(String(body.name)))
	var past: bool = false
	for i: int in 2400:
		await wait_physics_frames(1)
		past = (c.ship.global_position - biggest.global_position).dot(main.ship.global_basis.x) > 300.0
		if past:
			break
	assert_true(past, "it went by the piece")
	assert_eq(met, [] as Array[String])
	wrecks.clear()
	await wait_physics_frames(2)
	assert_eq(int(host.wreck_count()), 0, "and forgets the pieces once they are gone")
