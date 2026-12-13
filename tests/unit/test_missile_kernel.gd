extends GutTest
## The missile kernel on the core's rows (M4-T20, architecture §17.13): a guided missile's proportional navigation runs
## natively over its target's row, bit for bit with the steering recorded in `tests/fixtures/parity/missile_kernel.json`
## (taken from the GDScript maths this kernel replaced, `MissileStandin.steer`, since removed). Compared on seeded inputs and
## on seeded flights at a weaving target; a target hidden after the tick's sync is read again and dropped, and a missile
## with no core to read flies straight on.

const NATIVE_CLASS: StringName = &"ScsWeaponRows"
const DT: float = 1.0 / 60.0
const FIXTURE: String = "missile_kernel"
## The steering results are kept as digests of this many in a row, so a mismatch says which chunk moved.
const CHUNK: int = 100

var world: WorldFrame
var projectiles: Node3D
var _saved: Dictionary = {}


func before_each() -> void:
	for key: StringName in WeaponRowsScene.SETTINGS:
		_saved[key] = Settings.get_value(key)
		Settings.set_value(key, true)
	ContactScan.invalidate()
	StaticRows.clear()
	world = WorldFrame.new()
	world.name = "World"
	add_child_autofree(world)
	projectiles = Node3D.new()
	projectiles.name = "Projectiles"
	world.add_child(projectiles)


func after_each() -> void:
	for key: StringName in _saved:
		Settings.set_value(key, _saved[key])
	MissileStandin.native_rows = null
	ContactScan.invalidate()
	Factions.reset()


# `values` as one digest per `CHUNK` of them, and how many there are.
static func _chunks(values: Array) -> Dictionary:
	var digests: Array = []
	for start: int in range(0, values.size(), CHUNK):
		digests.append(ParityFixture.digest(values.slice(start, start + CHUNK)))
	return {"count": values.size(), "chunks": digests}


# The seeded guidance inputs as [at, velocity, target, target velocity, turn rate].
static func _guidance_cases() -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = 31
	var cases: Array = []
	for i: int in 5000:
		var at := Vector3(rng.randf_range(-2e4, 2e4), rng.randf_range(-2e4, 2e4), rng.randf_range(-2e4, 2e4))
		var heading := Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)).normalized()
		var velocity: Vector3 = heading * MissileStandin.SPEED_MPS
		var target: Vector3 = at + Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) \
				* rng.randf_range(0.0, 6000.0)
		var target_v := Vector3(rng.randf_range(-300, 300), rng.randf_range(-300, 300), rng.randf_range(-300, 300))
		match i % 25:
			0:
				target = at  # on top of it
			1:
				velocity = Vector3.ZERO  # no speed
			2:
				target_v = velocity  # no closing at all
		cases.append([at, velocity, target, target_v, MissileStandin.TURN_RATE_RAD_S * (1.0 if i % 7 != 0 else 0.1)])
	return cases


func test_the_guidance_maths_match_the_recorded_steering_bit_for_bit() -> void:
	var recorded: Variant = ParityFixture.stored(FIXTURE, "guidance_seed_31")
	assert_not_null(recorded, "the steering was recorded")
	var rows: Object = ClassDB.instantiate(NATIVE_CLASS)
	var steered: Array = []
	for c: Array in _guidance_cases():
		steered.append(rows.steer(c[0], c[1], c[2], c[3], MissileStandin.NAV_GAIN, c[4], DT))
	assert_eq(ParityFixture.encode(_chunks(steered)), recorded, "the native guidance steers every input as recorded, bit for bit")


# A frozen fighter with a marker and a hull, moved by hand.
func _fighter(at: Vector3) -> RigidBody3D:
	var body := RigidBody3D.new()
	body.freeze = true
	world.add_child(body)
	body.add_to_group(WorldFrame.SHIFTABLE_GROUP)
	body.global_position = at
	var hull := Damageable.new()
	hull.faction = Factions.RAIDERS
	hull.bounding_radius = 8.0
	body.add_child(hull)
	var marker := Targetable.new()
	marker.name = "Targetable"
	marker.faction = Factions.RAIDERS
	body.add_child(marker)
	return body


# A missile launched at `target` from `at`, stepped by hand.
func _missile(at: Vector3, target: Node3D) -> Projectile:
	var missile: Projectile = MissileStandin.launch(projectiles, at, target, 0, Factions.EARTH_ALLIANCE, SimClock.now())
	missile.set_physics_process(false)
	return missile


