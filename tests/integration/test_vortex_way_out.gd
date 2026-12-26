extends GutTest
## Every ship comes out of a jump vortex at 300 m/s, keeps that until its stern is out of the mouth, then slows smoothly to 60 m/s; ships
## behind each other never close up in the funnel and stay clear of each other as they slow down.

const RAIDER_SPEC: String = "res://assets/ships/raider_delta_v.tres"

var world: WorldFrame
var projectiles: Node3D
var transits: VortexTransits


func before_each() -> void:
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)
	transits = VortexTransits.attach(world)
	Engine.physics_ticks_per_second = 240
	Engine.time_scale = 4.0
	Engine.max_physics_steps_per_frame = 32


func after_each() -> void:
	Engine.physics_ticks_per_second = 60
	Engine.time_scale = 1.0
	Engine.max_physics_steps_per_frame = 8


func _raider(label: String, at: Vector3) -> Ship:
	var made: Combatant = ShipAssembly.build(load(RAIDER_SPEC) as ShipSpec, world, projectiles, {
			ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_DISPLAY_NAME: label, ShipAssembly.OPT_AI: true})
	world.spawn(made.ship, world.to_universe(at))
	return made.ship


func _capital(type: StringName, at: Vector3 = Vector3.ZERO) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
	world.spawn(cap, world.to_universe(at), Basis.IDENTITY)
	return cap


func _open(fit: VortexFit, own: bool) -> JumpVortex:
	var vortex: JumpVortex = JumpVortex.create({}, own, false)
	world.add_child(vortex)
	vortex.open_at(Transform3D(Basis.IDENTITY, Vector3.ZERO), fit, JumpVortex.Direction.ARRIVAL, 60.0)
	return vortex


# Brings `body` out of `vortex` and checks its speed all the way.
func _check(body: RigidBody3D, vortex: JumpVortex, half_m: float, label: String) -> void:
	assert_true(transits.begin_arrival(body, vortex, Vector3.ZERO, Vector3(0.0, 0.0, -200.0), true))
	half_m = maxf(half_m, (transits._by_body[body] as VortexPassage).half_length_m)  # as far as its stern really reaches
	var began: float = SimClock.now()
	var in_funnel := Vector2(INF, 0.0)  # its slowest and fastest there
	var before: float = INF
	var rises: float = 0.0
	var steepest: float = 0.0
	var at_s: float = 0.0
	while transits.is_passing(body) and SimClock.now() - began < 40.0:
		await get_tree().physics_frame
		if transits.scale_of(body) <= VortexTransit.HELD_SCALE or not transits.is_passing(body):
			continue
		var mps: float = body.linear_velocity.length()
		if body.global_position.z > -half_m + 5.0:
			in_funnel = Vector2(minf(in_funnel.x, mps), maxf(in_funnel.y, mps))
		elif before < INF:
			rises = maxf(rises, mps - before)
			steepest = maxf(steepest, before - mps)
		before = mps
		at_s = SimClock.now()
	gut.p("exit %-26s %.0f to %.0f m/s until clear, then to %.0f, %.0f m before the mouth" % [label, in_funnel.x, in_funnel.y,
			body.linear_velocity.length(), -body.global_position.z])
	assert_almost_eq(in_funnel.x, JumpPassageRules.EXIT_MPS, 2.0, "%s: no slower in the funnel" % label)
	assert_almost_eq(in_funnel.y, JumpPassageRules.EXIT_MPS, 2.0, "%s: no faster" % label)
	assert_almost_eq(body.linear_velocity.length(), JumpPassageRules.SETTLE_MPS, 2.0, "%s: slowed down" % label)
	assert_lt(rises, 0.5, "%s: only ever slower" % label)
	assert_lt(steepest, 1.6 * 240.0 / JumpPassageRules.BRAKE_S / 60.0, "%s: smoothly" % label)
	assert_almost_eq(-body.global_position.z, half_m + JumpPassageRules.brake_m(), 15.0, "%s: where it has slowed down" % label)
	vortex.stop()
	vortex.queue_free()


