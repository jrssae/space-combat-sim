class_name HangarCamera
extends RefCounted
## The front end's camera in the reference station's Cobra hall (Q182, Q183): one slow loop with no cut. It walks the catwalk at
## eye height from the hall's fore end until past the last fighter, looking aft and in at the racked Starfuries' noses; turns to
## that last fighter and descends beside it; crosses behind the last bay door, between the last two fighters, looking up at the
## tail of the one ahead; walks the floor back to the fore end on the bare metal between the bay doors' caution stripes and the
## wall, looking fore and in at the fighters' tails; and climbs across in front of the first fighter's nose, keeping it in view, to
## where the catwalk walk began.
##
## The path is a list of key poses (time, place, heading and pitch) joined by a closed cubic: speed and turn rate never jump,
## at the loop's seam either. A Starfury is in the clear part of the frame all the way round. The racks stay on the frame's right,
## clear of the menu column on the left, but for the last fighter's own hull while the camera descends beside it. The pans' keys come
## from a search over heading and pitch along their paths: one of the near fighters in the frame, the turn rate capped, the racks
## out of the column where that allows it. Pure, so the path is tested without the hall.
##
## The frame is `HangarBackdrop`'s: x across the hall, y up from the doors' plane, z along it with the fighters' noses toward -z.

enum Leg { CATWALK, PAN_DOWN, FLOOR, PAN_UP }

const LEG_NAMES: Array[String] = ["catwalk", "pan down", "floor", "pan up"]
## The catwalk along the +x wall (its deck 6 m above the doors' plane) and the floor's lane on the -x side, midway between the bay
## doors' caution stripes (they end 11.8 m from the hall's middle) and the canisters and consoles by the wall: where the camera
## walks. On the floor it is 1.8 m (6 ft) up.
const CATWALK := Vector2(14.3, 7.6)
const FLOOR := Vector2(-12.9, 2.3)
## Where each walk looks: along the hall, turned in toward the row by this much, at this pitch (deg). Any further in and the racks'
## far end would run into the menu's column.
const CATWALK_LOOK := Vector2(28.0, -2.0)
const FLOOR_LOOK := Vector2(28.0, 10.0)
## Toward its end a walk turns with the last fighter it passes, which stays this far right of the frame's middle, deg.
const WATCHED_OFF_DEG: float = 12.0
## Walking speed, how long each walk takes to reach it and to stop, and how often a walk sets a key.
const WALK_SPEED: float = 1.3
const WALK_RAMP_S: float = 8.0
const WALK_KEY_S: float = 4.0
## Where the walks begin and end: the catwalk walk from this far in from the hall's fore end to this far past the last
## fighter's hang point; the floor walk from this far fore of it to this far in from the fore end.
const CATWALK_FORE_M: float = 7.5
const PAST_LAST_M: float = 4.0
const FLOOR_FROM_LAST_M: float = 9.0
const FLOOR_FORE_M: float = 8.5
## The pans' key poses after the leg's start, `PAN_KEY_S` apart: x, y, z from a reference (the last fighter's hang point, or the
## hall's fore end), heading (deg, 0 looks fore, 90 toward -x) and pitch (deg, up positive).
## The pan down turns to the last fighter and sinks beside it to the floor by the wall, then crosses the hall over the metal aft of
## the last bay door, under the gap between the last two fighters; the pan up turns through +x onto the first fighter's nose and
## keeps it in view across the hall to the catwalk.
const PAN_KEY_S: float = 2.0
const DOWN_KEYS: Array[Array] = [
	[14.15, 7.57, 4.36, 83.6, 0.0],
	[13.66, 7.47, 5.43, 82.6, 4.0],
	[12.45, 6.73, 5.89, 80.8, 7.9],
	[11.71, 5.41, 5.51, 78.1, 11.0],
	[11.45, 4.12, 4.66, 73.7, 12.2],
	[11.38, 3.19, 3.40, 67.4, 11.0],
	[11.40, 2.62, 1.93, 60.1, 7.8],
	[11.42, 2.30, 0.39, 53.4, 3.5],
	[11.37, 2.17, -1.18, 48.7, -1.7],
	[10.90, 2.11, -2.68, 46.2, -7.0],
	[10.03, 2.10, -3.98, 45.0, -10.4],
	[8.56, 2.08, -4.48, 43.9, -10.0],
	[6.99, 2.08, -4.58, 42.2, -5.9],
	[5.41, 2.09, -4.59, 39.4, 0.4],
	[3.84, 2.10, -4.57, 35.5, 7.6],
	[2.26, 2.10, -4.57, 30.6, 14.1],
	[0.68, 2.10, -4.57, 24.9, 19.0],
	[-0.89, 2.10, -4.57, 18.6, 22.0],
	[-2.47, 2.10, -4.57, 11.6, 23.1],
	[-4.05, 2.10, -4.57, 4.0, 22.5],
	[-5.62, 2.10, -4.58, -3.4, 20.9],
	[-7.20, 2.10, -4.57, -9.7, 19.1],
	[-8.78, 2.12, -4.51, -14.1, 17.4],
	[-10.35, 2.16, -4.50, -17.3, 16.4],
	[-11.92, 2.23, -4.61, -20.4, 16.0],
	[-12.73, 2.29, -5.86, -23.6, 15.5],
	[-12.91, 2.30, -7.42, -26.1, 14.1],
	[-12.90, 2.30, -8.61, -27.5, 11.5],
]
const UP_KEYS: Array[Array] = [
	[-12.85, 2.31, 8.05, -128.0, 8.0],
	[-12.51, 2.36, 6.77, -132.0, 8.0],
	[-11.00, 2.53, 5.84, -136.0, 8.0],
	[-9.24, 2.78, 5.56, -140.0, 8.0],
	[-7.46, 3.08, 5.43, -144.0, 8.0],
	[-5.68, 3.39, 5.35, -148.0, 8.0],
	[-3.91, 3.72, 5.30, -152.0, 8.0],
	[-2.13, 4.06, 5.25, -156.0, 8.0],
	[-0.36, 4.42, 5.22, -160.0, 8.0],
	[1.41, 4.79, 5.20, -164.0, 8.0],
	[3.17, 5.16, 5.19, -168.0, 8.0],
	[4.94, 5.55, 5.19, -172.0, 8.0],
	[6.69, 5.98, 5.21, -176.0, 7.9],
	[8.43, 6.46, 5.24, -180.1, 7.6],
	[10.17, 6.94, 5.31, -184.4, 6.6],
	[11.92, 7.36, 5.48, -189.4, 4.9],
	[13.64, 7.61, 5.93, -195.1, 2.6],
	[14.24, 7.61, 7.05, -201.4, -0.4],
]

