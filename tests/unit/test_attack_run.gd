extends AiPilotCase
## The attack's gun run (architecture §15.8) in the native brain, on hand-built perceptions with the default
## `RaiderTactics`: approach and circle, the fire gate, the lead from the muzzles and the speed caps. The attacker sits
## at the origin with its nose on -Z and can do nothing but attack; no ship, no physics.

const TARGET_ID: int = 5

var tactics: RaiderTactics
var pilot: AiPilot


func before_each() -> void:
	super()
	profile.aim_error_deg = 0.0
	pilot = _attacker()
	tactics = pilot.profile.tactics


func _attacker(seed_value: int = 99) -> AiPilot:
	return _pilot_of([BehaviourAttack.new()], seed_value)


## The attacker, with a hostile `range_m` ahead of where it would look unturned.
func _at(range_m: float, own_velocity: Vector3 = Vector3.ZERO, target_velocity: Vector3 = Vector3.ZERO,
		basis: Basis = Basis.IDENTITY) -> Perception:
	return _facing(Vector3(0.0, 0.0, -range_m), own_velocity, target_velocity, basis)


func _facing(target_at: Vector3, own_velocity: Vector3, target_velocity: Vector3 = Vector3.ZERO,
		basis: Basis = Basis.IDENTITY) -> Perception:
	var p := _p([_contact(TARGET_ID, "DRONE", Factions.Relation.HOSTILE, target_at, Vector3.FORWARD, target_velocity)])
	p.velocity = own_velocity
	p.basis = basis
	return p


## The attacker's own way to the target at the near closing speed: nothing left to correct.
func _closing() -> Vector3:
	return Vector3(0.0, 0.0, -tactics.closing_near_mps)


func _state() -> String:
	return pilot.describe()["state"]


func test_without_a_hostile_target_it_commands_nothing() -> void:
	var cmd: PilotCommand = _think(pilot, _p())
	assert_eq(cmd.flight.main_left, 0.0)
	assert_false(cmd.combat.fire)
	assert_false(cmd.flight.brake)
	var buoy: Contact = _contact(1, "BUOY", Factions.Relation.NEUTRAL, Vector3(0.0, 0.0, -500.0))
	assert_false(_think(pilot, _p([buoy])).combat.fire, "a neutral buoy is not an enemy")
	assert_eq(pilot.wanted_target_id, PilotBrain.TARGET_NONE)


func test_far_away_it_accelerates_toward_the_target_at_the_far_closing_speed() -> void:
	var cmd: PilotCommand = _think(pilot, _at(3000.0))
	assert_eq(_state(), "approach")
	assert_almost_eq(pilot.desired_velocity, Vector3(0.0, 0.0, -tactics.closing_far_mps), Vector3.ONE * 1e-3)
	assert_gt(cmd.flight.main_left, 0.0, "mains on")
	assert_eq(cmd.flight.main_left, cmd.flight.main_right)
	assert_false(cmd.combat.fire, "out of range")
	var cruise: PilotCommand = _think(pilot, _at(3000.0, Vector3(0.0, 0.0, -tactics.closing_far_mps)))
	assert_almost_eq(cruise.flight.main_left, 0.0, 1e-4, "at the far closing speed: nothing left to do")
	assert_almost_eq(cruise.flight.retro_left, 0.0, 1e-4)


func test_inside_the_near_range_it_slows_to_the_near_closing_speed() -> void:
	var cmd: PilotCommand = _think(pilot, _at(tactics.near_range_m - 100.0, Vector3(0.0, 0.0, -tactics.closing_far_mps)))
	assert_almost_eq(pilot.desired_velocity, _closing(), Vector3.ONE * 1e-3)
	assert_gt(cmd.flight.retro_left, 0.0, "120 m/s is too fast inside 1 500 m: retros")
	assert_eq(cmd.flight.main_left, 0.0)


