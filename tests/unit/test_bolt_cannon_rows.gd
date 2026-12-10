extends GutTest
## The cannon kernel over the core's bolt rows (M4-T35a, architecture §17.13): the gate and the spawn as the GDScript ones do
## them, and a seeded battle that hits the same with bolts as rows and as nodes, on one thread and on six.

const TICKS: int = 240
const DELTA: float = 1.0 / 60.0
const SETTINGS: Array[StringName] = [&"perf_threads", &"friendly_fire"]
const SPEC_PATH: String = "res://assets/ships/starfury_aurora.tres"
const FIXTURE: String = "bolt_rows"

var _saved: Dictionary = {}
var _index_of: Dictionary = {}
# A diagnostic: the bolt table of both runs at this tick, printed when they differ.
var _dump_tick: int = -1
var _dumps: Array[String] = []


func before_each() -> void:
	for key: StringName in SETTINGS:
		_saved[key] = Settings.get_value(key)
	Settings.set_value(&"friendly_fire", false)  # the parity recordings were made with it off (M7-T47 made it the default)
	Factions.reset()
	ContactScan.invalidate()


func after_each() -> void:
	for key: StringName in SETTINGS:
		if _saved[key] != null:
			Settings.set_value(key, _saved[key])
	Factions.reset()
	ContactScan.invalidate()


# --- the bolt kernel against the node ---------------------------------------------------------------------------------


# A bare core that owns its bolts, synced at `tick` with no nodes.
func _core(tick: int = 100) -> Object:
	var core: Object = NativeLib.instantiate(SimCore.NATIVE_CLASS)
	core.sync_in(tick, DELTA)
	return core


func _random_vec(rng: RandomNumberGenerator, scale: float) -> Vector3:
	return Vector3(rng.randf_range(-scale, scale), rng.randf_range(-scale, scale), rng.randf_range(-scale, scale))


func _weapon() -> WeaponSpec:
	var weapon := WeaponSpec.new()
	weapon.convergence_range_m = 300.0
	return weapon


func _register(cannons: Object, weapon: WeaponSpec, muzzles: PackedVector3Array, body_id: int = 77) -> int:
	return int(cannons.register(body_id, muzzles, weapon.shot_interval_s, weapon.capacitor_capacity, weapon.capacitor_cost_per_shot,
			weapon.capacitor_recharge_per_s, weapon.muzzle_speed_mps, weapon.convergence_range_m, weapon.lifetime_s, weapon.damage,
			weapon.hit_radius_m, weapon.bolt_color, 0, Factions.RAIDERS))


# The muzzles fired by `step_one`'s answer (`[triples, positions]`).
static func _fired_muzzles(answer: Array) -> Array[int]:
	var shots: PackedInt64Array = answer[0]
	var out: Array[int] = []
	for k: int in range(1, shots.size(), 3):
		out.append(int(shots[k]))
	return out


func test_the_cannon_kernel_gates_as_the_gdscript_gate_does() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3535
	var core: Object = _core(5)
	var cannons: Object = NativeLib.instantiate(SimCore.CANNONS_CLASS)
	var weapon: WeaponSpec = _weapon()
	var muzzles := PackedVector3Array([Vector3(-1.0, 0.0, -2.0), Vector3(1.0, 0.0, -2.0)])
	var slot: int = _register(cannons, weapon, muzzles)
	var gate := PulseCannonGate.new(2, weapon.shot_interval_s)
	gate.capacitor = weapon.make_capacitor()
	var now_s: float = 0.0
	var shots_fired: int = 0
	var cycles: int = 0
	for step: int in 900:
		now_s += DELTA
		if step == 500:
			now_s = 2.0  # a clock reset, as a respawn makes one
		var trigger: bool = rng.randf() < 0.7
		var weapon_next: bool = rng.randf() < 0.03
		if rng.randf() < 0.02:
			var fraction: float = rng.randf()
			gate.capacitor.set_fraction(fraction, now_s)
			cannons.set_charge_fraction(slot, fraction, now_s)
		if weapon_next:
			gate.cycle_mode()
			cycles += 1
		cannons.set_trigger(slot, trigger, weapon_next)
		var expected: Array[int] = gate.update(now_s, trigger)
		var fired: Array[int] = _fired_muzzles(cannons.step_one(core, slot, Basis.IDENTITY, Vector3.ZERO, Vector3.ZERO, now_s))
		if fired != expected:
			fail_test("step %d: the kernel fired %s, the gate %s" % [step, fired, expected])
			return
		shots_fired += fired.size()
		if cannons.cooldown_remaining(slot, now_s) != gate.cooldown_remaining(now_s):
			fail_test("step %d: cooldown %f against %f" % [step, cannons.cooldown_remaining(slot, now_s), gate.cooldown_remaining(now_s)])
			return
		if cannons.charge_fraction(slot, now_s) != gate.capacitor.fraction_at(now_s):
			fail_test("step %d: charge %f against %f" % [step, cannons.charge_fraction(slot, now_s), gate.capacitor.fraction_at(now_s)])
			return
		assert_eq(bool(cannons.linked(slot)), gate.mode == PulseCannonGate.Mode.LINKED, "the same mode at step %d" % step)
	assert_gt(shots_fired, 40, "the sequence fired (%d shots, %d mode cycles)" % [shots_fired, cycles])
	pass_test("900 steps: the same muzzles, cooldowns and charge as the GDScript gate and capacitor")


