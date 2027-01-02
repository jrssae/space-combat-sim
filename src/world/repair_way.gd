class_name RepairWay
extends RefCounted
## The way of the player's capital ship to her repair berth, clear of the station and of other big ships: a place to fly to first when the
## straight line is not free, and the quickest safe way to shed a speed she cannot stop from in time. Positions are the World's; speeds are
## against the station.
##
## Her hull counts as a row of balls along her keel, or as one ball when she is as wide as she is long.

## Room she keeps, m, and the share of it a line has to have to be taken up.
const ROOM_M: float = 100.0
const TAKEN_UP: float = 1.5
## Ships farther off than this do not count, m.
const FAR_M: float = 9000.0
const MOST_BALLS: int = 7
## How far aside it looks for a place with a free line to the berth, m, and in how many directions.
const ASIDE_M: Array[float] = [300.0, 600.0, 900.0, 1300.0, 1800.0, 2600.0, 4000.0]
const BEARINGS: int = 8
## A trial flight's step and length, s; the helm meets a velocity in about so long, s (`capital_helm.rs`).
const STEP_S: float = 2.0
const TRIAL_S: float = 100.0
const HORIZON_S: float = 4.0
const TURN_SHARE: float = 0.7
## In a trial she has settled once her velocity is this near the wanted one, m/s.
const SETTLED_MPS: float = 8.0
## How fast she dodges at most, m/s.
const DODGE_MPS: float = 80.0

var able: ShipCapability = null
## She brakes with her bow forward; any other turns about.
var has_retros: bool = true

var _ship: CapitalShip = null
var _station: Station = null
var _balls: PackedFloat64Array = PackedFloat64Array()  # where along the keel, m
var _ball_m: float = 0.0
var _others: Array[Dictionary] = []  # {at: into her frame, half, velocity}
var _via: Variant = null  # the station's frame
var _tried: int = -1  # the trial flown now


static func of(ship: CapitalShip, station: Station) -> RepairWay:
	var out := RepairWay.new()
	out._ship = ship
	out._station = station
	var half: Vector3 = ship.half_extents()
	var girth: float = Vector2(half.x, half.y).length()
	out._ball_m = girth if girth < half.z else half.length()
	var reach: float = maxf(half.z - girth, 0.0)
	var count: int = clampi(ceili(2.0 * reach / maxf(girth, 1.0)) + 1, 1, MOST_BALLS)
	for k: int in count:
		out._balls.append(lerpf(-reach, reach, float(k) / float(count - 1)) if count > 1 else 0.0)
	return out


## What she can do now, and who is near her.
func look(rest: Vector3) -> void:
	able = ShipCapability.from_spec(_ship.flight_spec, _ship.layout)
	has_retros = CapitalPropulsion.has_retros(_ship.flight_spec)
	_others.clear()
	var flight: CapitalFlight = CapitalFlight.of(_ship.world)
	if flight == null:
		return
	for other: CapitalShip in flight.ships():
		if other == _ship or not is_instance_valid(other) or not other.is_inside_tree() or not other.visible:
			continue
		var half: Vector3 = other.half_extents()
		if other.global_position.distance_to(_ship.global_position) < FAR_M + half.length():
			_others.append({"at": other.global_transform.affine_inverse(), "half": half, "velocity": other.linear_velocity - rest})


## The free room round her at `at` with her bow along `nose`, `after_s` from now, m; negative where she would touch.
func room(at: Vector3, nose: Vector3, after_s: float = 0.0) -> float:
	var out: float = INF
	for along: float in _balls:
		var ball: Vector3 = at + nose * along
		out = minf(out, _station.nearest_hull(ball).distance_to(ball))
		for other: Dictionary in _others:
			var half: Vector3 = other["half"]
			var local: Vector3 = (other["at"] as Transform3D) * (ball - (other["velocity"] as Vector3) * after_s)
			out = minf(out, local.distance_to(local.clamp(-half, half)))
	return out - _ball_m


## The room she has to keep from now on: less than the whole when she starts nearer than that.
func needed(at: Vector3, nose: Vector3) -> float:
	return minf(ROOM_M, 0.8 * room(at, nose)) if room(at, nose) > 0.0 else room(at, nose) - 5.0


## Whether she may turn about where she is without her ends coming near anything.
func may_turn(at: Vector3) -> bool:
	var reach: float = _ship.half_extents().length()
	if _station.nearest_hull(at).distance_to(at) < reach + ROOM_M:
		return false
	return _others.all(func(other: Dictionary) -> bool:
		var half: Vector3 = other["half"]
		var local: Vector3 = (other["at"] as Transform3D) * at
		return local.distance_to(local.clamp(-half, half)) > reach + ROOM_M)


func is_clear(from: Vector3, to: Vector3, nose: Vector3, need: float) -> bool:
	var length: float = from.distance_to(to)
	var way: Vector3 = from.direction_to(to)
	var gone: float = 0.0
	while gone < length:
		var left: float = room(from + way * gone, nose) - need
		if left < 0.0:
			return false
		gone += maxf(left, 50.0)
	return room(to, nose) >= need


## Where she flies now on her way to `berth`: the berth itself, or a place aside from which the line there is free.
func next_place(berth: Vector3) -> Vector3:
	var at: Vector3 = _ship.global_position
	var nose: Vector3 = -_ship.global_basis.z
	var need: float = needed(at, nose)
	if is_clear(at, berth, nose, need if _via == null else minf(TAKEN_UP * ROOM_M, maxf(need, 0.9 * room(at, nose)))):
		_via = null
		return berth
	if _via != null:
		var kept: Vector3 = _station.global_transform * (_via as Vector3)
		if at.distance_to(kept) > ROOM_M and is_clear(at, kept, nose, need):
			return kept
	var found: Vector3 = _aside(at, berth, nose, need)
	_via = _station.global_transform.affine_inverse() * found
	return found


