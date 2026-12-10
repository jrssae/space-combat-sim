extends SimCoreCase
## The native core against the classes' own loads: the contact scan, the hit sweep, the ram broad phase and the flight step
## answer from the core exactly as they do from their own loads (bit for bit, on seeded worlds, against the recordings).

func test_the_contact_scan_answers_from_the_core_as_from_its_own_load() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 150
	for round: int in 6:
		for node: Node in world.get_children():
			if node != projectiles:
				node.free()
		for node: Node in projectiles.get_children():
			node.free()
		ContactScan.clear_statics()
		ContactScan.invalidate()
		var n: int = [1, 3, 12, 40, 120, 200][round]
		var bodies: Array[Node3D] = _crowd(rng, n, 25 if n > 2 else 0, 30 if n > 10 else 0)
		var core: SimCore = _core()
		core.sync_now()
		var shared: ContactScan = ContactScan.shared(get_tree())
		assert_eq(shared.source(), &"core", "round %d: the shared scan comes from the core" % round)
		var script: ContactScan = TreeRows.scan(get_tree())
		_assert_same_rows(shared, script, "round %d" % round)
		var differences: PackedStringArray = PackedStringArray()
		for q: int in mini(bodies.size(), 60):
			var own: Node3D = bodies[rng.randi_range(0, bodies.size() - 1)]
			var faction: StringName = SIDES[rng.randi_range(0, 3)]
			var at: Vector3 = own.global_position + Vector3(rng.randf_range(-500.0, 500.0), 0.0, rng.randf_range(-500.0, 500.0))
			var own_id: int = own.get_instance_id()
			var k: int = [0, 3, 12][q % 3]
			var range_m: float = [ContactScan.SENSOR_RANGE_M, 900.0, 20000.0][q % 3]
			var a: Array = [_ids(shared.contacts_for(own_id, at, faction, range_m)),
					_ids(shared.nearest_for(own_id, at, faction, k, Callable(), range_m)),
					_ids(shared.statics_for(own_id, at, faction, 4, range_m)),
					shared.incoming_fire(own_id, at, Vector3(1.0, 0.0, 0.0), faction)]
			var b: Array = [_ids(script.contacts_for(own_id, at, faction, range_m)),
					_ids(script.nearest_for(own_id, at, faction, k, Callable(), range_m)),
					_ids(script.statics_for(own_id, at, faction, 4, range_m)),
					script.incoming_fire(own_id, at, Vector3(1.0, 0.0, 0.0), faction)]
			if a != b:
				differences.append("round %d query %d: %s against %s" % [round, q, a, b])
		assert_eq(differences.size(), 0, "round %d: the same answers from the core as from the scan's own load: %s" % [round,
				differences.slice(0, 3)])
		assert_eq(shared.path(), &"native", "round %d: the queries ran natively" % round)


func test_the_hit_sweep_pairs_from_the_core_as_from_its_own_load() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 808
	PortableBasis.begin()  # M9-T05: the turned bodies with Linux's bits on every platform
	var resolver := HitResolver.new()
	resolver.name = "HitResolver"
	add_child_autofree(resolver)
	var bolts_moved_pairs: bool = false
	for round: int in 4:
		for node: Node in world.get_children():
			if node != projectiles:
				node.free()
		for node: Node in projectiles.get_children():
			node.free()
		ContactScan.invalidate()
		var n: int = [2, 10, 60, 150][round]
		_crowd(rng, n, 40 * (round + 1), 0)
		var core: SimCore = _core()
		core.sync_now()
		var delta: float = 1.0 / 60.0
		# The resolver's own load (hulls and bolts gathered from the tree, paired by the broad phase) is recorded (M4-T37;
		# the walk itself went in M4-T42).
		var own: Variant = ParityFixture.stored(FIXTURE, "hit_sweep_round_%d" % round)
		# From the core: the same pairs and the same work.
		var from_core: Array = resolver.broad_phase_pairs(delta)
		assert_eq(ParityFixture.encode(from_core), own, "round %d: the own load's bolt and hull pairs and work (recorded)" % round)
		assert_true((from_core[0] as PackedInt64Array).size() > 0 or round == 0, "round %d: there were pairs to compare" % round)
		assert_eq(resolver.source(), &"core", "round %d: the resolver read the core" % round)
		# The bolts fly on after the tick's first sync (they move at priority 0, the resolver runs at 200): the resolver's
		# sync point must read them where they are now, not where the first sync saw them.
		core.sync_now()
		for node: Node in projectiles.get_children():
			_fly(node as Projectile)
		var own_moved: Variant = ParityFixture.stored(FIXTURE, "hit_sweep_round_%d_moved" % round)
		var core_moved: Array = resolver.broad_phase_pairs(delta)
		assert_eq(ParityFixture.encode(core_moved), own_moved, "round %d: the same pairs after the bolts moved (recorded)" % round)
		if core_moved[0] != from_core[0]:
			bolts_moved_pairs = true
	assert_true(bolts_moved_pairs, "the moved bolts paired differently in some round, so the second sync was tested")
	assert_eq(PortableBasis.finish("sim_core_hit_sweep"), 0, "the portable bases are the engine's (M9-T05)")