func test_a_kernel_shot_leaves_the_muzzle_as_the_gdscript_spawn_does() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 36
	var world := WorldFrame.new()
	add_child_autofree(world)
	var body := Node3D.new()
	world.add_child(body)
	var guns := Node3D.new()
	body.add_child(guns)
	var locals := PackedVector3Array([Vector3(-1.3, 0.2, -2.1), Vector3(1.3, 0.2, -2.1), Vector3(0.0, -0.7, -3.0)])
	var markers: Array[Node3D] = []
	for local: Vector3 in locals:
		var marker := Marker3D.new()
		marker.position = local
		guns.add_child(marker)
		markers.append(marker)
	for convergence: float in [0.0, 300.0]:
		var core: Object = _core(5)
		var cannons: Object = NativeLib.instantiate(SimCore.CANNONS_CLASS)
		var weapon: WeaponSpec = _weapon()
		weapon.convergence_range_m = convergence
		var slot: int = _register(cannons, weapon, locals)
		cannons.set_linked(slot, true)
		cannons.set_trigger(slot, true, false)
		var now_s: float = 1.0
		for round: int in 40:
			now_s += 1.0
			cannons.set_charge_fraction(slot, 1.0, now_s)  # the capacitor would hold a volley back every few rounds
			body.global_transform = Transform3D(Basis.from_euler(_random_vec(rng, PI)), _random_vec(rng, 8000.0))
			var velocity: Vector3 = _random_vec(rng, 300.0)
			var answer: Array = cannons.step_one(core, slot, body.global_basis, body.global_position, velocity, now_s)
			var shots: PackedInt64Array = answer[0]
			assert_eq(shots.size(), 9, "every muzzle fired (linked)")
			assert_eq((answer[1] as PackedVector3Array).size(), 3, "a start per shot")
			var columns: Array = core.bolt_columns()
			var ends: PackedVector3Array = columns[2]
			var velocities: PackedVector3Array = columns[12]
			var owned: int = int(columns[11])
			# The GDScript spawn, as `PulseCannon.step` and `_spawn` compute it from the nodes.
			var forward: Vector3 = -body.global_basis.z
			var converge_at: Vector3 = body.global_position + forward * weapon.convergence_range_m
			for m: int in 3:
				var direction: Vector3 = forward
				if weapon.convergence_range_m > 0.0:
					direction = (converge_at - markers[m].global_position).normalized()
				var expected_velocity: Vector3 = velocity + direction * weapon.muzzle_speed_mps
				var row: int = owned - 3 + m
				if ends[row] != markers[m].global_position or velocities[row] != expected_velocity:
					fail_test("convergence %.0f round %d muzzle %d: row at %s with %s, the node spawn at %s with %s" % [convergence,
							round, m, ends[row], velocities[row], markers[m].global_position, expected_velocity])
					return
	pass_test("80 volleys of three: the rows start at the markers' positions with the spawn's velocities, bit for bit")


# --- the seeded battle on both paths ----------------------------------------------------------------------------------


# A space of its own with a world and its projectiles.
func _space() -> SubViewport:
	return SeededBattle.space(self)


