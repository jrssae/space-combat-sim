class_name HangarCamera
extends RefCounted
## The front end's camera in the reference station's Cobra hall (Q182, Q183): one slow loop with no cut. It walks the catwalk at
## eye height from the hall's fore end until past the last fighter, looking aft down the row at the racked Starfuries' noses;
## turns to that fighter's back and descends beside it, turning to the engines of the fighter fore of it; passes under the last
## fighter's belly looking down, then crosses under the gap between the two looking up at those engines, to the floor; walks
## the floor back to the fore end, looking fore past the fighters' tails; and climbs across in front of the first fighter's nose,
## keeping it in view, to where the catwalk walk began.
##
## The path is a list of key poses (time, place, heading and pitch) joined by a closed cubic: speed and turn rate never jump,
## at the loop's seam either. The racks stay on the frame's right, clear of the menu column on the left. The pans' keys come
## from a search over heading and pitch along their paths: the racks out of the column, the turn rate capped, the watched
## fighter as near the frame's right third as that allows; under the last fighter's belly only a look down keeps the racks out.
## Pure, so the path is tested without the hall.
##
## The frame is `HangarBackdrop`'s: x across the hall, y up from the doors' plane, z along it with the fighters' noses toward -z.

enum Leg { CATWALK, PAN_DOWN, FLOOR, PAN_UP }

