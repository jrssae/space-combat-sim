extends SimCoreCase
## The native core's rows: they survive a pool release and acquire with a new handle, a rebase shifts every row once, a ship
## parked or destroyed between the resolvers leaves or keeps its row, and a new core forgets what an earlier scene freed.

func test_rows_survive_a_pool_release_and_acquire_with_a_new_handle() -> void:
	var ship: RigidBody3D = _body(Vector3(100.0, 0.0, -50.0), Factions.EARTH_ALLIANCE, "KILO 1")
	_body(Vector3(-300.0, 20.0, 400.0), Factions.RAIDERS, "R 1")
	var core: SimCore = _core()
	core.sync_now()
	var first: int = core.handle_of(ship.get_instance_id())
	assert_gt(first, 0, "an active body has a row handle")
	assert_eq(core.row_name(first), "KILO 1", "the row carries the ship's name")
	assert_eq(core.rows(), 2, "two bodies, two rows")
	# Released to the pool: hidden, not processing, its name taken away (ShipPool.release).
	_park(ship)
	(ship.get_node("Targetable") as Targetable).display_name = ""
	core.sync_now()
	assert_eq(core.rows(), 1, "a parked ship has no row")
	assert_eq(core.row_of(first), -1, "its old handle points at no row")
	# Acquired again, under a new name, at a new place.
	_unpark(ship)
	(ship.get_node("Targetable") as Targetable).display_name = "KILO 2"
	ship.global_position = Vector3(5.0, 6.0, 7.0)
	core.sync_now()
	var second: int = core.handle_of(ship.get_instance_id())
	assert_eq(core.rows(), 2, "the ship is a row again")
	assert_ne(second, first, "a ship back from the pool gets a new handle")
	assert_eq(core.row_of(first), -1, "the old handle stays dead")
	assert_eq(core.row_name(second), "KILO 2", "the row carries the new name")
	assert_eq(core.row_position(second), Vector3(5.0, 6.0, 7.0), "and the new place")
	_assert_same_rows(ContactScan.shared(get_tree()), TreeRows.scan(get_tree()), "the scan after the reuse")


func test_the_slot_map_stays_bounded_over_spawn_and_release_cycles_and_refuses_an_old_handle() -> void:
	_body(Vector3(-300.0, 20.0, 400.0), Factions.RAIDERS, "ANCHOR")
	var core: SimCore = _core()
	core.sync_now()
	var first: int = 0
	var most: int = 0
	for cycle: int in 300:
		var body: RigidBody3D = _body(Vector3(100.0 + float(cycle), 0.0, -50.0), Factions.EARTH_ALLIANCE, "R %d" % cycle)
		core.sync_now()
		var handle: int = core.handle_of(body.get_instance_id())
		assert_gt(handle, 0, "cycle %d: the new body has a row" % cycle)
		if cycle == 0:
			first = handle
		most = maxi(most, int(core.core.slot_count()))
		body.get_parent().remove_child(body)
		body.free()
		core.sync_now()
	assert_lte(most, 4, "the slot map never holds more than the live members (a marker and a hull each for the anchor and one body): %d" % most)
	assert_eq(int(core.core.slot_count()), 2, "only the anchor's two are left after 300 bodies came and went")
	var reused: RigidBody3D = _body(Vector3(7.0, 8.0, 9.0), Factions.EARTH_ALLIANCE, "REUSED")
	core.sync_now()
	var again: int = core.handle_of(reused.get_instance_id())
	assert_eq(again >> 32, first >> 32, "the new body took the first body's slot")
	assert_ne(again, first, "with a later generation, so the old handle is not the new row's")
	assert_eq(core.row_of(first), -1, "the old handle to the reused slot is refused")
	assert_eq(core.row_name(again), "REUSED", "and the new handle reads the new row")


func test_a_rebase_shifts_every_row_once() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 15
	var bodies: Array[Node3D] = _crowd(rng, 40, 30, 20)
	var core: SimCore = _core()
	core.sync_now()
	var before: PackedVector3Array = core.body_positions()
	var bolts_before: PackedVector3Array = core.bolt_positions()
	var offset := Vector3(4321.5, -17.25, 2000.125)
	world.rebase(offset)
	var after: PackedVector3Array = core.body_positions()
	assert_eq(after.size(), before.size(), "the same rows")
	var ids: PackedInt64Array = core.body_ids()
	var wrong: int = 0
	for i: int in after.size():
		var node := instance_from_id(ids[i]) as Node3D
		if after[i] != before[i] - offset or (node != null and after[i] != node.global_position):
			wrong += 1
	assert_eq(wrong, 0, "every body row moved by the shift, once, to where its node is")
	var bolts_after: PackedVector3Array = core.bolt_positions()
	wrong = 0
	for i: int in bolts_after.size():
		if bolts_after[i] != bolts_before[i] - offset:
			wrong += 1
	assert_eq(wrong, 0, "every bolt row moved by the shift, once")
	core.sync_now()
	var next: PackedVector3Array = core.body_positions()
	assert_eq(next, after, "the next sync reads the nodes where the shift left them: no second move")
	assert_eq(core.static_positions(), StaticRows.positions, "the static rows follow StaticRows' own shift")
	_assert_same_rows(ContactScan.shared(get_tree()), TreeRows.scan(get_tree()), "the scan after the rebase")
	assert_true(bodies.size() > 0, "a crowd was made")


