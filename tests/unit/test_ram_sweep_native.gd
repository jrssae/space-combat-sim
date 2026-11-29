extends GutTest
## The ram resolver's swept test in the native core (M10-T68, `ScsRamSweep`): a capital of hundreds of volumes keeps a tree
## over them, so a fighter beside it tests only the volumes near it, and the answers stay the ones the GDScript pass over
## every volume gave (`RamSweepReference`), bit for bit, with the same volumes placed. The kernel is engine-free, held to the
## kernels' rules like the others in `test_sim_core`.

const SimCoreTest = preload("res://tests/unit/test_sim_core.gd")
const KERNEL_FILE: String = "res://native/src/ram_sweep.rs"
const KERNEL_USER: String = "res://native/src/ram_sweep_rows.rs"
const KERNEL_USE_ALLOWED: Array[String] = ["use godot::builtin::{Basis, Vector3};", "use crate::v3::"]
## An Omega-sized capital: this many volumes along this many metres (an Omega has 383 over about 1.5 km).
const CAPITAL_VOLUMES: int = 400
const CAPITAL_SPAN_M: float = 700.0
const PAIRS: int = 120


func test_the_kernel_holds_no_engine_type() -> void:
	var violations: PackedStringArray = SimCoreTest._engine_free_violations(KERNEL_FILE, SimCoreTest.KERNEL_FORBIDDEN,
			KERNEL_USE_ALLOWED)
	assert_eq(violations, PackedStringArray(), "the swept test's kernel is engine-free")
	assert_true(FileAccess.get_file_as_string(KERNEL_USER).contains("use crate::ram_sweep::"), "the shell reads the kernel")
	assert_false(FileAccess.get_file_as_string(KERNEL_FILE).contains("static mut"), "no shared state in the kernel")


func test_a_capital_and_its_fighters_ram_as_the_gdscript_pass_did() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6801
	var capital: Damageable = _hull(rng, CAPITAL_VOLUMES, CAPITAL_SPAN_M, 14.0)
	var resolver := RamResolver.new()
	var reference := RamSweepReference.new()
	var hits: int = 0
	var sweeps: int = 0
	for p: int in PAIRS:
		var fighter: Damageable = _hull(rng, 13, 7.0, 2.0)
		var origin := Vector3(rng.randf_range(-3000.0, 3000.0), rng.randf_range(-300.0, 300.0), rng.randf_range(-3000.0, 3000.0))
		var big_basis := Basis.from_euler(Vector3(rng.randf_range(-0.3, 0.3), rng.randf() * TAU, 0.0))
		# Inside the capital's box, beside its volumes, so the early rejects pass and the volumes decide.
		var inside := Vector3(rng.randf_range(-70.0, 70.0), rng.randf_range(-35.0, 35.0), rng.randf_range(-720.0, 720.0))
		var move := Vector3(rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0), rng.randf_range(-1.0, 1.0)) \
				* rng.randf_range(0.0, 15.0)
		var small: Dictionary = _entry(fighter, origin + big_basis * inside, Basis.from_euler(Vector3(rng.randf(), rng.randf() * 6.0,
				rng.randf())), move)
		var big: Dictionary = _entry(capital, origin, big_basis, Vector3(rng.randf_range(-1.0, 1.0), 0.0, rng.randf_range(-1.0, 1.0)))
		for order: Array in [[small, big], [big, small]]:
			for deep: bool in [true, false]:
				var placed_before: int = resolver.volumes_placed
				var reference_before: int = reference.volumes_placed
				var answer: Dictionary = resolver._sweep_pair(order[0], order[1], deep)
				var expected: Dictionary = reference.sweep_pair(order[0], order[1], deep)
				assert_eq(var_to_str(answer), var_to_str(expected), "pair %d: the same answer" % p)
				assert_eq(resolver.volumes_placed - placed_before, reference.volumes_placed - reference_before,
						"pair %d: the same volumes placed" % p)
				hits += 0 if answer.is_empty() else 1
				sweeps += 1
	resolver.free()
	gut.p("%d hits among %d sweeps" % [hits, sweeps])
	assert_gt(hits, sweeps / 20, "enough pairs met to compare their points")
	assert_lt(hits, sweeps * 9 / 10, "and enough missed")


