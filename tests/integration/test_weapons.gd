extends WeaponsCase
## PulseCannon and Projectile, the bolt: its materials, how it spawns (place, velocity, shape) and its lifetime.


# --- materials ------------------------------------------------------------------------------------------------


func test_materials_are_unshaded_additive_and_emissive() -> void:
	for material_name: String in ["thruster_glow", "thruster_plume", "projectile", "muzzle_flash"]:
		var material := load(MATERIAL_DIR + material_name + ".tres") as StandardMaterial3D
		assert_not_null(material, "%s.tres loads as a StandardMaterial3D" % material_name)
		if material == null:
			continue
		assert_eq(material.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "%s unshaded" % material_name)
		assert_eq(material.blend_mode, BaseMaterial3D.BLEND_MODE_ADD, "%s additive" % material_name)
		assert_ne(material.transparency, BaseMaterial3D.TRANSPARENCY_DISABLED, "%s blends" % material_name)
		assert_true(material.emission_enabled, "%s emissive" % material_name)


func test_flash_material_billboards_and_keeps_scale() -> void:
	var material := load(MATERIAL_DIR + "muzzle_flash.tres") as StandardMaterial3D
	assert_eq(material.billboard_mode, BaseMaterial3D.BILLBOARD_ENABLED)
	assert_true(material.billboard_keep_scale, "keeps the node scale so the flash can grow")
	assert_not_null(material.albedo_texture, "has its soft round falloff")


func test_thruster_materials_are_tied_to_the_nozzle_axis_not_the_camera() -> void:
	for material_name: String in ["thruster_glow", "thruster_plume"]:
		var material := load(MATERIAL_DIR + material_name + ".tres") as StandardMaterial3D
		assert_eq(material.billboard_mode, BaseMaterial3D.BILLBOARD_DISABLED, "%s does not billboard" % material_name)
		assert_eq(material.cull_mode, BaseMaterial3D.CULL_DISABLED, "%s shows both sides of the plume" % material_name)
	assert_not_null((load(MATERIAL_DIR + "thruster_glow.tres") as StandardMaterial3D).albedo_texture, "the core disc has its soft falloff")
	assert_true((load(MATERIAL_DIR + "thruster_plume.tres") as StandardMaterial3D).vertex_color_use_as_albedo, "plume fades by vertex alpha")


# --- spawning (AC7) -------------------------------------------------------------------------------------------


func test_nothing_spawns_while_the_trigger_is_up() -> void:
	for i: int in 30:
		_tick()
	assert_eq(_bolts().size(), 0)
	assert_eq(fired_muzzles.size(), 0)


func test_projectile_spawns_at_the_muzzle() -> void:
	cmd.fire = true
	_tick()
	var bolts: Array[Projectile] = _bolts()
	assert_eq(bolts.size(), 1, "the first shot comes out on the press")
	assert_eq(fired_muzzles, [0] as Array[int], "ALTERNATING starts at muzzle 0")
	var expected: Vector3 = body.global_transform * muzzle_local[0]
	assert_almost_eq(bolts[0].global_position, expected, _vec_tol(1e-4), "at the muzzle's world position")
	assert_almost_eq(bolts[0].global_position, muzzle_nodes[0].global_position, _vec_tol(1e-4))
	assert_eq(bolts[0].get_parent(), projectiles_node, "under World/Projectiles, not under the ship")


func test_projectile_velocity_is_body_velocity_plus_400_forward() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	var forward: Vector3 = -body.global_basis.z
	assert_almost_eq(bolt.velocity, body.linear_velocity + forward * SPEED_MPS, _vec_tol(1e-3))
	assert_almost_eq((bolt.velocity - body.linear_velocity).length(), SPEED_MPS, 1e-3, "1000 m/s relative to the shooter")
	assert_almost_eq(bolt.velocity.dot(forward), body.linear_velocity.dot(forward) + SPEED_MPS, 1e-3)
	assert_ne(body.linear_velocity, Vector3.ZERO, "the stand-in really is moving")


