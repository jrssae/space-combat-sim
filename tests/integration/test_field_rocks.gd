extends FieldCase
## The bench's rock field: static rows a bolt hits, and a rebase of the rocks beside a capital.


func test_the_asteroid_field_is_static_rows_in_the_scan_and_bolts_hit_it() -> void:
	if GeneratedRocks.missing(self):
		return
	var rocks: Array[Dictionary] = [GeneratedRocks.round_rock(Vector3(0.0, 0.0, -1000.0), 50.0),
			GeneratedRocks.round_rock(Vector3(400.0, 0.0, -2000.0), 120.0)]
	var belt: AsteroidBelt = field.add_asteroids(rocks, world.to_universe(Vector3.ZERO))
	assert_eq(field.asteroid_count(), 2)
	assert_eq(belt.body_rids().size(), 2, "one static physics body per collision sphere, by RID")
	assert_eq(belt.get_child_count(), 1, "one multimesh for the one shape: no mesh, physics or marker node per rock")
	var scan := TreeRows.core_scan(get_tree())
	assert_eq(scan.contacts_for(-1, Vector3.ZERO, Factions.RAIDERS).size(), 0, "a rock is never a contact")
	var seen: Array[Contact] = scan.statics_for(-1, Vector3.ZERO, Factions.RAIDERS, 4)
	assert_eq(seen.size(), 2, "every rock is a static row, an obstacle for every side")
	for c: Contact in seen:
		assert_false(c.is_ship, "a rock is a static row, not a ship")
		assert_eq(c.kind, BodyKind.STATIC)
		assert_eq(c.velocity, Vector3.ZERO)
		assert_true(absf(c.bounding_radius - 50.0) < 1e-6 or absf(c.bounding_radius - 120.0) < 1e-6, "with its own size")
	var resolver := HitResolver.new()
	add_child_autofree(resolver)
	resolver.set_physics_process(false)
	var hits: Array[HitInfo] = []
	resolver.hit_resolved.connect(func(info: HitInfo) -> void: hits.append(info))
	var bolt: Projectile = _bolt(Vector3(0.0, 0.0, -800.0))
	bolt.velocity = Vector3(0.0, 0.0, -1000.0)
	for i: int in 30:
		if bolt.is_spent():
			break
		bolt._physics_process(DT)
		resolver.resolve(DT)
	assert_eq(hits.size(), 1, "the bolt hit the rock in its path")
	if not hits.is_empty():
		assert_eq(hits[0].target_id, belt.row_id(0))
		assert_almost_eq(hits[0].point.z, -950.0, 1.0, "on the rock's face")
		assert_eq(hits[0].applied, 0.0, "rocks do not break")


func test_a_rebase_shifts_every_rock_and_a_capital() -> void:
	if GeneratedRocks.missing(self):
		return
	var rocks: Array[Dictionary] = [GeneratedRocks.mixed_rock(Vector3(100.0, 0.0, -1000.0), 40.0, 1),
			GeneratedRocks.mixed_rock(Vector3(-300.0, 50.0, -2000.0), 80.0, 2)]
	var belt: AsteroidBelt = field.add_asteroids(rocks, world.to_universe(Vector3.ZERO))
	var cap: BoxCapital = BoxCapital.create(&"cruiser", Factions.EARTH_ALLIANCE, "CRUISER", Vector3.ZERO)
	world.spawn(cap, world.to_universe(Vector3(0.0, 0.0, 3000.0)))
	var offset := Vector3(1000.0, -200.0, 500.0)
	var last: int = belt.sphere_count - 1
	var row_before: Vector3 = StaticRows.position_of(belt.row_id(last))
	var bodies_before: Array[Vector3] = []
	for i: int in belt.sphere_count:
		bodies_before.append(belt.rock_bodies().placed(i, belt.global_transform).origin)
	var cap_before: Vector3 = cap.global_position
	world.rebase(offset)
	assert_almost_eq(StaticRows.position_of(belt.row_id(last)).distance_to(row_before - offset), 0.0, 1e-3, "the row moved")
	assert_almost_eq(cap.global_position.distance_to(cap_before - offset), 0.0, 1e-3, "the capital moved")
	for i: int in belt.sphere_count:  # no ship near, so rows only: each body comes to life where it belongs
		var xform: Transform3D = belt.rock_bodies().placed(i, belt.global_transform)
		assert_almost_eq(xform.origin.distance_to(bodies_before[i] - offset), 0.0, 1e-3, "sphere %d's body moved" % i)
	# Headless rendering keeps no instance data, so the drawing is checked by what carries it: a multimesh per shape, every
	# rock drawn once, inside the field node the rebase moved.
	var drawn: int = 0
	for child: Node in belt.get_children():
		assert_true(child is MultiMeshInstance3D, "only multimeshes under the field, and they move with it")
		if child is MultiMeshInstance3D:
			drawn += (child as MultiMeshInstance3D).multimesh.instance_count
	assert_eq(drawn, rocks.size(), "every rock drawn once")


func test_with_no_star_system_nothing_pulls() -> void:
	assert_false(world.gravity_active())
	assert_eq(world.environment_accel(Vector3(0.0, -400000.0, 0.0)), Vector3.ZERO, "nothing pulls")