func test_a_ship_bursts_out_and_slows_down_once_it_is_clear() -> void:
	var gate_fit: VortexFit = VortexFit.for_gate(JSON.parse_string(FileAccess.get_file_as_string("res://assets/generated/jumpgate/hardpoints.json")))
	var ship: Ship = _raider("RAIDER 1", Vector3(0.0, 0.0, 9000.0))
	var half_m: float = Damageable.of(ship).bounding_radius
	await _check(ship, _open(gate_fit, false), half_m, "fighter, gate")
	ship.reset_to(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 9000.0)))
	await _check(ship, _open(VortexFit.new(400.0, 900.0), true), half_m, "fighter, a ship's point")
	ship.reset_to(Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 19000.0)))
	for type: StringName in [&"ea_hyperion", &"narn_gquan"]:
		var cap: CapitalShip = _capital(type, Vector3(0.0, 0.0, 9000.0))
		await _check(cap, _open(gate_fit, false), cap.half_extents().z, "%s, gate" % type)
		cap.global_position = Vector3(0.0, 0.0, 9000.0)
		await _check(cap, _open(VortexFit.for_ship(cap.widest_m(), cap.length_m()), true), cap.half_extents().z, "%s, own point" % type)
		cap.queue_free()


# `bodies` come out one behind the other, `after` s after the first: the least room between two hulls in a row, m.
func _in_a_row(bodies: Array[RigidBody3D], halves: PackedFloat64Array, after: PackedFloat64Array, fit: VortexFit, label: String) -> void:
	var vortex: JumpVortex = _open(fit, true)
	for k: int in bodies.size():
		assert_true(transits.begin_arrival(bodies[k], vortex, Vector3.ZERO, Vector3(0.0, 0.0, -60.0), true, false, after[k]))
	var began: float = SimClock.now()
	var least_m: float = INF
	var gained: float = 0.0  # on the one ahead while both are in the funnel, m/s
	while SimClock.now() - began < 60.0:
		await get_tree().physics_frame
		var busy: bool = false
		for k: int in bodies.size():
			busy = busy or transits.is_passing(bodies[k])
			if bodies[k] is CapitalShip and not transits.is_passing(bodies[k]):
				(bodies[k] as CapitalShip).set_course(Vector3.FORWARD, Vector3.FORWARD * JumpPassageRules.SETTLE_MPS)  # it flies on
			if k == 0 or transits.scale_of(bodies[k]) <= VortexTransit.HELD_SCALE:
				continue
			var ahead: RigidBody3D = bodies[k - 1]
			least_m = minf(least_m, bodies[k].global_position.z - ahead.global_position.z - halves[k] * transits.scale_of(bodies[k])
					- halves[k - 1] * transits.scale_of(ahead))
			if ahead.global_position.z > -halves[k - 1]:
				gained = maxf(gained, ahead.linear_velocity.z - bodies[k].linear_velocity.z)
		if not busy:
			break
	gut.p("room %-24s least %.0f m between two hulls, gained %.1f m/s in the funnel" % [label, least_m, gained])
	assert_gt(least_m, 0.0, "%s: never into the one ahead" % label)
	assert_lt(gained, 1.0, "%s: no faster than the one ahead" % label)
	vortex.stop()
	vortex.queue_free()


func test_a_ship_behind_never_catches_up() -> void:
	var wing: Array[RigidBody3D] = []
	var halves := PackedFloat64Array()
	for k: int in 4:
		wing.append(_raider("RAIDER %d" % (k + 1), Vector3(500.0 * k, 0.0, 9000.0)))
		halves.append(Damageable.of(wing[k]).bounding_radius)
	await _in_a_row(wing, halves, PackedFloat64Array([0.0, 1.5, 3.0, 4.5]), VortexFit.new(400.0, 900.0), "a wing in a row")
	for body: RigidBody3D in wing:
		body.queue_free()
	var types: Array[StringName] = [&"ea_hyperion", &"narn_gquan", &"ea_hyperion"]
	var caps: Array[RigidBody3D] = []
	halves.clear()
	for k: int in types.size():
		caps.append(_capital(types[k], Vector3(3000.0 * k, 0.0, 9000.0)))
		halves.append((caps[k] as CapitalShip).half_extents().z)
	var after := PackedFloat64Array([0.0])
	for k: int in range(1, types.size()):  # as `FleetShare` spaces rows that come out at 60 m/s
		after.append(after[k - 1] + (halves[k - 1] + halves[k] + FleetLanes.GAP_M) / JumpPassageRules.SETTLE_MPS)
	await _in_a_row(caps, halves, after, VortexFit.new(700.0, 1500.0), "warships in a row")