func test_a_hull_destroyed_between_the_resolvers_leaves_the_ram_rows() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 2102
	PortableBasis.begin()
	var hits := HitResolver.new()
	hits.name = "HitResolver"
	add_child_autofree(hits)
	var rams := RamResolver.new()
	rams.name = "RamResolver"
	rams.world = world
	add_child_autofree(rams)
	var bodies: Array[Node3D] = _crowd(rng, 30, 20, 0)
	# Crowd a few so there are pairs.
	for i: int in 8:
		var body := bodies[i] as RigidBody3D
		if body != null:
			body.global_position = Vector3(rng.randf_range(-40.0, 40.0), rng.randf_range(-10.0, 10.0), rng.randf_range(-40.0, 40.0))
			body.linear_velocity = Vector3(rng.randf_range(-600.0, 600.0), 0.0, rng.randf_range(-600.0, 600.0))
	var core: SimCore = _core()
	core.sync_now()
	var delta: float = 1.0 / 60.0
	# The hit resolver (200) reads the tick's bolts, then one of its hits kills a hull; the ram resolver (210) must not see it.
	hits.broad_phase_pairs(delta)
	var victim: Node3D = bodies[0] if bodies[0] is RigidBody3D else bodies[1]
	_kill(victim)
	assert_false(Damageable.of(victim).is_active(), "the hull is destroyed")
	var from_core: PackedInt64Array = rams.broad_phase_pairs(delta, PackedInt64Array())
	var core_count: int = rams.hulls_last_tick
	var own: Variant = ParityFixture.stored(FIXTURE, "ram_rows_after_a_kill")
	assert_eq(ParityFixture.encode([from_core, core_count]), own,
			"the destroyed hull is out of the core's hull rows and the pairs are the tree walk's (recorded)")
	assert_eq(PortableBasis.finish("sim_core_ram_rows_after_a_kill"), 0, "the portable bases are the engine's (M9-T05)")


func test_a_ship_parked_after_the_resync_and_back_the_next_tick_gets_a_new_handle() -> void:
	var ship: RigidBody3D = _body(Vector3(100.0, 0.0, -50.0), Factions.EARTH_ALLIANCE, "KILO 1")
	_body(Vector3(-300.0, 20.0, 400.0), Factions.RAIDERS, "R 1")
	var core: SimCore = _core()
	core.sync_now()  # tick N's first sync
	core.sync_bolts_now()  # tick N's resync (the hit resolver's)
	var first: int = core.handle_of(ship.get_instance_id())
	_park(ship)  # released later in tick N (after the resync)
	core.sync_now()  # tick N+1's first sync: the ship sits it out
	assert_eq(core.row_of(first), -1, "a parked ship has no row")
	_unpark(ship)  # acquired again at -5 of tick N+1
	core.sync_bolts_now()  # tick N+1's resync gives it its row
	var second: int = core.handle_of(ship.get_instance_id())
	assert_gt(second, 0, "the ship is a row again")
	assert_ne(second, first, "a ship that sat out one first sync comes back as a new row")
	assert_eq(core.row_of(first), -1, "the old handle stays dead")


func test_a_ship_back_from_the_pool_after_a_broadcast_scan_keeps_its_own_body() -> void:
	# M4-T44 (F3): the broadcast scan builds rows of its own and must leave the core's rid column alone, or a ship that
	# comes back from the pool mid-tick reads its ram contacts from a broadcaster's body.
	var ship: RigidBody3D = _body(Vector3(100.0, 0.0, -50.0), Factions.EARTH_ALLIANCE, "KILO 1")
	var buoy: RigidBody3D = _body(Vector3(-300.0, 20.0, 400.0), Factions.NEUTRAL, "BUOY")
	var marker := buoy.get_node("Targetable") as Targetable
	marker.broadcast_range_m = 1.0e6
	_park(ship)
	var core: SimCore = _core()
	core.sync_now()  # the tick's first sync, the ship still in the pool
	var heard: Array = core.core.select(PackedInt64Array([marker.get_instance_id()]))
	assert_gt(heard.size(), 0, "the broadcast scan answered")
	_unpark(ship)  # acquired from the pool mid-tick
	core.sync_bolts_now()  # the hit resolver's resync gives it a late row
	var handle: int = core.handle_of(ship.get_instance_id())
	assert_gt(handle, 0, "the ship is a row again")
	assert_eq(core.core.row_rid(core.row_of(handle)), ship.get_rid(), "its row reads its own body")
	assert_eq(core.core.row_rid(core.row_of(core.handle_of(buoy.get_instance_id()))), buoy.get_rid(),
			"and the broadcaster's row its own")


# Code review 2026-11-12: the civilian set kept every ship id ever marked; a new core drops the ones freed since.
func test_a_new_core_forgets_civilians_freed_with_an_earlier_scene() -> void:
	var gone := Node3D.new()
	var gone_id: int = gone.get_instance_id()
	SimCore.set_civilian(gone_id, true)
	gone.free()
	var old: Node = world.get_node_or_null(NodePath(SimCore.NODE_NAME))
	if old != null:
		old.free()  # one core per world: the next one is made below, as a new scene's would be
	SimCore.attach(world)
	await get_tree().process_frame
	assert_false(SimCore._civilians.has(gone_id), "a freed ship's id leaves the set")
