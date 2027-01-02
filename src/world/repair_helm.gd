class_name RepairHelm
extends RefCounted
## Brings an allied capital to her repair berth (`StationRepairs`) and holds her there, and then gives the helm back to whoever had it. An order
## of someone else's meanwhile counts as calling it off. She stays a real body for as long, however far from the player.
##
## It flies the player's ship too while the pilot wants it (`RepairAutopilot`): from wherever she is and however fast, round what stands in
## between (`RepairWay`).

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
## The player's ship first sheds speed when hers is this far from the one she should have, m/s, until it is as near as the second.
const FAST_MPS: float = 20.0
const SHED_MPS: float = 8.0
## Repaired, she is brought back with this speed when she has drifted so far from the place, m/s and m.
const CREEP_MPS: float = 4.0
const DRIFTED_M: float = 300.0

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
var _way: RepairWay = null  # the player's ship
var _sheds: bool = false


static func take(ship: CapitalShip, world: WorldFrame, cruise_mps: float) -> RepairHelm:
	var out: RepairHelm = _made(ship, world, cruise_mps)
	out._kept = CapitalBrains.of(world).in_play.keep(ship)
	return out


## For the ship the player flies.
static func take_flown(ship: CapitalShip, world: WorldFrame, cruise_mps: float, station: Station) -> RepairHelm:
	var out: RepairHelm = _made(ship, world, cruise_mps)
	out._way = RepairWay.of(ship, station)
	return out


static func _made(ship: CapitalShip, world: WorldFrame, cruise_mps: float) -> RepairHelm:
	var out := RepairHelm.new()
	out._ship = ship
	out._world = world
	out._cruise_mps = cruise_mps
	out._before = ship.helm_orders
	out._given = ship.helm_orders
	out._brake_mps2 = _brake_of(ShipCapability.from_spec(ship.flight_spec, ship.layout))
	return out


static func _brake_of(able: ShipCapability) -> float:
	return BRAKE_SHARE * maxf(able.a_retro, minf(able.a_rcs.x, able.a_rcs.y))


## One tick of the player's ship toward `berth` (the frame of the `station`), or, `repaired`, held where she is. False once something else has
## given her a course.
func steer_flown(station: Transform3D, berth: Vector3, repaired: bool, delta: float) -> bool:
	if not is_same(_ship.helm_orders, _given):
		return false
	_wait_s -= delta
	if _wait_s > 0.0:
		return true
	_wait_s = LOOK_S
	var rest: Vector3 = _world.rest_velocity()
	var place: Vector3 = station * berth
	if repaired:
		var off: Vector3 = place - _ship.global_position
		_order(Vector3.ZERO, rest + (off.normalized() * CREEP_MPS if off.length() > DRIFTED_M else Vector3.ZERO))
		return true
	_way.look(rest)
	var next: Vector3 = _way.next_place(place)
	var way: Vector3 = next - _ship.global_position
	var far: float = way.length()
	var speed: float = minf(_cruise_mps, StoppingDistance.speed_for_mps(maxf(far - LAST_M, 0.0), _brake_of(_way.able)))
	var wish: Vector3 = way.normalized() * speed
	var own: Vector3 = _ship.linear_velocity - rest
	# She turns onto her way only when it is worth it for her length.
	var turns: bool = far > maxf(HOLD_BOW_M, 2.0 * _ship.half_extents().length()) and _way.may_turn(_ship.global_position)
	var heading: Vector3 = way.normalized() if turns else Vector3.ZERO
	_sheds = (own - wish).length() > (SHED_MPS if _sheds else FAST_MPS) and own.length() > speed
	if _sheds or not _way.is_safe(heading, wish, own):
		var how: Array = _way.shed(own, wish)
		_order(how[0], rest + how[1])
		return true
	_order(heading, rest + wish)
	return true


func _order(heading: Vector3, velocity: Vector3) -> void:
	_ship.set_course(heading, velocity, true)
	_given = _ship.helm_orders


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
