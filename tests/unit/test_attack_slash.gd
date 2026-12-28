extends AiPilotCase
## The attack's slashing pass in the native brain, on hand-built perceptions: a pass at speed on a lead course with the fire
## gate deciding, a turn and burn once the range opens after closest approach, then a chase that settles at its range. The
## attacker sits at the origin and can do nothing but attack; a rookie flies every run as a slashing pass.

const ROOKIE_SKILL: float = 0.2
const PASS_OFFSET_M: float = 200.0
const CLOSE_PASS_OFFSET_M: float = 100.0
const CHASE_RANGE_M: float = 500.0
const CHASE_CLOSING_MPS: float = 60.0
const CHASE_OPENING_MPS: float = 30.0
const LOST_RANGE_FACTOR: float = 1.5

var tactics: RaiderTactics
var pilot: AiPilot


func before_each() -> void:
	super()
	profile.slashing = true
	profile.aim_error_deg = 0.0
	profile.tactics = load(AiProfile.STARFURY_TACTICS_PATH) as RaiderTactics
	pilot = _slasher(AiTemperament.BALANCED)


func _slasher(aggression: float) -> AiPilot:
	var made := AiPilot.new(profile, 1, [BehaviourAttack.new()], AiTemperament.new(ROOKIE_SKILL, aggression))
	assert_eq(made.temperament.slash_chance(), 1.0, "every run is a slashing pass")
	tactics = made.profile.tactics
	return made


func _engage(target_at: Vector3, own_velocity: Vector3 = Vector3.ZERO, basis: Basis = Basis.IDENTITY,
		target_velocity: Vector3 = Vector3.ZERO) -> PilotCommand:
	var p := _p([_contact(5, "DRONE", Factions.Relation.HOSTILE, target_at, Vector3.FORWARD, target_velocity)])
	p.velocity = own_velocity
	p.basis = basis
	return _think(pilot, p)


func _attack() -> BehaviourAttack:
	return pilot.behaviour(&"attack") as BehaviourAttack


func _state() -> String:
	return pilot.describe()["state"]


## Flies past a target at rest and turns back onto it: in the chase.
func _into_chase() -> void:
	var behind := Vector3(0.0, 0.0, 100.0)
	_engage(Vector3(0.0, 0.0, -50.0), Vector3(0.0, 0.0, -150.0))
	_engage(behind, Vector3(0.0, 0.0, -150.0))
	_engage(behind, Vector3(0.0, 0.0, 10.0), Basis(Vector3.UP, PI))
	assert_eq(_state(), "chase")


func test_the_pass_closes_at_speed_on_the_lead_and_fires_through_the_gate() -> void:
	var cmd: PilotCommand = _engage(Vector3(0.0, 0.0, -3000.0))
	assert_true(_attack().uses_slash)
	assert_eq(_state(), "pass")
	var aim := (Vector3(0.0, 0.0, -3000.0) + Vector3.UP * PASS_OFFSET_M).normalized()  # no sideways motion yet: up
	assert_almost_eq(pilot.desired_velocity, aim * tactics.closing_far_mps, Vector3.ONE * 1e-3,
			"closing at speed, on a course that goes by 200 m to the side")
	assert_false(cmd.combat.fire, "beyond the fire range")
	cmd = _engage(Vector3(0.0, 0.0, -800.0), Vector3(0.0, 0.0, -150.0))
	assert_true(cmd.combat.fire, "nose on the target inside the fire range: the gate says fire")
	assert_true(_attack().firing)
	cmd = _engage(Vector3(0.0, 0.0, -790.0), Vector3(0.0, 0.0, -150.0), Basis(Vector3.UP, deg_to_rad(5.0)))
	assert_eq(_state(), "pass")
	assert_false(cmd.combat.fire, "5 degrees off at 790 m misses: hold fire")


func test_the_pass_goes_by_on_the_side_it_is_already_moving_to() -> void:
	_engage(Vector3(0.0, 0.0, -2000.0), Vector3(30.0, 0.0, -150.0))
	var aim := (Vector3(0.0, 0.0, -2000.0) + Vector3.RIGHT * PASS_OFFSET_M).normalized()
	assert_almost_eq(pilot.desired_velocity.normalized(), aim, Vector3.ONE * 1e-4, "drifting right: by on the right")


func test_a_reckless_pilots_close_pass_goes_by_at_100_m() -> void:
	pilot = _slasher(1.0)
	assert_eq(pilot.temperament.close_pass_chance(), 1.0)
	_engage(Vector3(0.0, 0.0, -2000.0), Vector3(30.0, 0.0, -150.0))
	var aim := (Vector3(0.0, 0.0, -2000.0) + Vector3.RIGHT * CLOSE_PASS_OFFSET_M).normalized()
	assert_almost_eq(pilot.desired_velocity.normalized(), aim, Vector3.ONE * 1e-4)


func test_once_the_range_opens_it_turns_and_burns_back_then_chases() -> void:
	_engage(Vector3(0.0, 0.0, -300.0), Vector3(0.0, 0.0, -150.0))
	_engage(Vector3(0.0, 0.0, -50.0), Vector3(0.0, 0.0, -150.0))
	assert_eq(_state(), "pass")
	var behind := Vector3(0.0, 0.0, 100.0)  # passed: the target is now behind
	_engage(behind, Vector3(0.0, 0.0, -150.0))
	assert_eq(_state(), "turn", "the range opened after closest approach")
	assert_eq(_attack().passes, 1)
	assert_true(pilot.desired_all_axes, "mains, retros and RCS together")
	assert_gt(pilot.desired_velocity.z, 0.0, "burning back toward the target")
	_engage(behind, Vector3(0.0, 0.0, 10.0), Basis(Vector3.UP, PI))
	assert_eq(_state(), "chase", "nose round onto the target and closing again")


func test_the_chase_settles_at_its_range_and_a_lost_target_starts_a_new_pass() -> void:
	_into_chase()
	var drift := Vector3(0.0, 0.0, -80.0)
	_engage(Vector3(0.0, 0.0, -CHASE_RANGE_M), drift, Basis.IDENTITY, drift)
	assert_almost_eq(pilot.desired_velocity, drift, Vector3.ONE * 1e-3, "at the chase range: the target's velocity")
	_engage(Vector3(0.0, 0.0, -1500.0), drift, Basis.IDENTITY, drift)
	assert_almost_eq(pilot.desired_velocity.z - drift.z, -CHASE_CLOSING_MPS, 1e-3, "closing, at most 60 m/s")
	_engage(Vector3(0.0, 0.0, -200.0), drift, Basis.IDENTITY, drift)
	assert_almost_eq(pilot.desired_velocity.z - drift.z, CHASE_OPENING_MPS, 1e-3, "too close: opening")
	_engage(Vector3(0.0, 0.0, -tactics.fire_range_m * LOST_RANGE_FACTOR - 100.0), drift, Basis.IDENTITY, drift)
	assert_eq(_state(), "pass", "lost: a new pass")