## The seeded battle's fighters (`SeededBattle`) flown `ticks` ticks on `threads` threads. Returns per tick a digest of the
## hull rows (positions, velocities, bases), of the bolt table (starts and ends) and of the hits (target and shooter by
## their place in the battle, damage, point), the kills, the shots, and the most bolt nodes and owned rows seen.
func _battle(threads: int, ticks: int = TICKS) -> Dictionary:
	Settings.set_value(&"perf_threads", threads)
	var fight: Dictionary = await SeededBattle.start(self)
	var sim: SimCore = fight["sim"]
	var resolver: HitResolver = fight["resolver"]
	_index_of = fight["index_of"]
	var tick_hits: Array = []
	SeededBattle.log_hits(fight, tick_hits)
	var deaths: Array = []
	for c: Combatant in fight["ships"]:
		c.damageable.destroyed.connect(func(_info: HitInfo) -> void: deaths.append(c.display_name))
	var rows := PackedInt64Array()
	var bolt_digests := PackedInt64Array()
	var hits := PackedInt64Array()
	var nodes_max: int = 0
	var owned_max: int = 0
	for t: int in ticks:
		tick_hits.clear()
		await get_tree().physics_frame
		var hulls: Array = sim.core.hull_columns()
		rows.append(hash([hulls[3], hulls[4], hulls[6]]))
		var columns: Array = sim.core.bolt_columns()
		var shooters: PackedInt64Array = columns[6]
		var by_place := PackedInt64Array()
		for id: int in shooters:
			by_place.append(_index_of.get(id, -2))
		bolt_digests.append(hash([columns[1], columns[2], by_place]))
		if t == _dump_tick:
			var lines := PackedStringArray()
			var ends: PackedVector3Array = columns[2]
			var starts: PackedVector3Array = columns[1]
			for i: int in ends.size():
				lines.append("%d: ship %d at %s from %s" % [i, by_place[i], ends[i], starts[i]])
			_dumps.append("\n".join(lines))
		hits.append(hash(tick_hits))
		nodes_max = maxi(nodes_max, get_tree().get_nodes_in_group(Projectile.GROUP).size())
		owned_max = maxi(owned_max, int(sim.core.owned_bolts()))
	var out: Dictionary = {"rows": rows, "bolts": bolt_digests, "hits": hits, "kills": deaths.size(), "hits_total": resolver.hits_total,
			"nodes_max": nodes_max, "owned_max": owned_max, "bolt_rows": sim.bolt_rows_on()}
	await SeededBattle.finish(fight)
	return out


func test_the_seeded_battle_hits_the_same_with_bolts_as_rows() -> void:
	var rows: Dictionary = await _battle(1)
	assert_true(rows["bolt_rows"], "the rows path owns its bolts")
	assert_eq(int(rows["nodes_max"]), 0, "the rows path spawned no bolt node")
	assert_gt(int(rows["owned_max"]), 50, "and owned the bolts (%d at most)" % int(rows["owned_max"]))
	if not ParityFixture.exact():
		# Windows mode (M9-T05): Jolt's bits are Linux's only on Linux, so the battle is held to itself on six threads.
		var six: Dictionary = await _battle(6)
		assert_gt(int(rows["hits_total"]), 10, "hits landed (%d)" % int(rows["hits_total"]))
		assert_eq(_digest_of(six), _digest_of(rows), "Windows mode: six threads fly the same battle as one, bit for bit")
		return
	var recorded: Variant = ParityFixture.rerecorded(FIXTURE, "battle_with_bolt_nodes", _digest_of(rows))
	assert_not_null(recorded, "the bolt nodes' battle was recorded")
	if recorded == null:
		return
	assert_gt(int(recorded["hits_total"]), 10, "hits landed (%d)" % int(recorded["hits_total"]))
	assert_eq(ParityFixture.encode(_digest_of(rows)), recorded,
			"the same hits, kills, bolt table and hull rows every tick as the bolt nodes' recording")
	gut.p("battle %d seed %d, %d ticks: %d hits, %d kills, %d owned rows at most" % [SeededBattle.SHIPS, SeededBattle.SEED, TICKS,
			int(rows["hits_total"]), int(rows["kills"]), int(rows["owned_max"])])