func test_a_hull_that_changes_size_is_swept_as_it_is_now() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6802
	var capital: Damageable = _hull(rng, 40, 100.0, 10.0)
	var fighter: Damageable = _hull(rng, 13, 7.0, 2.0)
	var resolver := RamResolver.new()
	var reference := RamSweepReference.new()
	var big: Dictionary = _entry(capital, Vector3.ZERO, Basis.IDENTITY, Vector3.ZERO)
	var matched: int = 0
	for factor: float in [1.0, 0.5, 2.0, 1.0]:
		fighter.set_hull_scale(factor)
		for z: int in 10:
			var small: Dictionary = _entry(fighter, Vector3(0.0, 0.0, -110.0 + z * 22.0), Basis.IDENTITY, Vector3(0.0, 0.0, 12.0))
			var answer: Dictionary = resolver._sweep_pair(small, big, true)
			assert_eq(var_to_str(answer), var_to_str(reference.sweep_pair(small, big, true)), "scale %.1f, place %d" % [factor, z])
			matched += 1
	assert_eq(matched, 40)
	resolver.free()


func test_hulls_out_of_play_are_let_go() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 6803
	var a: Damageable = _hull(rng, 13, 7.0, 2.0)
	var b: Damageable = _hull(rng, 13, 7.0, 2.0)
	var resolver := RamResolver.new()
	var first: Dictionary = _entry(a, Vector3(0.0, 0.0, -20.0), Basis.IDENTITY, Vector3(0.0, 0.0, 30.0))
	var second: Dictionary = _entry(b, Vector3.ZERO, Basis.IDENTITY, Vector3.ZERO)
	var answer: String = var_to_str(resolver._sweep_pair(first, second, true))
	assert_eq(resolver.sweeper.hull_count(), 2, "both hulls' volumes kept")
	for _t: int in 700:
		resolver.sweeper.end_tick()
	assert_eq(resolver.sweeper.hull_count(), 0, "let go after ten seconds unswept")
	assert_eq(var_to_str(resolver._sweep_pair(first, second, true)), answer, "and handed over again when swept")
	resolver.free()


# A hull of `count` boxes and capsules spread `span` metres along z round its origin.
func _hull(rng: RandomNumberGenerator, count: int, span: float, size: float) -> Damageable:
	var collision: Array[Dictionary] = []
	for i: int in count:
		var at := Vector3(rng.randf_range(-span * 0.1, span * 0.1), rng.randf_range(-span * 0.05, span * 0.05),
				rng.randf_range(-span, span))
		var turn := Basis.from_euler(Vector3(rng.randf_range(-0.4, 0.4), rng.randf_range(-3.0, 3.0), rng.randf_range(-0.4, 0.4)))
		var shape: Shape3D
		if i % 3 == 0:
			var capsule := CapsuleShape3D.new()
			capsule.radius = rng.randf_range(0.3, size * 0.5)
			capsule.height = capsule.radius * 2.0 + rng.randf_range(0.5, size * 2.0)
			shape = capsule
		else:
			var box := BoxShape3D.new()
			box.size = Vector3(rng.randf_range(0.4, size * 2.0), rng.randf_range(0.3, size), rng.randf_range(0.5, size * 3.0))
			shape = box
		collision.append({"name": "part %d" % i, "shape": shape, "transform": Transform3D(turn, at)})
	var hull := Damageable.new()
	hull.setup(collision, 300.0, &"raiders")
	autofree(hull)
	return hull


# A hull as `RamResolver._hull` gives it, at `at` with `basis`, moving by `move` over the tick.
func _entry(hull: Damageable, at: Vector3, basis: Basis, move: Vector3) -> Dictionary:
	return {"damageable": hull, "body": null, "id": hull.get_instance_id(), "rigid": true, "basis": basis,
			"to_body": basis.transposed(), "mass": 1.0, "velocity": move * 60.0, "start": at, "end": at + move}