const LEG_NAMES: Array[String] = ["catwalk", "pan down", "floor", "pan up"]
## The catwalk along the +x wall (its deck 6 m above the doors' plane) and the floor's lane on the -x side, about 4 m in from
## the canisters and consoles by the wall: where the camera walks, at a walker's eye height.
const CATWALK := Vector2(14.3, 7.6)
const FLOOR := Vector2(-10.6, 2.0)
## Where each walk looks: ahead along the hall by `LOOK_AHEAD_M`, toward these x and heights (so the row runs from the frame's
## right edge toward its middle, never into the menu's column on the left).
const LOOK_AHEAD_M: float = 30.0
const CATWALK_LOOK := Vector2(6.0, 7.0)
const FLOOR_LOOK := Vector2(-13.0, 4.5)
## Walking speed, how long each walk takes to reach it and to stop, and how often a walk sets a key.
const WALK_SPEED: float = 1.3
const WALK_RAMP_S: float = 8.0
const WALK_KEY_S: float = 4.0
## Where the walks begin and end: the catwalk walk from this far in from the hall's fore end to this far past the last
## fighter's hang point; the floor walk to this far in from the fore end.
const CATWALK_FORE_M: float = 6.5
const PAST_LAST_M: float = 4.0
const FLOOR_FORE_M: float = 8.5
## The Starfury's reach fore and aft of its hang point (`starfury_aurora`'s bounds): the gap between the last two fighters is
## where the pan down crosses under the row.
const FURY_NOSE_M: float = 4.41
const FURY_TAIL_M: float = 5.42
## The pans' key poses after the leg's start: seconds after the previous key, x, y, z from a reference (the last fighter's hang
## point, the gap before it, or the hall's fore end), heading (deg, 0 looks fore, 90 toward -x) and pitch (deg, up positive).
## The pan down holds the catwalk's height past the last fighter's tail, turns to its back, descends beside it turning to the
## engines of the fighter fore of it, looks down under its belly, and crosses under the gap looking up at those engines; the
## pan up turns through +x onto the first fighter's nose and keeps it right of the middle across the hall to the catwalk.
const DOWN_KEYS: Array[Array] = [
	[3.0, 14.2, 7.58, &"last", 4.27, 146.0, -2.0],
	[3.0, 13.96, 7.51, &"last", 4.86, 128.0, -2.0],
	[3.0, 13.62, 7.37, &"last", 5.39, 111.5, -2.0],
	[3.0, 13.2, 7.14, &"last", 5.6, 108.5, -2.0],
	[3.0, 12.64, 6.81, &"last", 5.61, 108.5, -2.0],
	[3.0, 12.13, 6.37, &"last", 5.53, 102.5, 2.0],
	[3.0, 11.83, 5.78, &"last", 5.44, 84.5, 2.0],
	[3.0, 11.71, 5.0, &"last", 5.29, 71.0, 4.0],
	[3.0, 11.6, 4.2, &"last", 5.1, 74.0, 8.0],
	[3.0, 11.43, 3.4, &"last", 5.02, 74.0, 2.0],
	[1.5, 11.35, 3.0, &"last", 4.95, 77.0, -4.0],
	[1.5, 11.26, 2.63, &"last", 4.75, 81.5, -10.0],
	[1.5, 11.17, 2.3, &"last", 4.33, 89.0, -12.0],
	[1.5, 11.11, 2.01, &"last", 3.63, 89.0, -18.0],
	[1.5, 11.03, 1.79, &"last", 2.67, 87.5, -24.0],
	[1.5, 10.9, 1.62, &"last", 1.5, 86.0, -30.0],
	[1.5, 10.71, 1.56, &"last", -0.04, 77.0, -32.0],
	[1.5, 10.45, 1.58, &"last", -1.86, 68.0, -32.0],
	[1.5, 10.05, 1.6, &"gap", 4.33, 59.0, -32.0],
	[1.5, 9.52, 1.62, &"gap", 2.69, 54.5, -30.0],
	[1.5, 8.85, 1.64, &"gap", 1.31, 56.0, -28.0],
	[1.5, 8.02, 1.67, &"gap", 0.51, 57.5, -24.0],
	[1.5, 7.02, 1.71, &"gap", 0.2, 57.5, -18.0],
	[1.5, 6.0, 1.75, &"gap", 0.07, 56.0, -12.0],
	[1.5, 5.0, 1.79, &"gap", -0.03, 54.5, -6.0],
	[1.5, 4.0, 1.83, &"gap", -0.05, 51.5, 0.0],
	[1.5, 2.99, 1.87, &"gap", -0.04, 50.0, 6.0],
	[1.5, 2.0, 1.9, &"gap", -0.03, 48.5, 12.0],
	[1.5, 1.02, 1.93, &"gap", -0.04, 47.0, 18.0],
	[3.0, -0.94, 1.97, &"gap", -0.03, 41.0, 30.0],
	[3.0, -2.8, 2.0, &"gap", -0.03, 33.5, 42.0],
	[3.0, -4.59, 2.01, &"gap", -0.01, 21.5, 50.0],
	[3.0, -6.25, 2.0, &"gap", -0.02, 0.5, 46.0],
	[3.0, -7.73, 2.0, &"gap", -0.11, -17.5, 38.0],
	[3.0, -9.02, 2.0, &"gap", -0.29, -19.0, 28.0],
	[3.0, -9.87, 2.0, &"gap", -0.65, -22.0, 16.0],
	[3.0, -10.39, 2.0, &"gap", -1.23, -16.0, 4.0],
]
## Seconds from the pan down's last key to the floor walk, and where on z (from the gap) that walk starts.
const DOWN_TO_FLOOR_S: float = 3.5
const FLOOR_FROM_GAP_M: float = -1.6
const UP_KEYS: Array[Array] = [
	[3.0, -10.61, 2.02, &"fore", 8.18, -13.5, 4.0],
	[3.0, -10.55, 2.09, &"fore", 7.44, -31.5, 4.0],
	[3.0, -10.26, 2.21, &"fore", 6.57, -49.5, 4.0],
	[3.0, -9.6, 2.4, &"fore", 5.9, -67.5, 4.0],
	[3.0, -8.38, 2.68, &"fore", 5.5, -85.5, 4.0],
	[3.0, -6.66, 3.05, &"fore", 5.23, -103.5, 4.0],
	[3.0, -4.68, 3.46, &"fore", 5.05, -120.0, 6.0],
	[3.0, -2.53, 3.89, &"fore", 4.93, -138.0, 6.0],
	[3.0, -0.06, 4.38, &"fore", 4.91, -156.0, 6.0],
	[3.0, 2.46, 4.87, &"fore", 4.95, -166.5, 6.0],
	[3.0, 4.72, 5.36, &"fore", 5.03, -175.5, 2.0],
	[3.0, 6.84, 5.88, &"fore", 5.14, -184.5, 0.0],
	[3.0, 8.8, 6.38, &"fore", 5.3, -190.5, -2.0],
	[3.0, 10.5, 6.8, &"fore", 5.5, -196.5, -4.0],
	[3.0, 12.08, 7.15, &"fore", 5.83, -201.0, -4.0],
	[3.0, 13.46, 7.43, &"fore", 6.22, -202.5, -6.0],
]
## Seconds from the pan up's last key back to the catwalk walk's start.
const UP_TO_CATWALK_S: float = 4.0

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
	var last: Vector3 = hang[-1]
	var refs: Dictionary = {
		&"last": last.z,
		&"gap": 0.5 * (hang[-2].z + FURY_TAIL_M + last.z - FURY_NOSE_M),
		&"fore": hall_z.x,
	}
	var t: float = 0.0
	_leg_starts.append(t)
	t = _walk(CATWALK, CATWALK_LOOK, hall_z.x + CATWALK_FORE_M, last.z + PAST_LAST_M, t)
	_leg_starts.append(t)
	t = _keys(DOWN_KEYS, refs, t) + DOWN_TO_FLOOR_S
	_leg_starts.append(t)
	t = _walk(FLOOR, FLOOR_LOOK, float(refs[&"gap"]) + FLOOR_FROM_GAP_M, hall_z.x + FLOOR_FORE_M, t)
	_leg_starts.append(t)
	_period = _keys(UP_KEYS, refs, t) + UP_TO_CATWALK_S
	for k: int in range(1, _angles.size()):
		_angles[k] = _near(_angles[k], _angles[k - 1])


