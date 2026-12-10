extends GutTest
## Bolts as core rows (M4-T35a, architecture §17.13): the core owns its bolts, a kernel steps them as a `Projectile` node
## stepped itself, the cannons' gates and spawns run as a kernel over the rows, the hit resolver sweeps and spends the rows,
## and one multimesh draws them. Bit for bit with the bolt node path: the gate, the spawn, the step, and a seeded battle's
## hits and rows (`SeededBattle`; one thread against six is `test_core_threads`', M6-T18); the engine calls do not grow with
## the bolts. The cannon kernel's half is `test_bolt_cannon_rows`.

const DELTA: float = 1.0 / 60.0
const NO_NODES: Array[Node] = []
const SETTINGS: Array[StringName] = [&"perf_threads", &"friendly_fire"]

var _saved: Dictionary = {}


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


# One tick of a node bolt by hand, as `Projectile._physics_process` does it.
func _fly(bolt: Projectile) -> void:
	bolt.last_step = bolt.velocity * DELTA
	bolt.global_position += bolt.last_step


func test_an_owned_bolt_steps_as_a_node_bolt_does() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 35
	var world := WorldFrame.new()
	add_child_autofree(world)
	var core: Object = _core(100)
	var nodes: Array[Projectile] = []
	for i: int in 60:
		var at: Vector3 = _random_vec(rng, 9000.0)
		var velocity: Vector3 = _random_vec(rng, 1.0).normalized() * rng.randf_range(200.0, 1200.0)
		var bolt := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
		world.add_child(bolt)
		bolt.set_physics_process(false)
		bolt.launch(at, velocity, 0.0)
		nodes.append(bolt)
		core.add_bolt(at, velocity, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0, 4.0, 0.0)
	assert_eq(int(core.owned_bolts()), 60, "sixty owned rows")
	var now_s: float = 0.0
	for tick: int in range(101, 221):
		now_s += DELTA
		core.sync_in(tick, DELTA)
		core.step_bolts(now_s, DELTA)
		for bolt: Projectile in nodes:
			_fly(bolt)
		var columns: Array = core.bolt_columns()
		var ends: PackedVector3Array = columns[2]
		var starts: PackedVector3Array = columns[1]
		for i: int in nodes.size():
			if ends[i] != nodes[i].global_position or starts[i] != nodes[i].global_position - nodes[i].last_step:
				fail_test("tick %d bolt %d: row %s from %s, node %s from %s" % [tick, i, ends[i], starts[i],
						nodes[i].global_position, nodes[i].global_position - nodes[i].last_step])
				return
	pass_test("120 ticks of 60 bolts: the rows hold the nodes' positions and steps bit for bit")


func test_a_bolt_waits_out_its_launch_tick_and_expires_in_time() -> void:
	var core: Object = _core(5)
	var velocity := Vector3(600.0, 0.0, 0.0)
	var id: int = core.add_bolt(Vector3(1.0, 2.0, 3.0), velocity, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0, 1.0, 10.0)
	assert_lt(id, 0, "an owned bolt's id is negative, never an instance id")
	assert_eq(int(core.step_bolts(10.0, DELTA)), 0, "nothing expired")
	var ends: PackedVector3Array = core.bolt_columns()[2]
	assert_eq(ends[0], Vector3(1.0, 2.0, 3.0), "a bolt does not move on its launch tick")
	assert_eq((core.bolt_columns()[1] as PackedVector3Array)[0], Vector3(1.0, 2.0, 3.0), "its segment is its muzzle")
	core.sync_in(6, DELTA)
	core.step_bolts(10.0 + DELTA, DELTA)
	ends = core.bolt_columns()[2]
	assert_eq(ends[0], Vector3(1.0, 2.0, 3.0) + velocity * DELTA, "the next tick moves it by velocity * delta")
	core.sync_in(7, DELTA)
	assert_eq(int(core.step_bolts(10.999, DELTA)), 0, "alive until its lifetime ends")
	core.sync_in(8, DELTA)
	assert_eq(int(core.step_bolts(11.0, DELTA)), 1, "expired when now reaches expires_at")
	assert_eq(int(core.owned_bolts()), 0, "and gone")