func _rows(core: SimCore) -> Object:
	var rows: Object = ClassDB.instantiate(NATIVE_CLASS)
	assert_true(rows.attach_core(core.core), "the kernels read the core")
	return rows


# The weaving target's velocity at `t`: triangle waves, so no sine or cosine of the host's libm enters the flight.
static func _weave(weave: float, t: float) -> Vector3:
	return Vector3(150.0 * _triangle(weave * t), 40.0 * _triangle(2.0 * weave * t + 1.0), 180.0)


# A wave of period 4 between -1 and 1, in plain arithmetic.
static func _triangle(x: float) -> float:
	return absf(fposmod(x, 4.0) - 2.0) - 1.0


func test_a_missile_on_the_rows_flies_the_recorded_path_bit_for_bit() -> void:
	var recorded: Variant = ParityFixture.stored(FIXTURE, "flights_seed_4")
	assert_not_null(recorded, "the flights were recorded")
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	var core: SimCore = SimCore.attach(world)
	var rows: Object = _rows(core)
	var flights: Array = []
	for flight: int in 4:
		var start := Vector3(rng.randf_range(-3000, 3000), rng.randf_range(-500, 500), rng.randf_range(-3000, 3000))
		var target: RigidBody3D = _fighter(start + Vector3(rng.randf_range(2000, 4000), 0.0, rng.randf_range(-2000, 2000)))
		var on_rows: Projectile = _missile(start, target)
		var weave: float = rng.randf_range(0.3, 1.5)
		var guide_rows: MissileStandin = MissileStandin.of(on_rows)
		var steered: Array = []
		for tick: int in 900:
			var velocity: Vector3 = _weave(weave, float(tick) * DT)
			target.global_position += velocity * DT
			target.linear_velocity = velocity
			core.sync_now()
			MissileStandin.native_rows = rows
			var v_rows: Vector3 = guide_rows.step(on_rows, DT)
			MissileStandin.native_rows = null
			steered.append(v_rows)
			on_rows.velocity = v_rows
			on_rows.global_position += v_rows * DT
			if on_rows.global_position.distance_to(target.global_position) < 5.0:
				break
		flights.append({"steers": _chunks(steered), "end": on_rows.global_position, "target_kept": guide_rows.target_id == target.get_instance_id()})
	assert_eq(ParityFixture.encode(flights), recorded, "every flight steers as recorded, to the same end, bit for bit")
	assert_gt(MissileStandin.native_steers, 0, "the rows answered")


func test_a_target_hidden_after_the_sync_is_read_again_and_dropped() -> void:
	var core: SimCore = SimCore.attach(world)
	var rows: Object = _rows(core)
	var target: RigidBody3D = _fighter(Vector3(0.0, 0.0, -3000.0))
	var missile: Projectile = _missile(Vector3.ZERO, target)
	var guide: MissileStandin = MissileStandin.of(missile)
	core.sync_now()
	target.visible = false  # parked after the sync: the core has not read it again
	MissileStandin.native_rows = rows
	var v: Vector3 = guide.step(missile, DT)
	assert_eq(guide.target_id, 0, "the hidden target is dropped")
	assert_eq(v, missile.velocity, "and the missile flies straight on")
	var other: Projectile = _missile(Vector3.ZERO, _fighter(Vector3(0.0, 0.0, -2500.0)))
	core.sync_now()
	var before: int = MissileStandin.native_steers
	MissileStandin.of(other).step(other, DT)
	assert_eq(MissileStandin.native_steers, before + 1, "a target on the rows and untouched is steered natively")


func test_a_missile_without_a_core_flies_straight_on() -> void:
	var rows: Object = ClassDB.instantiate(NATIVE_CLASS)  # never attached: no rows to read
	var target: RigidBody3D = _fighter(Vector3(500.0, 0.0, -3000.0))
	target.linear_velocity = Vector3(100.0, 0.0, 0.0)
	var missile: Projectile = _missile(Vector3.ZERO, target)
	MissileStandin.native_rows = rows
	var before: int = MissileStandin.native_steers
	var v: Vector3 = MissileStandin.of(missile).step(missile, DT)
	MissileStandin.native_rows = null
	assert_eq(MissileStandin.native_steers, before, "nothing on the rows answered")
	assert_eq(v, missile.velocity, "so the missile flies straight on")