# A walk along `lane` from `z0` to `z1`, starting at `t`: keys every `WALK_KEY_S` on a ramp up to the walking speed and down to
# rest, each looking `LOOK_AHEAD_M` along the hall toward `look`. The time its last key is set.
func _walk(lane: Vector2, look: Vector2, z0: float, z1: float, t: float) -> float:
	var length: float = absf(z1 - z0)
	var duration: float = length / WALK_SPEED + WALK_RAMP_S
	var steps: int = maxi(roundi(duration / WALK_KEY_S), 1)
	var ahead: float = signf(z1 - z0) * LOOK_AHEAD_M
	for k: int in steps + 1:
		var u: float = duration * k / steps
		var z: float = z0 + signf(z1 - z0) * _travelled(u, duration)
		var place := Vector3(lane.x, lane.y, z)
		_add(t + u, place, _heading(place, Vector3(look.x, look.y, z + ahead)))
	return t + duration


# How far a walk of `duration` s has gone after `u` s: up to speed over `WALK_RAMP_S`, steady, then down to rest.
static func _travelled(u: float, duration: float) -> float:
	var length: float = (duration - WALK_RAMP_S) * WALK_SPEED
	if u < WALK_RAMP_S:
		return WALK_SPEED * u * u / (2.0 * WALK_RAMP_S)
	if u > duration - WALK_RAMP_S:
		return length - WALK_SPEED * pow(duration - u, 2.0) / (2.0 * WALK_RAMP_S)
	return WALK_SPEED * (u - 0.5 * WALK_RAMP_S)


# A pan's keys after `t`, their z from `refs`; the time its last key is set.
func _keys(keys: Array[Array], refs: Dictionary, t: float) -> float:
	for key: Array in keys:
		t += float(key[0])
		var place := Vector3(float(key[1]), float(key[2]), float(refs[key[3]]) + float(key[4]))
		_add(t, place, Vector2(deg_to_rad(float(key[5])), deg_to_rad(float(key[6]))))
	return t


func _add(t: float, place: Vector3, angles: Vector2) -> void:
	_times.append(t)
	_places.append(place)
	_angles.append(angles)


# Heading and pitch looking from `from` at `to`.
static func _heading(from: Vector3, to: Vector3) -> Vector2:
	var d: Vector3 = (to - from).normalized()
	return Vector2(atan2(-d.x, -d.z), asin(d.y))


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