func test_a_spent_bolt_stays_flagged_until_the_next_sync() -> void:
	var core: Object = _core(5)
	var ids: Array[int] = []
	for i: int in 5:
		ids.append(core.add_bolt(Vector3(float(i), 0.0, 0.0), Vector3.ZERO, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0,
				4.0, 0.0))
	assert_true(core.spend_bolt(ids[1]), "the second bolt is spent")
	assert_true(core.spend_bolt_row(3), "and the fourth, by row")
	assert_false(core.spend_bolt(12345), "no such owned bolt")
	var spent: PackedByteArray = core.bolt_columns()[10]
	assert_eq(Array(spent), [0, 1, 0, 1, 0], "the spent rows are flagged, still listed")
	assert_false(core.bolt_live(1), "a spent row is not live")
	assert_true(core.bolt_live(0), "an unspent one is")
	assert_eq(int(core.bolt_columns()[11]), 5, "five owned rows")
	core.sync_out()
	assert_eq(int(core.bolt_columns()[11]), 5, "still listed at the tick's end (a spent node is, until its frame ends)")
	core.sync_in(6, DELTA)
	var left: PackedInt64Array = core.bolt_columns()[0]
	assert_eq(Array(left), [ids[0], ids[2], ids[4]], "the next sync drops the spent rows and keeps the order")


func test_a_rebase_shifts_the_owned_rows() -> void:
	var core: Object = _core(5)
	core.add_bolt(Vector3(1.0, 2.0, 3.0), Vector3.ZERO, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0, 4.0, 0.0)
	core.shift(Vector3(-1000.0, 0.0, 10.0))
	assert_eq((core.bolt_columns()[2] as PackedVector3Array)[0], Vector3(-999.0, 2.0, 13.0), "the row moved with the world")


func test_node_projectiles_follow_the_owned_rows_in_the_table() -> void:
	var world := WorldFrame.new()
	add_child_autofree(world)
	var core: Object = _core(5)
	core.add_bolt(Vector3.ZERO, Vector3.ZERO, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0, 4.0, 0.0)
	var beam := (load(Projectile.SCENE_PATH) as PackedScene).instantiate() as Projectile
	world.add_child(beam)
	beam.set_physics_process(false)
	beam.faction = Factions.EARTH_ALLIANCE
	beam.shooter_id = 99
	beam.damage = 25.0
	beam.fire_beam(Vector3(0.0, 0.0, 0.0), Vector3(0.0, 0.0, -100.0), 0.0)
	var group: Array[Node] = [beam]
	core.sync_in(6, DELTA)
	(NativeLib.instantiate(SimCore.BOLT_SYNC_CLASS) as Object).read(core, group, 6, DELTA, true, false)
	var columns: Array = core.bolt_columns()
	assert_eq(int(columns[11]), 1, "one owned row")
	assert_eq((columns[0] as PackedInt64Array).size(), 2, "the beam follows it")
	assert_eq((columns[0] as PackedInt64Array)[1], beam.get_instance_id(), "the node row keeps its instance id")
	assert_eq((columns[8] as PackedFloat64Array)[1], 25.0, "its damage is a column now")
	assert_eq((columns[6] as PackedInt64Array)[1], 99, "and its shooter")


func test_the_engine_calls_do_not_grow_with_the_owned_bolts() -> void:
	var core: Object = _core(5)
	core.sync_bolts()
	core.sync_out()
	var quiet: int = core.engine_calls()[0]
	for i: int in 2000:
		core.add_bolt(Vector3(float(i), 0.0, 0.0), Vector3(1.0, 0.0, 0.0), Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0,
				40.0, 0.0)
	core.sync_in(6, DELTA)
	core.step_bolts(DELTA, DELTA)
	core.sync_bolts()
	core.sync_out()
	assert_eq(core.engine_calls()[0], quiet, "2 000 owned bolts cost the sync points no engine call")
	assert_eq(int(core.owned_bolts()), 2000, "all of them in the table")