## The racked fighters' hang points, fore to aft (the second wave's between the first's).
var hang: Array[Vector3] = []
## The hall's ends along z.
var hall_z := Vector2(-106.5, 106.5)

var _times: PackedFloat64Array = PackedFloat64Array()  # each key's time, s; the loop's period after the last
var _places: Array[Vector3] = []
var _angles: Array[Vector2] = []  # heading and pitch, rad; the heading unwrapped key to key
var _period: float = 0.0
var _leg_starts: Array[float] = []


## A camera for the hall between `p_hall_z` (its ends along z) with the fighters hanging at `p_hang` (any order).
static func create(p_hang: Array[Vector3], p_hall_z: Vector2) -> HangarCamera:
	var made := HangarCamera.new()
	made.hang = p_hang.duplicate()
	made.hang.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.z < b.z)
	made.hall_z = p_hall_z
	made._plan()
	return made


## One time round the loop, s.
func period() -> float:
	return _period


## When `leg` starts, s into the loop.
func leg_start(leg: Leg) -> float:
	return _leg_starts[leg]


## The leg the camera is on `time_s` into the loop.
func leg_at(time_s: float) -> Leg:
	var t: float = fposmod(time_s, _period)
	for leg: int in range(Leg.PAN_UP, Leg.CATWALK, -1):
		if t >= _leg_starts[leg]:
			return leg as Leg
	return Leg.CATWALK


## The camera's pose `time_s` into the loop (any time: the loop repeats).
func pose(time_s: float) -> Transform3D:
	var t: float = fposmod(time_s, _period)
	var i: int = _key_before(t)
	var t0: float = _time(i)
	var t1: float = _time(i + 1)
	var tm: float = _time(i - 1)
	var tn: float = _time(i + 2)
	var p0: Vector3 = _places[_wrap(i)]
	var p1: Vector3 = _places[_wrap(i + 1)]
	var pm: Vector3 = _places[_wrap(i - 1)]
	var pn: Vector3 = _places[_wrap(i + 2)]
	var a0: Vector2 = _angles[_wrap(i)]
	var a1: Vector2 = _near(_angles[_wrap(i + 1)], a0)
	var am: Vector2 = _near(_angles[_wrap(i - 1)], a0)
	var an: Vector2 = _near(_angles[_wrap(i + 2)], a1)
	var u: float = (t - t0) / (t1 - t0)
	var place: Vector3 = _hermite3(p0, p1, (p1 - pm) / (t1 - tm), (pn - p0) / (tn - t0), u, t1 - t0)
	var angles: Vector2 = _hermite2(a0, a1, (a1 - am) / (t1 - tm), (an - a0) / (tn - t0), u, t1 - t0)
	return Transform3D(Basis.from_euler(Vector3(angles.y, angles.x, 0.0)), place)


