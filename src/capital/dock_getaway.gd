class_name DockGetaway
extends RefCounted
## How a craft gets clear of a ship that does not wait for it (`DockCollars`): straight out of its port, and aside once the ship
## comes after it.
##
## No engine outruns a hull that turns: a bow 500 m off sweeps by at 300 m/s, a shuttle gains 12 m/s each second. So, as in the mouth of a
## swinging carrier's bay, the hull carries the craft round with it while it is within the hull's reach, and pushes it ahead while it comes
## after it. The craft flies its lane in that frame on its own engines, and is let go out of reach or once the ship is steady again.

## From this far out it steers aside of a ship that comes after it, m.
const VEER_M: float = 40.0
## A ship that gained more than this along the craft's way out comes after it, m/s.
const CHASED_MPS: float = 2.0
## Beyond the hull's farthest corner it is out of reach by this much more, m, and what the hull gives it fades over this long, s.
const SPARE_M: float = 30.0
const FADE_S: float = 1.5
## How fast it is turned back to how it lay against the hull, 1/s.
const STRAIGHTEN: float = 2.0

var _dock: ShipDock = null
var _entry: Dictionary = {}
var _ship: CapitalShip = null
var _craft: Ship = null
# In the ship's frame: its way out, the middle of its lane, and how it lay.
var _out: Vector3 = Vector3.ZERO
var _from: Vector3 = Vector3.ZERO
var _lay: Basis = Basis.IDENTITY
var _on_lane: bool = true
var _reach_m: float = 0.0
# Against the World's rest: the ship's velocity as the craft came clear of its flanks, and what the hull gives the craft now.
var _start: Vector3 = Vector3.ZERO
var _given: Vector3 = Vector3.ZERO
var _axes: Basis = Basis.IDENTITY  # the ship's, last tick
var _carry: float = 1.0  # how much of the turn it is given, 0 to 1
var _push: float = 1.0  # and of the ship's way after it


## For the craft of visit `entry`, mated or anywhere on its way in or out; off the lane it flies straight away from the hull.
func _init(dock: ShipDock, entry: Dictionary, on_lane: bool) -> void:
	_dock = dock
	_entry = entry
	_ship = dock.ship
	_craft = entry["craft"]
	_axes = _ship.global_basis.orthonormalized()
	_on_lane = on_lane
	_from = (entry["mate"] as Transform3D).origin if on_lane else _place()
	_out = dock.ports.outs[int(entry["port"])] if on_lane else _from.normalized()
	_lay = _axes.inverse() * _craft.global_basis.orthonormalized()
	_start = _ship.linear_velocity - _rest()
	_given = _ship.angular_velocity.cross(_craft.global_position - _ship.global_position)
	_reach_m = swing_m(_ship) + SPARE_M


## How far from the middle of `ship` its hull can come as it turns, m.
static func swing_m(ship: CapitalShip) -> float:
	var box: AABB = ship.outline()
	var far: float = 0.0
	for i: int in 8:
		far = maxf(far, box.get_endpoint(i).length())
	return far


## One tick, before its command: the hull's motion is handed on to it.
func step(delta: float) -> void:
	var axes: Basis = _ship.global_basis.orthonormalized()
	var own: Vector3 = _axes.inverse() * _own_velocity()
	_axes = axes
	if _ship.outline().grow(SPARE_M).has_point(_place()):
		_start = _ship.linear_velocity - _rest()  # still between its fins and masts: it goes wherever the ship goes
	if _is_out_of_reach():
		_carry = move_toward(_carry, 0.0, delta / FADE_S)
	_push = move_toward(_push, 1.0 if _is_ahead() else 0.0, delta / FADE_S)
	_given = _ship.angular_velocity.cross(_craft.global_position - _ship.global_position) * _carry + axes * _out * _chased_mps() * _push
	_craft.linear_velocity = _rest() + _start + _given + axes * own
	if _carry > 0.0:
		var off: Quaternion = ((axes * _lay) * _craft.global_basis.orthonormalized().inverse()).get_rotation_quaternion()
		if off.w < 0.0:
			off = -off
		var back: Vector3 = off.get_axis() * off.get_angle() * STRAIGHTEN if off.get_angle() > 1e-4 else Vector3.ZERO
		_craft.angular_velocity = (_ship.angular_velocity + back) * _carry
	if out_m() > float(_dock.options["final_m"]):
		_dock.set_excepted(_entry, false)


## Its command this tick: out at `speed_mps` against the hull that carries it.
func command(speed_mps: float, capability: ShipCapability) -> FlightCommand:
	var way: Vector3 = _out
	var on: Vector3 = _ship.global_transform * _from
	if _comes_after() and out_m() > VEER_M:
		way = (_out + _aside()).normalized()
		on = _craft.global_position
	return DockAutopilot.lane(_craft.global_position, _own_velocity(), _craft.global_basis, on, _axes * way, speed_mps, capability, 0.0,
			-(_axes * _lay).z)


## How far it has come along its way out, m.
func out_m() -> float:
	return (_place() - _from).dot(_out)


## Whether it needs the ship no longer: `release_m` out and past the hull's swing with the ship steady, or out of its reach; never while
## the ship comes after it.
func is_clear(release_m: float) -> bool:
	if _comes_after():
		return false
	return _carry <= 0.0 or out_m() >= release_m and is_past_swing(_ship, _craft) \
			and _ship.angular_velocity.length() <= deg_to_rad(float(_dock.options["turn_max_dps"]))


## Whether no turn of `ship` can bring its hull to `craft`.
static func is_past_swing(ship: CapitalShip, craft: Ship) -> bool:
	return craft.global_position.distance_to(ship.global_position) >= swing_m(ship)


func _is_out_of_reach() -> bool:
	return _craft.global_position.distance_to(_ship.global_position) > _reach_m


func _place() -> Vector3:
	return _axes.inverse() * (_craft.global_position - _ship.global_position)


# Its own velocity against what the ship gave it, World.
func _own_velocity() -> Vector3:
	return _craft.linear_velocity - _rest() - _start - _given


# How much the ship gained along the craft's way out since it came clear of its flanks, m/s.
func _chased_mps() -> float:
	return maxf((_ship.linear_velocity - _rest() - _start).dot(_axes * _out), 0.0)


# Whether it would be run down if it were not pushed on.
func _comes_after() -> bool:
	return _push > 0.0 and _chased_mps() > CHASED_MPS


# Whether the hull is behind it, seen along its way out.
func _is_ahead() -> bool:
	var box: AABB = _ship.outline().grow(SPARE_M)
	var at: Vector3 = _place()
	for axis: int in 3:
		if absf(_out[axis]) < 0.5 and (at[axis] < box.position[axis] or at[axis] > box.end[axis]):
			return false
	return true


# The shortest way out from ahead of the hull, square to the way out, the ship's frame.
func _aside() -> Vector3:
	var box: AABB = _ship.outline()
	var at: Vector3 = _place()
	var best := Vector3.ZERO
	var least: float = INF
	for axis: int in 3:
		for side: float in [-1.0, 1.0]:
			var way := Vector3.ZERO
			way[axis] = side
			var left: float = box.end[axis] - at[axis] if side > 0.0 else at[axis] - box.position[axis]
			if absf(way.dot(_out)) < 0.5 and left < least:
				least = left
				best = way
	return best


func _rest() -> Vector3:
	var world: WorldFrame = WorldFrame.of(_ship)
	return world.rest_velocity() if world != null else Vector3.ZERO