# What the battle is held to (M4-T37, the bolt nodes' path recorded in `tests/fixtures/parity/bolt_rows.json`).
static func _digest_of(battle: Dictionary) -> Dictionary:
	return {"rows": ParityFixture.digest(battle["rows"]), "bolts": ParityFixture.digest(battle["bolts"]),
			"hits": ParityFixture.digest(battle["hits"]), "hits_total": battle["hits_total"], "kills": battle["kills"]}


# --- the cannon in play -----------------------------------------------------------------------------------------------


# A node bolt the way a cannon spawns one (the player's path).
func _node_bolt(bolts: Node3D, at: Vector3, v: Vector3, shooter: int, damage: float) -> Projectile:
	var p := PulseCannon.PROJECTILE_SCENE.instantiate() as Projectile
	bolts.add_child(p)
	p.configure(_weapon())
	p.shooter_id = shooter
	p.faction = Factions.RAIDERS
	p.damage = damage
	p.launch(at, v, SimClock.now())
	return p


# A hull with a node bolt and an owned row reaching it in the same tick, two ticks apart in launch, the row first when
# `row_first`. Returns the id of the shooter whose bolt landed first (the kill).
func _same_tick_tie(row_first: bool) -> Dictionary:
	var space := _space()
	var world := space.get_node("World") as WorldFrame
	var bolts := world.get_node("Projectiles") as Node3D
	var resolver := HitResolver.new()
	resolver.name = "HitResolver"
	space.add_child(resolver)
	var target: Combatant = ShipAssembly.build(load(SPEC_PATH) as ShipSpec, world, bolts, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: "TARGET", ShipAssembly.OPT_LEAN: true})
	world.spawn(target.ship, world.to_universe(Vector3.ZERO))
	var shooters: Array[Combatant] = []
	for i: int in 2:
		var c: Combatant = ShipAssembly.build(load(SPEC_PATH) as ShipSpec, world, bolts, {
			ShipAssembly.OPT_FACTION: Factions.RAIDERS, ShipAssembly.OPT_DISPLAY_NAME: "SHOOTER %d" % i, ShipAssembly.OPT_LEAN: true})
		world.spawn(c.ship, world.to_universe(Vector3(0.0, 0.0, 5000.0 + 200.0 * float(i))))
		shooters.append(c)
	var sim: SimCore = SimCore.attach(world)
	var killer: Array[int] = [0]
	target.damageable.destroyed.connect(func(info: HitInfo) -> void: killer[0] = info.shooter_id)
	await get_tree().physics_frame
	await get_tree().physics_frame
	var v := Vector3(0.0, 0.0, 600.0)  # 10 m a tick toward the hull from -Z
	var damage: float = target.damageable.hull.max_hp * 10.0
	var node_shooter: int = shooters[0].ship.get_instance_id()
	var row_shooter: int = shooters[1].ship.get_instance_id()
	var first_at := Vector3(0.0, 0.0, -200.0)
	var node_bolt: Projectile = null
	if row_first:
		sim.core.add_bolt(first_at, v, Factions.RAIDERS, row_shooter, null, 0.25, damage, Color.WHITE, 0, 4.0, SimClock.now())
	else:
		node_bolt = _node_bolt(bolts, first_at, v, node_shooter, damage)
	await get_tree().physics_frame
	await get_tree().physics_frame
	# The second leaves two ticks later from where the first is now, so both reach the hull in the same tick.
	var columns: Array = sim.core.bolt_columns()
	var ends: PackedVector3Array = columns[2]
	var second_at: Vector3 = node_bolt.global_position if node_bolt != null else ends[0]
	if row_first:
		_node_bolt(bolts, second_at, v, node_shooter, damage)
	else:
		sim.core.add_bolt(second_at, v, Factions.RAIDERS, row_shooter, null, 0.25, damage, Color.WHITE, 0, 4.0, SimClock.now())
	var ticks: int = 0
	while killer[0] == 0 and ticks < 60:
		await get_tree().physics_frame
		ticks += 1
	var out: Dictionary = {"killer": killer[0], "node": node_shooter, "row": row_shooter, "hits": resolver.hits_total,
			"bolt_rows": sim.bolt_rows_on()}
	space.queue_free()
	await get_tree().physics_frame
	return out


