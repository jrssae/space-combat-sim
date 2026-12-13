extends StandinsCase
## The battle's stand-ins: turrets and interceptors, the asteroid field, a rebase and a capital falling with the frame.

const FreeFall: GDScript = preload("res://tests/integration/test_free_fall.gd")


func test_a_capital_carries_its_class_turrets_hull_and_kind() -> void:
	var carrier: CapitalStandin = _capital(Vector3.ZERO, Factions.EARTH_ALLIANCE, &"carrier")
	var spec: Dictionary = CapitalStandin.CLASSES[&"carrier"]
	assert_eq(carrier.guns().size(), int(spec["turrets"]), "12 gun turrets on a carrier")
	assert_eq(carrier.interceptors().size(), CapitalStandin.INTERCEPTORS_PER_CAPITAL)
	assert_eq(carrier.targetable.kind, Targetable.Kind.CAPITAL)
	assert_eq(carrier.targetable.faction, Factions.EARTH_ALLIANCE)
	assert_almost_eq(carrier.length_m(), 1200.0, 1e-3)
	assert_gt(carrier.damageable.bounding_radius, 600.0, "the hull's sphere holds the whole box")
	assert_eq(carrier.linear_damp_mode, RigidBody3D.DAMP_MODE_REPLACE, "Newtonian: no damping")
	assert_eq(carrier.linear_damp, 0.0)
	assert_eq(carrier.angular_damp, 0.0)
	var scan := TreeRows.core_scan(get_tree())
	var seen: Array[Contact] = scan.contacts_for(-1, Vector3(0.0, 0.0, 3000.0), Factions.RAIDERS)
	assert_eq(seen.size(), 1, "the capital is one contact")
	assert_true(seen[0].is_ship, "a capital is a body that flies")
	assert_eq(seen[0].relation, Factions.Relation.HOSTILE)


func test_a_turret_fires_only_at_hostiles_within_four_km() -> void:
	var cap: CapitalStandin = _capital(Vector3.ZERO)
	_drone(Vector3(0.0, 2000.0, -4500.0))  # a hostile out of reach of every turret
	_drone(Vector3(0.0, 2000.0, 2500.0), Factions.EARTH_ALLIANCE)  # a friend within reach
	_drone(Vector3(2500.0, 0.0, 0.0), Factions.NEUTRAL)  # a neutral within reach
	var fired: int = 0
	for i: int in 240:
		fired += _step()
	assert_eq(fired, 0, "nothing hostile within 4 km: no shot")
	for gun: TurretStandin in cap.guns():
		assert_eq(gun.target_id, 0, "no target taken")
	_drone(Vector3(0.0, 1500.0, -2500.0))  # a hostile within reach of every turret
	for i: int in 240:
		fired += _step()
	assert_gt(fired, 0, "a hostile within 4 km draws fire")
	for bolt: Projectile in _bolts():
		assert_eq(bolt.faction, Factions.EARTH_ALLIANCE, "the capital's bolts")
		assert_eq(bolt.shooter_id, cap.get_instance_id(), "never hit their own hull")


func test_a_turret_fires_only_inside_its_gate() -> void:
	_capital(Vector3.ZERO)
	var target: TargetDrone = _drone(Vector3(3000.0, 300.0, 0.0))  # abeam: every gun must turn first
	var shots: int = 0
	var outside: int = 0
	var cap := standins.capitals()[0] as CapitalStandin
	var fastest_turn: float = 0.0
	for i: int in 600:
		var axes: Dictionary = {}
		var shots_before: Dictionary = {}
		for gun: TurretStandin in cap.guns():
			axes[gun] = gun.axis
			shots_before[gun] = gun.shots
		_step()
		for gun: TurretStandin in cap.guns():
			fastest_turn = maxf(fastest_turn, (axes[gun] as Vector3).angle_to(gun.axis))
			var fired: int = gun.shots - int(shots_before[gun])
			shots += fired
			# The gate is judged on the axis it fired along.
			if fired > 0 and gun.aim_error_rad() > TurretStandin.GATE_RAD:
				outside += 1
	assert_gt(shots, 0, "the guns came round and fired")
	assert_eq(outside, 0, "no gun fired with its aim outside the gate")
	assert_gt(fastest_turn, 0.0, "the guns turned")
	assert_lte(fastest_turn, TurretStandin.TURN_RATE_RAD_S * DT + 1e-5, "at a limited rate")
	assert_eq(target.damageable.hull.destroyed, false)


func test_an_interceptor_removes_only_hostile_bolts_within_one_and_a_half_km() -> void:
	_capital(Vector3.ZERO)
	var near: Projectile = _hostile_bolt(Vector3(0.0, 200.0, 1000.0))
	var far: Projectile = _hostile_bolt(Vector3(0.0, 2000.0, 2200.0))
	var friendly: Projectile = _hostile_bolt(Vector3(0.0, 100.0, 500.0), Factions.EARTH_ALLIANCE)
	for i: int in roundi(2.0 * TurretStandin.INTERCEPT_INTERVAL_S / DT) + 2:
		_step()
	assert_true(near.is_spent(), "a hostile bolt within 1.5 km is shot down")
	assert_false(far.is_spent(), "one beyond 1.5 km is not")
	assert_false(friendly.is_spent(), "nor a friendly one")
	assert_gt(standins.intercepts, 0, "counted")


