extends GutTest
## A missile's guidance: proportional navigation at a constant speed with a turn rate limit. Pure kinematics on the native
## maths the capitals' launchers fly on (`ScsWeaponMaths.steer`; `test_missile_kernel` holds its recording): a missile
## launched at a crossing fighter closes and hits within its lifetime at its turn rate and misses at a tenth of it.

# The missile these flights use.
const SPEED_MPS: float = 350.0
const TURN_RATE_RAD_S: float = 0.6
const NAV_GAIN: float = 4.0
const LIFETIME_S: float = 20.0
const DT: float = 1.0 / 60.0
## The hull sphere of a fighter the size of a Starfury, m: a pass inside it plus the missile's hit radius is a hit.
const FIGHTER_RADIUS_M: float = 5.0

var _maths: Object = null


func before_each() -> void:
	if _maths == null:
		_maths = NativeLib.instantiate(&"ScsWeaponMaths")


func _steer(position: Vector3, velocity: Vector3, target_position: Vector3, target_velocity: Vector3, turn_rate: float) -> Vector3:
	return _maths.steer(position, velocity, target_position, target_velocity, NAV_GAIN, turn_rate, DT)


# Flies a missile from the origin, pointed at the target's start, against a target crossing at constant velocity; returns
# the closest approach (m) and when it came (s).
func _fly(turn_rate: float, target_at: Vector3, target_velocity: Vector3) -> Dictionary:
	var p := Vector3.ZERO
	var v: Vector3 = (target_at - p).normalized() * SPEED_MPS
	var tp: Vector3 = target_at
	var closest: float = INF
	var when: float = -1.0
	for i: int in roundi(LIFETIME_S / DT):
		v = _steer(p, v, tp, target_velocity, turn_rate)
		# The closest point of this tick's relative motion, both flying straight through it.
		var rel0: Vector3 = tp - p
		var rel_step: Vector3 = (target_velocity - v) * DT
		var t: float = clampf(-rel0.dot(rel_step) / maxf(rel_step.length_squared(), 1e-12), 0.0, 1.0)
		var d: float = (rel0 + rel_step * t).length()
		if d < closest:
			closest = d
			when = (float(i) + t) * DT
		p += v * DT
		tp += target_velocity * DT
	return {"miss": closest, "at": when}


func test_a_missile_hits_a_crossing_fighter_within_its_lifetime() -> void:
	var flight: Dictionary = _fly(TURN_RATE_RAD_S, Vector3(0.0, 0.0, -1500.0), Vector3(150.0, 0.0, 0.0))
	assert_lt(float(flight["miss"]), FIGHTER_RADIUS_M + Projectile.hit_radius_for(Projectile.KIND_MISSILE),
			"it passes inside the fighter's hull sphere (%.2f m)" % float(flight["miss"]))
	assert_lt(float(flight["at"]), LIFETIME_S, "before it expires")


func test_it_also_hits_a_fighter_crossing_above_and_climbing() -> void:
	var flight: Dictionary = _fly(TURN_RATE_RAD_S, Vector3(800.0, 400.0, -2500.0), Vector3(-60.0, 90.0, 40.0))
	assert_lt(float(flight["miss"]), FIGHTER_RADIUS_M + Projectile.hit_radius_for(Projectile.KIND_MISSILE),
			"closes in three dimensions (%.2f m)" % float(flight["miss"]))


func test_at_a_tenth_of_the_turn_rate_it_misses() -> void:
	var flight: Dictionary = _fly(TURN_RATE_RAD_S * 0.1, Vector3(0.0, 0.0, -1500.0), Vector3(150.0, 0.0, 0.0))
	assert_gt(float(flight["miss"]), 50.0, "it cannot turn hard enough (%.1f m)" % float(flight["miss"]))


func test_the_turn_per_tick_is_limited_and_the_speed_holds() -> void:
	var v := Vector3(0.0, 0.0, -SPEED_MPS)
	# A target abeam asks for far more than the limit.
	var after: Vector3 = _steer(Vector3.ZERO, v, Vector3(1000.0, 0.0, -10.0), Vector3(0.0, 0.0, 300.0), TURN_RATE_RAD_S)
	assert_almost_eq(after.length(), SPEED_MPS, 1e-3, "constant speed")
	assert_gt(v.angle_to(after), 0.0, "it turns")
	assert_lte(v.angle_to(after), TURN_RATE_RAD_S * DT + 1e-6, "by at most the turn rate")
	assert_gt(after.x, 0.0, "toward the target's side")


func test_a_target_dead_ahead_and_still_needs_no_turn() -> void:
	var v := Vector3(0.0, 0.0, -SPEED_MPS)
	var after: Vector3 = _steer(Vector3.ZERO, v, Vector3(0.0, 0.0, -2000.0), Vector3.ZERO, TURN_RATE_RAD_S)
	assert_almost_eq(v.angle_to(after), 0.0, 1e-6)


func test_it_flies_straight_once_past_or_on_top_of_its_target() -> void:
	var v := Vector3(0.0, 0.0, -SPEED_MPS)
	var after: Vector3 = _steer(Vector3.ZERO, v, Vector3.ZERO, Vector3(10.0, 0.0, 0.0), TURN_RATE_RAD_S)
	assert_eq(after, v, "no line of sight to steer on")


func test_the_launch_points_at_the_lead() -> void:
	var at := Vector3(0.0, 0.0, -2000.0)
	var target_velocity := Vector3(100.0, 0.0, 0.0)
	var dir: Vector3 = InterceptMath.solve(Vector3.ZERO, Vector3.ZERO, at, target_velocity, SPEED_MPS, LIFETIME_S)["aim_dir"]
	assert_almost_eq(dir.length(), 1.0, 1e-5)
	assert_gt(dir.x, 0.0, "ahead of the crossing target")
	var t: float = 2000.0 / SPEED_MPS
	assert_almost_eq(dir.angle_to(at + target_velocity * t), 0.0, 0.05, "about where it will be")