func test_the_renderer_draws_each_live_bolt_between_its_ticks() -> void:
	var core: Object = _core(5)
	var v := Vector3(600.0, 0.0, 0.0)
	for i: int in 3:
		core.add_bolt(Vector3(0.0, float(i), 0.0), v, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 2 if i == 2 else 0, 4.0, 0.0)
	core.sync_in(6, DELTA)
	core.step_bolts(DELTA, DELTA)
	core.spend_bolt_row(1)
	assert_eq(int(core.bolt_instances(0)), 2, "two slots of look 0: the spent bolt keeps its slot until the next sync drops it")
	assert_eq(int(core.bolt_instances(2)), 1, "one of look 2")
	var at_end: PackedFloat32Array = core.bolt_transforms(0, 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
	assert_eq(at_end.size(), 2 * SimCore.BOLT_INSTANCE_FLOATS, "twelve floats an instance")
	assert_eq(at_end.slice(SimCore.BOLT_INSTANCE_FLOATS).count(0.0), SimCore.BOLT_INSTANCE_FLOATS, "the spent bolt's slot is all zero: nothing drawn")
	assert_almost_eq(Vector3(at_end[3], at_end[7], at_end[11]), v * DELTA, Vector3.ONE * 1e-4, "at fraction 1 the bolt is drawn where its tick left it")
	var at_start: PackedFloat32Array = core.bolt_transforms(0, 0.0, 1.0, Basis.IDENTITY, 0, 0.0)
	var padded: PackedFloat32Array = core.bolt_transforms(0, 0.0, 1.0, Basis.IDENTITY, 8, 0.0)
	assert_eq(padded.size(), 8 * SimCore.BOLT_INSTANCE_FLOATS, "padded to the multimesh's instance count")
	assert_almost_eq(Vector3(at_start[3], at_start[7], at_start[11]), Vector3.ZERO, Vector3.ONE * 1e-4,
			"at fraction 0 where the last tick left it")


func test_a_fighter_bolts_drawn_tail_grows_from_its_muzzle() -> void:
	# M7-T52 fix round: the teardrop's tail trails 1.4 times the bolt's length behind it, so drawn whole at the shot it started
	# behind the gun. It is drawn no longer than the bolt has flown, the head at the bolt's place, so it grows out of the muzzle.
	var weapon: WeaponSpec = load("res://assets/weapons/pulse_cannon_ef.tres") as WeaponSpec
	var look: int = BoltMesh.look_for(weapon)
	var enlarge: float = BoltMesh.drawn_scale(look, 4.5)  # the chase view's bolt size
	var tail_m: float = BoltMesh.tail_m(look)
	assert_almost_eq(tail_m, BoltShape.tail_length(1.5, 0.05), 1e-6, "the look's tail is its teardrop's")
	var full: float = tail_m * enlarge
	var child: Basis = _bolt_child()
	var core: Object = _core(5)
	var muzzle := Vector3(10.0, 20.0, 30.0)
	core.add_bolt(muzzle, Vector3(0.0, 0.0, -weapon.muzzle_speed_mps), Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, look,
			4.0, 0.0)
	var reaches: Array[float] = []
	for tick: int in range(5, 9):
		if tick > 5:
			core.sync_in(tick, DELTA)
			core.step_bolts(tick * DELTA, DELTA)
		for fraction: float in [0.0, 0.25, 0.5, 0.75, 1.0]:
			var buffer: PackedFloat32Array = core.bolt_transforms(look, fraction, enlarge, child, 0, tail_m)
			var origin := Vector3(buffer[3], buffer[7], buffer[11])
			var basis := Basis(Vector3(buffer[0], buffer[4], buffer[8]), Vector3(buffer[1], buffer[5], buffer[9]),
					Vector3(buffer[2], buffer[6], buffer[10]))
			var tail: Vector3 = basis * Vector3(0.0, tail_m, 0.0)  # the mesh's +Y is its tail
			var flown: float = origin.distance_to(muzzle)
			assert_lte(origin.z + tail.z, muzzle.z + Projectile.MIN_TAIL_SHARE * full + 1e-3, "tick %d at %.2f: the tail reaches %.3f m behind the muzzle" % [
					tick, fraction, origin.z + tail.z - muzzle.z])
			assert_almost_eq(tail.length(), clampf(flown, Projectile.MIN_TAIL_SHARE * full, full), 1e-3,
					"tick %d at %.2f: as long as the bolt has flown, %.2f m, up to %.2f m" % [tick, fraction, flown, full])
			assert_almost_eq(basis.x.length(), enlarge, 1e-4, "the head keeps its drawn size")
			reaches.append(tail.length())
	assert_lt(reaches[0], 0.01 * full, "a bolt at its muzzle shows no tail")
	assert_true(reaches.any(func(r: float) -> bool: return r > 0.2 * full and r < 0.8 * full), "it grows: %s" % [reaches])
	assert_almost_eq(reaches[-1], full, 1e-4, "then shows all of it")
	# BoltMesh hands the core each look's tail.
	var saved: float = Projectile.visual_scale
	Projectile.visual_scale = 4.5
	var mesh := BoltMesh.new(null)
	add_child_autofree(mesh)
	var fresh: Object = _core(5)
	fresh.add_bolt(muzzle, Vector3(0.0, 0.0, -weapon.muzzle_speed_mps), Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, look,
			4.0, 0.0)
	mesh.update_from(fresh, true)
	Projectile.visual_scale = saved
	var drawn: PackedFloat32Array = mesh.drawn_buffer(look)
	var drawn_tail: Vector3 = Basis(Vector3(drawn[0], drawn[4], drawn[8]), Vector3(drawn[1], drawn[5], drawn[9]),
			Vector3(drawn[2], drawn[6], drawn[10])) * Vector3(0.0, tail_m, 0.0)
	assert_lt(drawn_tail.length(), 0.01 * full, "drawn by BoltMesh at the muzzle with no tail, not %.2f m" % drawn_tail.length())


# The bolt mesh's own basis under its node (`projectile.tscn`), as `BoltMesh` hands it to the core.
func _bolt_child() -> Basis:
	var sample := PulseCannon.PROJECTILE_SCENE.instantiate() as Node3D
	var child: Basis = (sample.get_node(^"Bolt") as Node3D).transform.basis
	sample.free()
	return child


# The y of the bolt drawn in each instance slot of look 0 at fraction 1 (-1.0 for an empty slot: an all-zero transform).
func _slot_ys(core: Object) -> Array[float]:
	var buffer: PackedFloat32Array = core.bolt_transforms(0, 1.0, 1.0, Basis.IDENTITY, 0, 0.0)
	var out: Array[float] = []
	@warning_ignore("integer_division")
	for k: int in buffer.size() / SimCore.BOLT_INSTANCE_FLOATS:
		var base: int = k * SimCore.BOLT_INSTANCE_FLOATS
		var live: bool = buffer[base] != 0.0 or buffer[base + 1] != 0.0 or buffer[base + 2] != 0.0
		out.append(buffer[base + 7] if live else -1.0)
	return out


func test_a_bolts_draw_slot_stays_its_own_while_others_come_and_go() -> void:
	# Fix round 1 (review minor 1): instance k follows the same bolt tick to tick, for T38's motion vectors.
	var core: Object = _core(5)
	var v := Vector3(600.0, 0.0, 0.0)
	for i: int in 3:
		core.add_bolt(Vector3(0.0, float(i + 1), 0.0), v, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0, 0.5 if i == 0 else 4.0, 0.0)
	core.sync_in(6, DELTA)
	core.step_bolts(DELTA, DELTA)
	assert_eq(_slot_ys(core), [1.0, 2.0, 3.0] as Array[float], "three bolts in three slots")
	core.spend_bolt_row(1)
	core.sync_in(7, DELTA)  # drops the spent row
	core.step_bolts(2.0 * DELTA, DELTA)
	assert_eq(int(core.bolt_instances(0)), 3, "the spent bolt's slot stays, empty")
	assert_eq(_slot_ys(core), [1.0, -1.0, 3.0] as Array[float], "the other two keep their slots")
	core.add_bolt(Vector3(0.0, 4.0, 0.0), v, Factions.RAIDERS, 7, null, 0.25, 10.0, Color.WHITE, 0, 4.0, 0.0)
	core.sync_in(8, DELTA)
	core.step_bolts(3.0 * DELTA, DELTA)
	assert_eq(_slot_ys(core), [1.0, 4.0, 3.0] as Array[float], "a new bolt takes the free slot")
	core.sync_in(9, DELTA)
	core.step_bolts(1.0, DELTA)  # the first bolt expires
	assert_eq(_slot_ys(core), [-1.0, 4.0, 3.0] as Array[float], "an expired bolt frees its slot, the others stay put")
	core.sync_in(10, DELTA)
	core.step_bolts(10.0, DELTA)
	assert_eq(int(core.bolt_instances(0)), 0, "no instances once every bolt is gone")