func test_the_asteroid_field_is_static_rows_in_the_scan_and_bolts_hit_it() -> void:
	if GeneratedRocks.missing(self):
		return
	var rocks: Array[Dictionary] = [GeneratedRocks.round_rock(Vector3(0.0, 0.0, -1000.0), 50.0),
			GeneratedRocks.round_rock(Vector3(400.0, 0.0, -2000.0), 120.0)]
	var field: AsteroidBelt = standins.add_asteroids(rocks, world.to_universe(Vector3.ZERO))
	assert_eq(standins.asteroid_count(), 2)
	assert_eq(field.body_rids().size(), 2, "one static physics body per collision sphere, by RID")
	assert_eq(field.get_child_count(), 1, "one multimesh for the one shape: no mesh, physics or marker node per rock (M4-T29)")
	var scan := TreeRows.core_scan(get_tree())
	assert_eq(scan.contacts_for(-1, Vector3.ZERO, Factions.RAIDERS).size(), 0, "a rock is never a contact (M4-T29)")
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
	var bolt: Projectile = _hostile_bolt(Vector3(0.0, 0.0, -800.0))
	bolt.velocity = Vector3(0.0, 0.0, -1000.0)
	for i: int in 30:
		if bolt.is_spent():
			break
		bolt._physics_process(DT)
		resolver.resolve(DT)
	assert_eq(hits.size(), 1, "the bolt hit the rock in its path")
	if not hits.is_empty():
		assert_eq(hits[0].target_id, field.row_id(0))
		assert_almost_eq(hits[0].point.z, -950.0, 1.0, "on the rock's face")
		assert_eq(hits[0].applied, 0.0, "rocks do not break")


func test_a_rebase_shifts_every_rock_and_the_capitals() -> void:
	if GeneratedRocks.missing(self):
		return
	var rocks: Array[Dictionary] = [GeneratedRocks.mixed_rock(Vector3(100.0, 0.0, -1000.0), 40.0, 1),
			GeneratedRocks.mixed_rock(Vector3(-300.0, 50.0, -2000.0), 80.0, 2)]
	var field: AsteroidBelt = standins.add_asteroids(rocks, world.to_universe(Vector3.ZERO))
	var cap: CapitalStandin = _capital(Vector3(0.0, 0.0, 3000.0))
	var offset := Vector3(1000.0, -200.0, 500.0)
	var last: int = field.sphere_count - 1
	var row_before: Vector3 = StaticRows.position_of(field.row_id(last))
	var bodies_before: Array[Vector3] = []
	for i: int in field.sphere_count:
		bodies_before.append(field.rock_bodies().placed(i, field.global_transform).origin)
	var cap_before: Vector3 = cap.global_position
	world.rebase(offset)
	assert_almost_eq(StaticRows.position_of(field.row_id(last)).distance_to(row_before - offset), 0.0, 1e-3, "the row moved")
	assert_almost_eq(cap.global_position.distance_to(cap_before - offset), 0.0, 1e-3, "the capital moved")
	for i: int in field.sphere_count:  # no ship near, so rows only: each body comes to life where it belongs (M6-T21)
		var xform: Transform3D = field.rock_bodies().placed(i, field.global_transform)
		assert_almost_eq(xform.origin.distance_to(bodies_before[i] - offset), 0.0, 1e-3, "sphere %d's body moved" % i)
	# Headless rendering keeps no instance data, so the drawing is checked by what carries it: a multimesh per shape, every
	# rock drawn once, inside the field node the rebase moved.
	var drawn: int = 0
	for child: Node in field.get_children():
		assert_true(child is MultiMeshInstance3D, "only multimeshes under the field, and they move with it")
		if child is MultiMeshInstance3D:
			drawn += (child as MultiMeshInstance3D).multimesh.instance_count
	assert_eq(drawn, rocks.size(), "every rock drawn once")


func test_with_no_star_system_nothing_pulls() -> void:
	assert_false(world.gravity_active())
	assert_eq(world.environment_accel(Vector3(0.0, -400000.0, 0.0)), Vector3.ZERO, "no stand-in field any more: nothing pulls")


func test_a_capital_falls_with_the_frame_and_its_engines_hold_its_cruise_against_the_pull() -> void:
	assert_true(world.anchor_on_rail(FreeFall.fixture_system(), &"post"), "a low fixture orbit, inside the planet's zone")
	var at := Vector3(0.0, 0.0, -3000.0)  # 3 km along the track: the residual pulls back toward the anchor
	var cap: CapitalStandin = standins.add_capital(&"destroyer", Factions.RAIDERS, "TEST", world.to_universe(at),
			Basis.IDENTITY, Vector3(0.0, 0.0, -CapitalStandin.CRUISE_MPS))
	var pull: Vector3 = world.environment_accel(at)
	assert_gt(pull.length(), 1e-3, "the tide 3 km out")
	var force: Vector3 = cap.cruise_force(DT)
	assert_almost_eq(force / cap.mass, -pull, Vector3.ONE * 1e-6, "at cruise its engines only hold off the pull")
	cap.linear_velocity = Vector3.ZERO
	assert_lt(cap.cruise_force(DT).z, 0.0, "below cruise it thrusts along its nose")
	# Over two seconds of real ticks the pull and the engines cancel: the cruise holds (with the engines alone the pull's
	# own share would push it 0.008 m/s off).
	cap.linear_velocity = Vector3(0.0, 0.0, -CapitalStandin.CRUISE_MPS)
	for i: int in 120:
		await get_tree().physics_frame
		cap.step_engines(DT)
	assert_almost_eq(cap.linear_velocity, Vector3(0.0, 0.0, -CapitalStandin.CRUISE_MPS), Vector3.ONE * 1e-3,
			"the engines held the cruise against the pull (%s)" % cap.linear_velocity)