func test_the_bolt_launched_first_lands_first_whether_a_node_or_a_row() -> void:
	# Fix round 1 (review minor 6): the resolver sweeps the bolts in launch order, not owned rows first.
	var node_first: Dictionary = await _same_tick_tie(false)
	assert_true(node_first["bolt_rows"], "the core owns the bolts")
	assert_eq(node_first["hits"], 1, "one hit kills; the second bolt finds the hull gone (%s)" % node_first)
	assert_eq(node_first["killer"], node_first["node"], "the node bolt launched first takes the kill (%s)" % node_first)
	var row_first: Dictionary = await _same_tick_tie(true)
	assert_eq(row_first["hits"], 1, "one hit kills (%s)" % row_first)
	assert_eq(row_first["killer"], row_first["row"], "the row launched first takes the kill (%s)" % row_first)


func test_a_cannon_on_the_kernel_fires_rows_and_signals_each_shot() -> void:
	var space := _space()
	var world := space.get_node("World") as WorldFrame
	var bolts := world.get_node("Projectiles") as Node3D
	var c: Combatant = ShipAssembly.build(load(SPEC_PATH) as ShipSpec, world, bolts, {
		ShipAssembly.OPT_FACTION: Factions.EARTH_ALLIANCE, ShipAssembly.OPT_DISPLAY_NAME: "GUNNER", ShipAssembly.OPT_LEAN: true})
	world.spawn(c.ship, world.to_universe(Vector3.ZERO))
	var sim: SimCore = SimCore.attach(world)
	await get_tree().physics_frame
	var shots: Array = []
	c.cannon.shot_fired.connect(func(muzzle_index: int, at: Vector3) -> void: shots.append([muzzle_index, at]))
	var cmd := CombatCommand.new()
	cmd.fire = true
	for i: int in 40:
		c.cannon.set_combat_command(cmd)
		await get_tree().physics_frame
	assert_true(sim.bolt_rows_on(), "the cannon fires through the kernel")
	assert_true(c.cannon.on_kernel(), "the cannon is registered with the kernel")
	assert_gt(shots.size(), 1, "shots were signalled (%d)" % shots.size())
	assert_gt(int(sim.core.owned_bolts()), 1, "the bolts are owned rows")
	assert_eq(get_tree().get_nodes_in_group(Projectile.GROUP).size(), 0, "no bolt node was spawned")
	var muzzles: Array[Transform3D] = c.ship.get_muzzle_transforms()  # a lean ship's muzzles are data (finding 12)
	var first: Array = shots[0]
	var at: Vector3 = first[1]
	var near: bool = false
	for muzzle: Transform3D in muzzles:
		near = near or at.distance_to(c.ship.global_transform * muzzle.origin) < c.ship.linear_velocity.length() * DELTA * 2.0 + 1.0
	assert_true(near, "a shot is signalled at a muzzle")
	assert_false(c.cannon.is_physics_processing(), "the cannon's own tick is off on the kernel")
	space.queue_free()
	await get_tree().physics_frame


func test_a_cannon_on_a_body_the_core_has_no_row_for_still_fires() -> void:
	var space := _space()
	var world := space.get_node("World") as WorldFrame
	var bolts := world.get_node("Projectiles") as Node3D
	var body := RigidBody3D.new()
	body.gravity_scale = 0.0
	world.add_child(body)
	var muzzle := Marker3D.new()
	muzzle.position = Vector3(0.0, 0.0, -2.0)
	body.add_child(muzzle)
	var cannon := PulseCannon.new()
	body.add_child(cannon)
	var typed: Array[Node3D] = [muzzle]
	cannon.setup(body, typed, bolts)
	var sim: SimCore = SimCore.attach(world)
	assert_not_null(sim, "a core under the world")
	var cmd := CombatCommand.new()
	cmd.fire = true
	var shots: Array = []
	cannon.shot_fired.connect(func(_i: int, at: Vector3) -> void: shots.append(at))
	for i: int in 30:
		cannon.set_combat_command(cmd)
		await get_tree().physics_frame
	assert_true(cannon.on_kernel(), "the cannon is on the kernel")
	assert_gt(shots.size(), 0, "a body with no row (no marker, no hull) still fires, from the node's pose (%d shots)" % shots.size())
	assert_gt(int(sim.core.owned_bolts()), 0, "its bolts are rows")
	space.queue_free()
	await get_tree().physics_frame