func test_a_stationary_ship_fires_at_400_along_its_nose() -> void:
	body.linear_velocity = Vector3.ZERO
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_almost_eq(bolt.velocity, -body.global_basis.z * SPEED_MPS, _vec_tol(1e-3))


func test_muzzle_speed_is_tunable() -> void:
	cannon.muzzle_speed_mps = 250.0
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_almost_eq((bolt.velocity - body.linear_velocity).length(), 250.0, 1e-3)


func test_projectile_is_oriented_along_its_velocity() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_almost_eq(-bolt.global_basis.z, bolt.velocity.normalized(), _vec_tol(1e-4))
	assert_almost_eq(bolt.global_basis.get_scale(), Vector3.ONE, _vec_tol(1e-4), "the bolt is not stretched by the launch")


func test_projectile_is_a_thin_teardrop_with_its_head_forward_and_its_tail_behind() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	var mesh_node := bolt.get_node("Bolt") as MeshInstance3D
	assert_not_null(mesh_node)
	assert_true(mesh_node.mesh is ArrayMesh)
	assert_same(mesh_node.mesh, Projectile.bolt_mesh(1.5, 0.05), "the scene's default is the pulse cannon's teardrop")
	# The mesh's own shape: at the shot its tail is drawn shortened (M7-T52 fix round, the next test).
	var box: AABB = Transform3D(mesh_node.transform.basis.orthonormalized(), mesh_node.position) * mesh_node.get_aabb()
	var head: float = BoltShape.head_radius(0.05)
	# Ten sides round, so across a flat it is a little under the head's diameter.
	assert_between(box.size.x, 2.0 * head * cos(PI / BoltShape.SIDES) - 1e-4, 2.0 * head + 1e-4, "0.2 m across the head")
	assert_between(box.size.y, 2.0 * head * cos(PI / BoltShape.SIDES) - 1e-4, 2.0 * head + 1e-4)
	assert_almost_eq(box.size.z, BoltShape.total_length(1.5, 0.05), 1e-3, "about 2 m along Z")
	assert_almost_eq(box.position.z, -head, 1e-3, "the head leads down -Z, the flight direction")
	assert_almost_eq(box.end.z, BoltShape.total_length(1.5, 0.05) - head, 1e-3, "the tail trails behind")
	var material := mesh_node.mesh.surface_get_material(0) as StandardMaterial3D
	assert_not_null(material)
	assert_eq(material.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED)
	assert_eq(material.blend_mode, BaseMaterial3D.BLEND_MODE_ADD)


func test_a_bolts_drawn_tail_grows_out_of_the_muzzle() -> void:
	# M7-T52 fix round: drawn whole at the shot, the teardrop's tail started behind the gun. It is drawn no longer than the bolt
	# has flown, so no part of it is ever behind the muzzle, and it is all there once the bolt has flown its length.
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	var mesh_node := bolt.get_node("Bolt") as MeshInstance3D
	var muzzle: Vector3 = bolt.global_position
	var ahead: Vector3 = bolt.velocity.normalized()
	var tail_m: float = BoltShape.tail_length(1.5, 0.05)
	var shares: Array[float] = []
	for step: int in 8:
		var tip: Vector3 = mesh_node.global_transform * Vector3(0.0, tail_m, 0.0)  # the mesh's +Y is its tail
		var flown: float = bolt.global_position.distance_to(muzzle)
		assert_gte((tip - muzzle).dot(ahead), -Projectile.MIN_TAIL_SHARE * tail_m - 1e-3, "step %d: the tail's tip is not behind the muzzle" % step)
		assert_almost_eq(bolt.tail_share(), clampf(flown / tail_m, Projectile.MIN_TAIL_SHARE, 1.0), 1e-4, "as long as it has flown")
		assert_almost_eq(mesh_node.scale.x, 1.0, 1e-6, "the head keeps its size")
		shares.append(bolt.tail_share())
		bolt._physics_process(0.0004)  # about half a metre a step
	assert_lt(shares[0], 0.01, "no tail at the muzzle")
	assert_gt(shares[2], 0.2, "it grows")
	assert_eq(shares[-1], 1.0, "then shows all of it")


