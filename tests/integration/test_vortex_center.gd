extends GutTest
## Every ship that goes down a jump vortex ends in the middle of the black ring at its base, wherever in the mouth it went in and
## however it drifted: fighters and capitals, by a gate and by a ship's own point, carried and flown. Ships side by side close up
## round the middle without touching.

const RAIDER_SPEC: String = "res://assets/ships/raider_delta_v.tres"
## A lone ship's middle, off the axis as it vanishes: shares of the ring's radius.
const MISS_MOST: float = 0.05
const HULLS: Array[StringName] = [&"ea_hyperion", &"ea_omega", &"narn_gquan"]
## Where in the mouth they go in, shares of its half axes.
const PLACES: Array[Vector2] = [Vector2.ZERO, Vector2(0.3, 0.0), Vector2(0.0, -0.6), Vector2(-0.5, 0.5), Vector2(0.85, 0.0)]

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


func _raider(label: String) -> Ship:
	var made: Combatant = ShipAssembly.build(load(RAIDER_SPEC) as ShipSpec, world, projectiles, {
			ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_DISPLAY_NAME: label, ShipAssembly.OPT_AI: true})
	world.spawn(made.ship, world.to_universe(Vector3(0.0, 0.0, 9000.0)))
	return made.ship


func _capital(type: StringName) -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(type, Factions.EARTH_ALLIANCE, String(type), Vector3.ZERO)
	world.spawn(cap, world.to_universe(Vector3(0.0, 0.0, 9000.0)), Basis.IDENTITY)
	return cap


func _open(fit: VortexFit, own: bool) -> JumpVortex:
	var vortex: JumpVortex = JumpVortex.create({}, own, false)
	world.add_child(vortex)
	vortex.open_at(Transform3D(Basis.IDENTITY, Vector3.ZERO), fit, JumpVortex.Direction.DEPARTURE, 30.0)
	for i: int in 2400:
		if vortex.is_open_for(JumpVortex.Direction.DEPARTURE):
			break
		await get_tree().physics_frame
	return vortex


# Sends `body` down `vortex` from `at` in its mouth, m, drifting at `drift` across it; `out` gets where it vanished.
func _send(body: RigidBody3D, vortex: JumpVortex, at: Vector2, drift: Vector2, swallow_s: float, out: Dictionary) -> void:
	var pose := Transform3D(Basis.looking_at(Vector3.BACK, Vector3.UP), Vector3(at.x, at.y, 0.0))
	if body is Ship:
		(body as Ship).reset_to(pose)
	else:
		body.global_transform = pose
	body.linear_velocity = Vector3(drift.x, drift.y, 150.0)
	body.reset_physics_interpolation()
	assert_true(transits.begin_departure(body, vortex, func(b: Node3D) -> void:
		out[b] = vortex.true_frame().affine_inverse() * b.global_position, swallow_s))


# Far from the next vortex, whose forming would destroy a ship standing in it.
func _park(body: RigidBody3D) -> void:
	var pose := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, 9000.0))
	if body is Ship:
		(body as Ship).reset_to(pose)
	else:
		body.global_transform = pose
	body.linear_velocity = Vector3.ZERO


func _gate_fit() -> VortexFit:
	return VortexFit.for_gate(JSON.parse_string(FileAccess.get_file_as_string("res://assets/generated/jumpgate/hardpoints.json")))


# Sends `body` in at every place, one after the other; returns the worst miss, a share of the ring's radius.
func _worst_miss(body: RigidBody3D, fit: VortexFit, own: bool, swallow_s: float, label: String) -> float:
	var worst: float = 0.0
	var misses := PackedStringArray()
	var vortex: JumpVortex = await _open(fit, own)
	for place: Vector2 in PLACES:
		var out: Dictionary = {}
		_send(body, vortex, place * fit.semi_axes(), Vector2(12.0, -8.0), swallow_s, out)
		var began: float = SimClock.now()
		while out.is_empty() and SimClock.now() - began < 40.0:
			vortex.extend(5.0)
			await get_tree().physics_frame
		assert_eq(out.size(), 1, "%s went through" % label)
		if out.is_empty():
			break
		var miss: float = Vector2(out[body].x, out[body].y).length() / VortexTransit.ring_radius_m(fit)
		misses.append("%.2f" % miss)
		worst = maxf(worst, miss)
	gut.p("miss %-34s %s of the ring's radius (%.0f m)" % [label, " ".join(misses), VortexTransit.ring_radius_m(fit)])
	vortex.stop()
	vortex.queue_free()
	_park(body)
	return worst