func test_it_turns_its_nose_toward_the_target() -> void:
	var cmd: PilotCommand = _think(pilot, _facing(Vector3(1000.0, 0.0, -1732.0), Vector3(0.0, 0.0, -tactics.closing_far_mps)))
	assert_gt(cmd.flight.rot.y, 0.0, "30 degrees to the right: yaw right")
	assert_false(cmd.combat.fire)


func test_it_fires_when_in_range_and_on_the_lead_and_not_before() -> void:
	assert_true(_think(pilot, _at(1000.0, _closing())).combat.fire, "a target at rest dead ahead: the lead is dead ahead")
	assert_true(pilot.describe()["firing"])
	assert_eq(pilot.describe()["range_m"], 1000.0)
	assert_false(_think(pilot, _at(1300.0, _closing())).combat.fire, "beyond the fire range")
	var off := Basis(Vector3.UP, deg_to_rad(5.0))
	assert_false(_think(pilot, _at(1000.0, _closing(), Vector3.ZERO, off)).combat.fire, "5 degrees off the lead")


func test_the_cone_tightens_with_range() -> void:
	# At 301 m the miss gate is atan(fire_miss_m / 301) (0.95 degrees for the raider's 5 m): 0.7 of it fires, 1.3 of it does not.
	var gate_rad: float = minf(deg_to_rad(tactics.fire_cone_deg), atan(tactics.fire_miss_m / 301.0))
	var inside := Basis(Vector3.UP, 0.7 * gate_rad)
	var outside := Basis(Vector3.UP, 1.3 * gate_rad)
	assert_true(_think(_attacker(), _at(301.0, _closing(), Vector3.ZERO, inside)).combat.fire)
	assert_false(_think(_attacker(), _at(301.0, _closing(), Vector3.ZERO, outside)).combat.fire)
	assert_false(_think(_attacker(), _at(1100.0, _closing(), Vector3.ZERO, inside)).combat.fire, "the same angle misses at 1 100 m")


func test_it_circles_from_the_circle_s_far_edge_in_and_closes_again_when_it_loses_the_range() -> void:
	_think(pilot, _at(tactics.circle_far_m + 10.0, _closing()))
	assert_eq(_state(), "approach")
	_think(pilot, _at(tactics.circle_far_m - 10.0, _closing()))
	assert_eq(_state(), "circle")
	_think(pilot, _at(tactics.fire_range_m - 10.0))
	assert_eq(_state(), "circle", "still in gun range")
	_think(pilot, _at(tactics.fire_range_m + 10.0))
	assert_eq(_state(), "approach", "out of it: it comes back at once")


func test_a_circling_pilot_goes_sideways_with_its_nose_on_the_target_and_fires() -> void:
	var seen: float = 0.0
	for i: int in roundi(12.0 / DT):
		var cmd: PilotCommand = _think(pilot, _at(600.0))
		assert_true(cmd.combat.fire, "firing all the while")
		assert_almost_eq(cmd.flight.rot, Vector3.ZERO, Vector3.ONE * 1e-3, "the nose stays on it")
		seen = maxf(seen, Vector2(pilot.desired_velocity.x, pilot.desired_velocity.y).length())
	assert_gt(seen, 50.0, "moving across the line of sight")
	assert_lte(seen, tactics.circle_mps + 1e-3)


func test_a_circling_pilot_too_near_backs_off_and_one_too_far_out_comes_in() -> void:
	_think(pilot, _at(tactics.circle_near_m * 0.3))
	assert_gt(pilot.desired_velocity.z, 0.0, "away from it")
	_think(pilot, _at(tactics.fire_range_m - 10.0))
	assert_lt(pilot.desired_velocity.z, 0.0, "toward it")