func _aside(at: Vector3, berth: Vector3, nose: Vector3, need: float) -> Vector3:
	var best: Vector3 = at
	var most: float = room(at, nose)
	for aside_m: float in ASIDE_M:
		for share: float in [0.5, 0.0]:  # beside what is in the way, or from where she is
			for out: Vector3 in _round(at.direction_to(berth)):
				var place: Vector3 = at.lerp(berth, share) + out * aside_m
				if not is_clear(at, place, nose, need):
					continue
				if is_clear(place, berth, nose, minf(TAKEN_UP * ROOM_M, maxf(need, 0.0) + 0.5 * ROOM_M)):
					return place
				if room(place, nose) > most:
					most = room(place, nose)
					best = place
	return best


# The directions square to `way`, all round.
func _round(way: Vector3) -> Array[Vector3]:
	var right: Vector3 = way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
	var up: Vector3 = right.cross(way)
	var out: Array[Vector3] = []
	for k: int in BEARINGS:
		var angle: float = TAU * k / BEARINGS
		out.append(right * cos(angle) + up * sin(angle))
	return out


## Whether she keeps her room when her helm is told `heading` and `wish` now, flying at `velocity`.
func is_safe(heading: Vector3, wish: Vector3, velocity: Vector3) -> bool:
	var nose: Vector3 = -_ship.global_basis.z
	var need: float = needed(_ship.global_position, nose)
	return _try([heading, wish], velocity, nose, need).y >= need


## How she gets from `velocity` to `wish` soonest without touching anything: `[heading, velocity]` for her helm (heading zero: her bow as
## it is). With no such way, the one that leaves her the most room.
func shed(velocity: Vector3, wish: Vector3) -> Array:
	var nose: Vector3 = -_ship.global_basis.z
	var on: Vector3 = velocity.normalized()
	var ways: Array[Array] = [[Vector3.ZERO, wish], [on, wish], [-on, Vector3.ZERO], [(wish - velocity).normalized(), wish]]
	var need: float = needed(_ship.global_position, nose)
	var best: int = -1
	var least_s: float = INF
	var widest: int = 0
	var most: float = -INF
	for k: int in ways.size():
		var flown: Vector2 = _try(ways[k], velocity, nose, need, least_s / 0.85)
		if flown.y > most:
			most = flown.y
			widest = k
		# The one she flies already is kept unless another is clearly quicker.
		var takes: float = flown.x * (0.85 if k == _tried else 1.0)
		if flown.y >= need and takes < least_s:
			least_s = takes
			best = k
	if best < 0:
		for out: Vector3 in _round(on):
			for way: Array in [[Vector3.ZERO, out * DODGE_MPS], [out, out * DODGE_MPS], [(out - on).normalized(), out * DODGE_MPS]]:
				ways.append(way)
				var left: float = _try(way, velocity, nose, need).y
				if left > most + 1.0:
					most = left
					widest = ways.size() - 1
		best = widest
	_tried = best
	return ways[best]


# One way flown in thought, as the helm would, for `limit_s` at most: `(s until she has the velocity it asks for, the least room on the way)`.
func _try(way: Array, velocity: Vector3, nose: Vector3, need: float, limit_s: float = TRIAL_S) -> Vector2:
	var at: Vector3 = _ship.global_position
	var v: Vector3 = velocity
	var bow: Vector3 = nose
	var turning: float = 0.0
	var least: float = INF
	var spare: float = 0.0  # so far she may still go before the room can have run out
	var side: float = minf(able.a_rcs.x, able.a_rcs.y)
	var spin: float = minf(able.alpha_max_rad.x, able.alpha_max_rad.y)
	var fastest: float = minf(able.rate_max_rad.x, able.rate_max_rad.y)
	var t: float = 0.0
	while t < minf(limit_s, TRIAL_S):
		var change: Vector3 = (way[1] as Vector3) - v
		if change.length() < SETTLED_MPS:
			break
		var face: Vector3 = way[0] if not (way[0] as Vector3).is_zero_approx() else nose
		if not has_retros and change.dot(face) < 0.0:
			face = change.normalized()
		var angle: float = bow.angle_to(face)
		if angle > 0.01:
			turning = minf(minf(turning + spin * STEP_S, fastest), TURN_SHARE * sqrt(2.0 * spin * angle))
			var axis: Vector3 = bow.cross(face)
			bow = bow.rotated(axis.normalized() if axis.length() > 1e-3 else _ship.global_basis.y, minf(turning * STEP_S, angle)).normalized()
		var along: float = change.dot(bow)
		var aside: Vector3 = change - bow * along
		v += (bow * clampf(along / HORIZON_S, -able.a_retro, able.a_main) + (aside / HORIZON_S).limit_length(side)) * STEP_S
		at += v * STEP_S
		t += STEP_S
		spare -= v.length() * STEP_S + turning * STEP_S * absf(_balls[0])
		if spare <= 0.0:
			var here: float = room(at, bow, t)
			least = minf(least, here)
			spare = here - maxf(need, 0.0)
			if here < minf(need, 0.0) - 500.0:
				break
	return Vector2(t, minf(least, room(at, bow, t)))