func test_a_bolt_on_its_launch_tick_sweeps_only_its_muzzle() -> void:
	var resolver := HitResolver.new()
	resolver.name = "HitResolver"
	add_child_autofree(resolver)
	# A ship whose hull ends 2 m short of the muzzle, the bolt flying away from it: a launch-tick bolt has no step behind it,
	# so its sweep is the muzzle alone and misses the ship; a step of `velocity * delta` laid behind the muzzle would reach it.
	var ship: RigidBody3D = _body(Vector3.ZERO, Factions.RAIDERS, "BEHIND", 12.0)
	ship.global_transform = Transform3D(Basis.IDENTITY, Vector3.ZERO)
	_bolt(Vector3(0.0, 0.0, -14.0), Vector3(0.0, 0.0, -400.0), Factions.EARTH_ALLIANCE, 1)
	var core: SimCore = _core()
	core.sync_now()
	var delta: float = 1.0 / 60.0
	var from_core: Array = resolver.broad_phase_pairs(delta)
	assert_eq((from_core[0] as PackedInt64Array).size(), 0, "a launch-tick bolt sweeps the muzzle alone and misses the ship")
	# The next tick the bolt has flown one step (its own `_physics_process`): the core sees the segment the tree walk saw
	# (recorded, M4-T37).
	await get_tree().physics_frame
	await get_tree().physics_frame
	var own_next: Variant = ParityFixture.stored(FIXTURE, "launch_tick_after")
	var core_next: Array = resolver.broad_phase_pairs(delta)
	# The pairs only: the work count also counts any hull an earlier test left in the tree (the core reads the whole tree).
	assert_eq(ParityFixture.encode(core_next[0]), (own_next as Array)[0], "the tick after: the own load's pairs (recorded)")


func test_the_ram_broad_phase_pairs_from_the_core_as_from_its_own_load() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2101
	PortableBasis.begin()
	var rams := RamResolver.new()
	rams.name = "RamResolver"
	rams.world = world
	add_child_autofree(rams)
	for round: int in 4:
		for node: Node in world.get_children():
			if node != projectiles:
				node.free()
		ContactScan.invalidate()
		var n: int = [2, 10, 60, 150][round]
		var bodies: Array[Node3D] = _crowd(rng, n, 0, 0)
		# Crowd a few of them so the tick's swept boxes overlap.
		for i: int in mini(bodies.size(), 12):
			var body := bodies[i] as RigidBody3D
			if body != null:
				body.global_position = Vector3(rng.randf_range(-40.0, 40.0), rng.randf_range(-10.0, 10.0), rng.randf_range(-40.0, 40.0))
				body.linear_velocity = Vector3(rng.randf_range(-600.0, 600.0), 0.0, rng.randf_range(-600.0, 600.0))
		var core: SimCore = _core()
		core.sync_now()
		var delta: float = 1.0 / 60.0
		var always := PackedInt64Array([0, 1])
		var own: Variant = ParityFixture.stored(FIXTURE, "ram_broad_phase_round_%d" % round)
		var from_core: Array = rams.broad_phase_pairs(delta, always)
		assert_eq(ParityFixture.encode(from_core), own, "round %d: the hull pairs the resolver's own gather gave (recorded)" % round)
		assert_true(from_core.size() > 1 or round == 0, "round %d: there were pairs to compare" % round)
		assert_eq(rams.source(), &"core", "round %d: the resolver read the core" % round)
	assert_eq(PortableBasis.finish("sim_core_ram_broad_phase"), 0, "the portable bases are the engine's (M9-T05)")