func test_it_changes_its_course_around_the_target() -> void:
	var courses: Array[Vector2] = []
	for i: int in roundi(20.0 / DT):
		_think(pilot, _at(600.0))
		var way := Vector2(pilot.desired_velocity.x, pilot.desired_velocity.y).normalized()
		if courses.is_empty() or courses[-1].distance_to(way) > 1e-3:
			courses.append(way)
	assert_between(courses.size(), 3, 7, "a new course every few seconds")


func test_it_never_brakes() -> void:
	for range_m: float in [3000.0, 1000.0, 500.0, 250.0, 100.0, 500.0, 3000.0]:
		for i: int in roundi(1.5 / DT):
			assert_false(_think(pilot, _at(range_m, Vector3(0.0, 0.0, -80.0))).flight.brake)


func test_the_same_seed_circles_on_the_same_side_and_others_on_their_own() -> void:
	var sides: Array[Vector3] = []
	for seed_value: int in [1, 2, 3, 4, 5, 6, 7, 8]:
		sides.append(_side(seed_value))
	assert_true(sides.any(func(v: Vector3) -> bool: return v.x > 20.0) and sides.any(func(v: Vector3) -> bool: return v.x < -20.0),
			"both sides occur across seeds")
	assert_eq(_side(4), sides[3])


func _side(seed_value: int) -> Vector3:
	var circling := _attacker(seed_value)
	_think(circling, _at(600.0))
	return circling.desired_velocity


func test_reset_returns_to_the_approach() -> void:
	_think(pilot, _at(500.0))
	assert_eq(_state(), "circle")
	pilot.reset()
	_think(pilot, _at(1000.0, _closing()))
	assert_eq(_state(), "approach")


func test_the_lead_is_solved_from_the_muzzles() -> void:
	# At the closing speed the nose goes to the lead: how far the pilot turns is how far off it the nose is.
	var level: PilotCommand = _think(pilot, _at(400.0, _closing()))
	assert_almost_eq(level.flight.rot, Vector3.ZERO, Vector3.ONE * 1e-5, "from the centre: dead ahead")
	# Guns 1.4 m under the centre (the Starfury's chin): the nose pitches up so the bolts, which carry the ship's own speed
	# too, climb those 1.4 m on the way.
	var low := _attacker()
	var p := _at(400.0, _closing())
	p.muzzle_offset = Vector3(0.0, -1.4, 0.0)
	var up_rad: float = _think(low, p).flight.rot.x / PilotSteering.K_FACE  # for a rate maximum of 1 rad/s
	var flight_s: float = 400.0 / (p.muzzle_speed_mps + tactics.closing_near_mps)
	assert_almost_eq(up_rad, asin(1.4 / flight_s / p.muzzle_speed_mps), 1e-4, "from the muzzles: a little up")


# --- speed caps -----------------------------------------------------------------------------------------------------


func test_the_approach_always_outruns_a_fleeing_target_however_fast() -> void:
	# A player running flat out at 800 m/s, 3 km ahead: the chaser seeks its speed plus the closing speed, never the AI cap.
	_think(pilot, _at(3000.0, Vector3(0.0, 0.0, -600.0), Vector3(0.0, 0.0, -800.0)))
	assert_eq(_state(), "approach")
	assert_almost_eq(pilot.desired_velocity.length(), 800.0 + tactics.closing_far_mps, 1e-2, "gaining at the closing speed")
	assert_gt(pilot.desired_velocity.length(), tactics.max_speed_mps + tactics.closing_far_mps)


func test_against_a_slow_target_the_approach_is_capped() -> void:
	_think(pilot, _at(3000.0, Vector3.ZERO, Vector3(400.0, 0.0, 0.0)))
	assert_lte(pilot.desired_velocity.length(), 400.0 + tactics.closing_far_mps + 1e-3, "a target drifting sideways")
	_think(pilot, _at(3000.0, Vector3.ZERO, Vector3(0.0, 0.0, 100.0)))
	assert_lte(pilot.desired_velocity.length(), tactics.max_speed_mps + tactics.closing_far_mps + 1e-3, "one coming at us")