# The keys: the catwalk walk, the pan down, the floor walk and the pan up, from the hall and the row.
func _plan() -> void:
	_times.clear()
	_places.clear()
	_angles.clear()
	_leg_starts.clear()
	var last: float = hang[-1].z
	var fore: float = hall_z.x
	var t: float = 0.0
	_leg_starts.append(t)
	t = _walk(CATWALK, CATWALK_LOOK, fore + CATWALK_FORE_M, last + PAST_LAST_M, last, t)
	_leg_starts.append(t)
	t = _pan(DOWN_KEYS, last, t)
	_leg_starts.append(t)
	t = _walk(FLOOR, FLOOR_LOOK, last - FLOOR_FROM_LAST_M, fore + FLOOR_FORE_M, hang[0].z, t)
	_leg_starts.append(t)
	_period = _pan(UP_KEYS, fore, t)
	for k: int in range(1, _angles.size()):
		_angles[k] = _near(_angles[k], _angles[k - 1])


# A walk along `lane` from `z0` to `z1`, starting at `t`: keys every `WALK_KEY_S` on a ramp up to the walking speed and down to
# rest, each looking along the hall and in toward the row by `look`, or further where the fighter at `watched_z`, the last it
# passes, would leave the frame. The time its last key is set.
func _walk(lane: Vector2, look: Vector2, z0: float, z1: float, watched_z: float, t: float) -> float:
	var ahead: float = signf(z1 - z0)
	var duration: float = absf(z1 - z0) / WALK_SPEED + WALK_RAMP_S
	var steps: int = maxi(roundi(duration / WALK_KEY_S), 1)
	for k: int in steps + 1:
		var u: float = duration * k / steps
		var z: float = z0 + ahead * _travelled(u, duration)
		var inward: float = maxf(deg_to_rad(look.x), atan2(absf(lane.x), ahead * (watched_z - z)) - deg_to_rad(WATCHED_OFF_DEG))
		var toward := Vector2(-signf(lane.x) * sin(inward), ahead * cos(inward))  # x and z
		_add(t + u, Vector3(lane.x, lane.y, z), Vector2(atan2(-toward.x, -toward.y), deg_to_rad(look.y)))
	return t + duration


# How far a walk of `duration` s has gone after `u` s: up to speed over `WALK_RAMP_S`, steady, then down to rest.
static func _travelled(u: float, duration: float) -> float:
	var length: float = (duration - WALK_RAMP_S) * WALK_SPEED
	if u < WALK_RAMP_S:
		return WALK_SPEED * u * u / (2.0 * WALK_RAMP_S)
	if u > duration - WALK_RAMP_S:
		return length - WALK_SPEED * pow(duration - u, 2.0) / (2.0 * WALK_RAMP_S)
	return WALK_SPEED * (u - 0.5 * WALK_RAMP_S)


# A pan's keys after `t`, their z from `from_z`; the time the next leg starts.
func _pan(keys: Array[Array], from_z: float, t: float) -> float:
	for key: Array in keys:
		t += PAN_KEY_S
		_add(t, Vector3(float(key[0]), float(key[1]), from_z + float(key[2])), Vector2(deg_to_rad(float(key[3])), deg_to_rad(float(key[4]))))
	return t + PAN_KEY_S


func _add(t: float, place: Vector3, angles: Vector2) -> void:
	_times.append(t)
	_places.append(place)
	_angles.append(angles)


# `angles` with its heading moved by whole turns to lie within half a turn of `near`'s.
static func _near(angles: Vector2, near: Vector2) -> Vector2:
	return Vector2(near.x + wrapf(angles.x - near.x, -PI, PI), angles.y)


func _key_before(t: float) -> int:
	var i: int = _times.bsearch(t, false) - 1
	return clampi(i, 0, _times.size() - 1)


func _wrap(i: int) -> int:
	return posmod(i, _times.size())


# Key `i`'s time, counting whole loops for keys before the first or after the last.
func _time(i: int) -> float:
	return _times[_wrap(i)] + _period * floorf(float(i) / _times.size())


static func _hermite3(p0: Vector3, p1: Vector3, m0: Vector3, m1: Vector3, u: float, span: float) -> Vector3:
	var u2: float = u * u
	var u3: float = u2 * u
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * span * m0 + (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * span * m1


static func _hermite2(p0: Vector2, p1: Vector2, m0: Vector2, m1: Vector2, u: float, span: float) -> Vector2:
	var u2: float = u * u
	var u3: float = u2 * u
	return (2.0 * u3 - 3.0 * u2 + 1.0) * p0 + (u3 - 2.0 * u2 + u) * span * m0 + (-2.0 * u3 + 3.0 * u2) * p1 + (u3 - u2) * span * m1
