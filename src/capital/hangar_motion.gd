class_name HangarMotion
extends RefCounted
## How a carrier's own flying reaches the craft that come home to it. A craft's steering answers a difference in velocity, so
## behind a carrier under thrust it trails by as much as the carrier gains in a second and never comes up to its bay: `lead`
## gives it that gain ahead. A carrier that swings round faster than a craft can fly the circle its bay's approach point makes
## (`swinging`) can take nobody in and send nobody out: its craft wait outside, clear of the hull, until it has steadied.

## The approach point's pull toward the carrier's middle above which it swings too fast, and under which it is steady again, m/s2.
## A Starfury pushes 15 sideways and needs the rest to close.
const SWING_MPS2: float = 8.0
const STEADY_MPS2: float = 4.0
## Steady for this long before the bays work again, s.
const STEADY_S: float = 0.5
## A change of velocity harder than this is no thrust but the World changing its frame, m/s2.
const FRAME_JUMP_MPS2: float = 100.0
## The time the carrier's thrust is evened out over, s.
const SMOOTH_S: float = 0.25

## Whether the carrier turns too fast for its craft now.
var swinging: bool = false
## Its thrust, World frame, m/s2.
var thrust: Vector3 = Vector3.ZERO

var _reach_m: float = 0.0
var _last: Vector3 = Vector3.ZERO
var _last_tick: int = -2
var _steady_s: float = STEADY_S


## The carrier's `cradles`: how far from its middle the farthest approach point lies.
func setup(cradles: CarrierCradles) -> void:
	_reach_m = 0.0
	for i: int in cradles.count():
		_reach_m = maxf(_reach_m, cradles.approach_point(i).length())


## One tick of the carrier's flying; its dock's `rows` hear of it.
func step(body: RigidBody3D, delta: float, rows: ScsDockRows) -> void:
	var tick: int = Engine.get_physics_frames()
	if tick != _last_tick + 1:
		_last = body.linear_velocity  # nobody watched it for a while
		thrust = Vector3.ZERO
	var gained: Vector3 = (body.linear_velocity - _last) / delta
	_last = body.linear_velocity
	_last_tick = tick
	if gained.length() < FRAME_JUMP_MPS2:
		thrust += (gained - thrust) * minf(delta / SMOOTH_S, 1.0)
	var pull: float = body.angular_velocity.length_squared() * _reach_m
	_steady_s = _steady_s + delta if pull < STEADY_MPS2 else 0.0
	if pull > SWING_MPS2:
		swinging = true
	elif _steady_s >= STEADY_S:
		swinging = false
	rows.set_motion(swinging, thrust)


## What to add to the velocity a craft of the carrier is to hold, so that it keeps up with the thrust.
func lead() -> Vector3:
	return thrust * PilotSteering.HORIZON_S
