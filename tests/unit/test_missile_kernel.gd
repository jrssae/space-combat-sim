extends GutTest
## A missile's proportional navigation runs natively (`weapon_kernels::steer`, architecture §17.13), bit for bit with the
## steering recorded in `tests/fixtures/parity/missile_kernel.json` (taken from the GDScript maths this kernel replaced),
## compared on seeded inputs.

const NATIVE_CLASS: StringName = &"ScsWeaponMaths"
const DT: float = 1.0 / 60.0
const FIXTURE: String = "missile_kernel"
## The steering results are kept as digests of this many in a row, so a mismatch says which chunk moved.
const CHUNK: int = 100
# The missile of the recording.
const SPEED_MPS: float = 350.0
const TURN_RATE_RAD_S: float = 0.6
const NAV_GAIN: float = 4.0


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
		var velocity: Vector3 = heading * SPEED_MPS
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
		cases.append([at, velocity, target, target_v, TURN_RATE_RAD_S * (1.0 if i % 7 != 0 else 0.1)])
	return cases


func test_the_guidance_maths_match_the_recorded_steering_bit_for_bit() -> void:
	var recorded: Variant = ParityFixture.stored(FIXTURE, "guidance_seed_31")
	assert_not_null(recorded, "the steering was recorded")
	var maths: Object = ClassDB.instantiate(NATIVE_CLASS)
	var steered: Array = []
	for c: Array in _guidance_cases():
		steered.append(maths.steer(c[0], c[1], c[2], c[3], NAV_GAIN, c[4], DT))
	assert_eq(ParityFixture.encode(_chunks(steered)), recorded, "the native guidance steers every input as recorded, bit for bit")