func test_a_zero_velocity_launch_keeps_a_valid_orientation() -> void:
	# A ship flying backwards at exactly the muzzle speed leaves a stationary bolt; its orientation must not break.
	body.linear_velocity = body.global_basis.z * SPEED_MPS
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_almost_eq(bolt.velocity, Vector3.ZERO, _vec_tol(1e-3))
	assert_true(bolt.global_basis.is_finite())


func test_projectile_moves_in_a_straight_line_at_its_velocity() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	bolt.set_physics_process(false)
	var start: Vector3 = bolt.global_position
	var velocity: Vector3 = bolt.velocity
	bolt._physics_process(0.5)
	assert_almost_eq(bolt.global_position, start + velocity * 0.5, _vec_tol(1e-3))
	bolt._physics_process(0.25)
	assert_almost_eq(bolt.global_position, start + velocity * 0.75, _vec_tol(1e-3))
	assert_eq(bolt.velocity, velocity, "kinematic: nothing changes the velocity")


func test_projectile_keeps_flying_after_the_ship_turns_away() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	var velocity: Vector3 = bolt.velocity
	body.global_transform = Transform3D(Basis.from_euler(Vector3(-1.0, 0.2, 2.0)), Vector3(900.0, 0.0, 0.0))
	bolt.set_physics_process(false)
	var start: Vector3 = bolt.global_position
	bolt._physics_process(1.0)
	assert_almost_eq(bolt.global_position, start + velocity, _vec_tol(1e-3), "independent of the ship once launched")


# --- lifetime -------------------------------------------------------------------------------------------------


func test_projectile_expires_four_seconds_after_launch() -> void:
	cmd.fire = true
	var launched_at: float = SimClock.now() + DT
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_almost_eq(bolt.lifetime_s, LIFETIME_S, 1e-9)
	assert_almost_eq(bolt.expires_at_s, launched_at + LIFETIME_S, 1e-9)
	assert_false(bolt.is_expired(launched_at + LIFETIME_S - 0.001))
	assert_true(bolt.is_expired(launched_at + LIFETIME_S))


func test_projectile_frees_itself_after_four_seconds_of_sim_time() -> void:
	cmd.fire = true
	_tick()
	cmd.fire = false
	var bolt: Projectile = _bolts()[0]
	SimClock.advance(LIFETIME_S - 0.5)
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_true(is_instance_valid(bolt) and not bolt.is_queued_for_deletion(), "still flying at 3.5 s")
	SimClock.advance(1.0)
	await get_tree().physics_frame
	await get_tree().physics_frame
	await get_tree().process_frame
	assert_false(is_instance_valid(bolt), "gone after 4 s")
	assert_eq(_bolts().size(), 0)


func test_lifetime_follows_the_sim_clock_not_the_wall_clock() -> void:
	cmd.fire = true
	_tick()
	cmd.fire = false
	var bolt: Projectile = _bolts()[0]
	for i: int in 10:  # plenty of real frames; the sim clock is frozen
		await get_tree().physics_frame
	assert_true(is_instance_valid(bolt) and not bolt.is_queued_for_deletion(), "a frozen clock keeps it alive")


func test_projectile_is_in_world_shiftable_and_follows_a_rebase() -> void:
	cmd.fire = true
	_tick()
	var bolt: Projectile = _bolts()[0]
	assert_true(bolt.is_in_group(WorldFrame.SHIFTABLE_GROUP))
	var before: Vector3 = bolt.global_position
	var universe_before: UniversePos = world.to_universe(before)
	world.rebase(Vector3(1000.0, -50.0, 25.0))
	assert_almost_eq(bolt.global_position, before - Vector3(1000.0, -50.0, 25.0), _vec_tol(1e-3))
	var universe_after: UniversePos = world.to_universe(bolt.global_position)
	assert_almost_eq(universe_after.distance_to(universe_before), 0.0, 1e-3, "same place in the universe")