func test_a_fighter_ends_in_the_middle_of_the_ring() -> void:
	var ship: Ship = _raider("RAIDER 1")
	for own: bool in [false, true]:
		for swallow_s: float in [0.0, GateJump.SWALLOW_S]:
			var label: String = "fighter %s %s" % ["point" if own else "gate", "swallowed" if swallow_s > 0.0 else "flown"]
			assert_lt(await _worst_miss(ship, VortexFit.new(400.0, 900.0) if own else _gate_fit(), own, swallow_s, label), MISS_MOST, label)


func test_a_capital_ends_in_the_middle_of_the_ring() -> void:
	for type: StringName in HULLS:
		var cap: CapitalShip = _capital(type)
		await get_tree().physics_frame
		assert_lt(await _worst_miss(cap, _gate_fit(), false, GateJump.SWALLOW_S, "%s gate" % type), MISS_MOST, "%s, gate" % type)
		assert_lt(await _worst_miss(cap, VortexFit.for_ship(cap.widest_m(), cap.length_m()), true, CapitalWithdraw.PASSAGE_S,
				"%s own point" % type), MISS_MOST, "%s, own point" % type)
		cap.queue_free()


# Ships abreast at `places` (m) go in at once: none touches another on the way, and they end close round the middle.
func _abreast(bodies: Array[RigidBody3D], places: PackedVector2Array, fit: VortexFit, own: bool, swallow_s: float, label: String) -> void:
	var vortex: JumpVortex = await _open(fit, own)
	var out: Dictionary = {}
	var radii: Dictionary = {}
	for k: int in bodies.size():
		var damageable: Damageable = Damageable.of(bodies[k])
		radii[bodies[k]] = VortexTransit.lateral_radius(damageable.ram_bounds)
		_send(bodies[k], vortex, places[k], Vector2.ZERO, swallow_s, out)
	var nearest: float = INF  # between two hulls, over what they need, 1: they touch
	var began: float = SimClock.now()
	while out.size() < bodies.size() and SimClock.now() - began < 40.0:
		vortex.extend(5.0)
		await get_tree().physics_frame
		for i: int in bodies.size():
			for j: int in range(i + 1, bodies.size()):
				if out.has(bodies[i]) or out.has(bodies[j]):
					continue
				var need: float = float(radii[bodies[i]]) * transits.scale_of(bodies[i]) + float(radii[bodies[j]]) * transits.scale_of(bodies[j])
				nearest = minf(nearest, bodies[i].global_position.distance_to(bodies[j].global_position) / need)
	assert_eq(out.size(), bodies.size(), "%s: all went through" % label)
	var ring_m: float = VortexTransit.ring_radius_m(fit)
	var misses := PackedStringArray()
	for body: RigidBody3D in out:
		var miss_m: float = Vector2(out[body].x, out[body].y).length()
		misses.append("%.2f" % (miss_m / ring_m))
		assert_lt(miss_m, maxf(0.6 * ring_m, 0.0), "%s: near the middle" % label)
	gut.p("abreast %-24s misses %s of the ring's radius, nearest %.2f of touching" % [label, " ".join(misses), nearest])
	assert_gt(nearest, 1.0, "%s: no two touch" % label)
	vortex.stop()
	vortex.queue_free()


func test_ships_side_by_side_close_up_round_the_middle_and_never_touch() -> void:
	var wing: Array[RigidBody3D] = []
	for k: int in 6:
		wing.append(_raider("RAIDER %d" % (k + 1)))
	var fit: VortexFit = _gate_fit()
	await _abreast(wing, PackedVector2Array([Vector2(-600, 0), Vector2(-300, 60), Vector2(0, 0), Vector2(30, 40), Vector2(300, -200), Vector2(700, 300)]),
			fit, false, 0.0, "six fighters, gate")
	var hyperions: Array[RigidBody3D] = [_capital(&"ea_hyperion"), _capital(&"ea_hyperion"), _capital(&"ea_hyperion")]
	await get_tree().physics_frame
	var wide: float = (hyperions[0] as CapitalShip).widest_m()
	var own: VortexFit = VortexFit.new(3.0 * wide, maxf(5.0 * wide, (hyperions[0] as CapitalShip).length_m()))
	await _abreast(hyperions, PackedVector2Array([Vector2.ZERO, Vector2(1.6 * wide, 0.0), Vector2(-1.6 * wide, 0.0)]), own, true,
			CapitalWithdraw.PASSAGE_S, "three cruisers, one point")