## Reuses a ship inside a tick as a carrier launch does (priority -5, after the core's first sync): parked, then taken
## again at a new place with a new velocity.
class Launcher extends Node:
	var ship: Ship = null
	var at_frame: int = -1

	func _init() -> void:
		process_physics_priority = -5

	func _physics_process(_delta: float) -> void:
		if Engine.get_physics_frames() != at_frame or ship == null:
			return
		ship.visible = false
		ship.process_mode = Node.PROCESS_MODE_DISABLED
		ship.process_mode = Node.PROCESS_MODE_INHERIT
		ship.visible = true
		ship.reset_to(Transform3D(Basis.from_euler(Vector3(0.3, 1.1, -0.7)), Vector3(500.0, -20.0, 300.0)))
		ship.linear_velocity = Vector3(0.0, 0.0, -80.0)


func test_the_flight_step_from_the_core_flies_as_the_recorded_server_read() -> void:
	var lines: Array = await _flight_from_the_core()
	if not ParityFixture.exact():
		# Windows mode (M9-T05): the ships fly on Jolt, so the flight is held to a second run of itself.
		assert_eq(lines.size(), 270, "every ship logged every tick")
		assert_eq(ParityFixture.digest(await _flight_from_the_core()), ParityFixture.digest(lines),
				"Windows mode: a second flight from the core flies the same, bit for bit")
		return
	var recorded: Variant = ParityFixture.stored(FIXTURE, "flight_step_from_the_server")
	assert_not_null(recorded, "the server read's flight was recorded")
	assert_eq(ParityFixture.encode({"ticks": lines.size(), "lines": ParityFixture.digest(lines)}), recorded,
			"the batch flies the same from the core as from the physics server (recorded, M4-T37)")


# Three ships flown 90 ticks from the core on seeded commands, one of them taken again mid-tick at tick 30: each ship's
# pose, motion, force and flight output every tick.
func _flight_from_the_core() -> Array:
	var spec: ShipSpec = load(SPEC_PATH) as ShipSpec
	var ships: Array[Ship] = []
	for i: int in 3:
		var ship: Ship = Ship.create(spec, world)
		world.spawn(ship, world.to_universe(Vector3(300.0 * i, 0.0, -200.0 * i)))
		assert_true(ship.get_layout().valid, "ship has a valid thruster layout (run scripts/gen_assets.sh)")
		ships.append(ship)
	var launcher := Launcher.new()
	launcher.ship = ships[1]
	add_child(launcher)
	await get_tree().physics_frame
	await get_tree().physics_frame
	launcher.at_frame = Engine.get_physics_frames() + 30  # the same recorded tick in both runs
	var rng := RandomNumberGenerator.new()
	rng.seed = 44
	var lines: Array = []
	for tick: int in 90:
		for ship: Ship in ships:
			var cmd := FlightCommand.new()
			cmd.main_left = rng.randf()
			cmd.main_right = rng.randf()
			cmd.retro_left = 1.0 if rng.randf() < 0.2 else 0.0
			cmd.retro_right = 1.0 if rng.randf() < 0.2 else 0.0
			cmd.rot = Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
			cmd.strafe = Vector2(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0))
			cmd.brake = rng.randf() < 0.1
			ship.set_flight_command(cmd)
		await get_tree().physics_frame
		var batch: FlightBatch = FlightBatch.attach(world)
		if tick == 10:
			assert_eq(batch.source(), &"core", "the batch reads the core")
		for ship: Ship in ships:
			var o: FlightOutput = ship.get_flight_output()
			# Exact values, compared as such: a formatted float would hide a difference in the last bits.
			lines.append([tick, ship.global_position, ship.linear_velocity, ship.angular_velocity, ship.applied_force(),
					o.rcs_torque_b, o.group_levels[0], o.mass_flow_kg_s, o.face_error_rad])
	launcher.free()
	for ship: Ship in ships:
		ship.free()
	var batch: FlightBatch = world.get_node_or_null(NodePath(FlightBatch.NODE_NAME))
	if batch != null:
		batch.free()
	var core: Node = world.get_node_or_null(NodePath(SimCore.NODE_NAME))
	if core != null:
		core.free()
	await get_tree().physics_frame
	return lines
