class_name RepairHelm
extends RefCounted
## Brings an allied capital to her repair berth (`StationRepairs`) and holds her there, and then gives the helm back to whoever had it. An order
## of someone else's meanwhile counts as calling it off. She stays a real body for as long, however far from the player.

## Her course is laid again this often, s.
const LOOK_S: float = 0.5
## She plans to shed her speed with this share of her brakes, and to be at rest so far from the middle of the place, m.
const BRAKE_SHARE: float = 0.4
const LAST_M: float = 60.0
## This near the place she flies straight in, past nothing any more, and keeps her bow where it is, m.
const NEAR_M: float = 2500.0
const HOLD_BOW_M: float = 600.0
## From beside or behind the station she first flies to this far out beside the place, and comes in from there, m.
const BESIDE_M: float = 1500.0
const ROUND_M: float = 400.0
## She is stuck when she has not come nearer by so much in so long, m and s.
const STUCK_M: float = 50.0
const STUCK_S: float = 90.0

var _ship: CapitalShip = null
var _world: WorldFrame = null
var _cruise_mps: float = 200.0
var _brake_mps2: float = 1.0
var _before: Array = []  # her orders until now
var _given: Array = []
var _kept: bool = false
var _wait_s: float = 0.0
var _nearest_m: float = INF
var _stuck_s: float = 0.0
var _outside: bool = false


static func take(ship: CapitalShip, world: WorldFrame, cruise_mps: float) -> RepairHelm:
	var out := RepairHelm.new()
	out._ship = ship
	out._world = world
	out._cruise_mps = cruise_mps
	out._before = ship.helm_orders
	out._given = ship.helm_orders
	var able: ShipCapability = ShipCapability.from_spec(ship.flight_spec, ship.layout)
	out._brake_mps2 = BRAKE_SHARE * maxf(able.a_retro, minf(able.a_rcs.x, able.a_rcs.y))
	out._kept = CapitalBrains.of(world).in_play.keep(ship)
	return out


## One tick toward `berth` (the frame of the `station`), or held there. False once someone else has given her an order.
func steer(station: Transform3D, berth: Vector3, delta: float) -> bool:
	if not is_same(_ship.helm_orders, _given):
		return false
	var at: Vector3 = station.affine_inverse() * _ship.global_position
	var via: Vector3 = berth + Vector3(signf(berth.x) * BESIDE_M, 0.0, 0.0)
	_outside = _outside or at.z < berth.z + BESIDE_M and absf(at.x) > absf(berth.x) - LAST_M or at.distance_to(via) < ROUND_M
	var way: Vector3 = station.basis * ((berth if _outside else via) - at)
	var far: float = way.length() + (0.0 if _outside else BESIDE_M)
	_stuck_s += delta
	if far < _nearest_m - STUCK_M:
		_nearest_m = far
		_stuck_s = 0.0
	_wait_s -= delta
	if _wait_s > 0.0:
		return true
	_wait_s = LOOK_S
	var speed: float = minf(_cruise_mps, StoppingDistance.speed_for_mps(maxf(far - LAST_M, 0.0), _brake_mps2))
	var going: Vector3 = way.normalized()
	_ship.set_course(going if far > HOLD_BOW_M else Vector3.ZERO, _world.rest_velocity() + going * speed, _outside and far < NEAR_M)
	_given = _ship.helm_orders
	return true


func is_stuck() -> bool:
	return _stuck_s > STUCK_S


## The helm is again whose it was, unless she has a new order.
func let_go() -> void:
	if not is_instance_valid(_ship):
		return
	if _kept:
		CapitalBrains.of(_world).in_play.let_park(_ship)
	if not is_same(_ship.helm_orders, _given):
		return
	if _before.is_empty():
		_ship.release_helm()
	else:
		_ship.set_course(_before[0], _before[1], _before[2])
