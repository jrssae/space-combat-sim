class_name JumpShare
extends RefCounted
## One jump point's part of warships that leave together: the ship that opens it and those that go through with it, each on a lane of its own
## across the mouth. `JumpParty` shares the ships out; this says who has room and time, and flies them in.
##
## - **Lanes** lie in the point's frame, as near to where each ship is as the mouth has room (`FleetLanes.lane_for`). With none left beside the
##   others a ship goes in behind one that is ahead of it already, but never behind the opener, which is the last through.
## - **Time.** Every ship has to be across the mouth `CapitalWithdraw.PASSAGE_S` before the opener's drive gives out (`JumpRun`), and the
##   opener opens only once all can be. It waits `GateJump.FOLLOW_WINDOW_S` for them at most, less if it runs for its life (`set_waits`).
## - **The way in.** They start at once and gather speed while the opener waits, and go in from the moment the funnel lets them. A ship turns its bow to the side it
##   has to go to, the less the nearer it is to its lane, so that no stern swings into a neighbor.

## Time to spare at the end of the point, s.
const SPARE_S: float = 2.0
## How far off the axis a ship turns its bow to get to its lane, degrees, and the share of its thrust the way in is planned with.
const TILT_DEG: float = 30.0
const THRUST_SHARE: float = 0.8
## A velocity to the side is met in about this long, s, and the helm meets a velocity error in this long (`capital_helm.rs`). `NEAR_SHARE`: of
## the side thrust its bow gives it, what a ship has on average as it nears its lane.
const SETTLE_S: float = 1.5
const REST_M: float = 30.0
const HELM_S: float = 4.0
const NEAR_SHARE: float = 0.4
## A funnel is looked at in this many rings of so many places (`meet`).
const RINGS: int = 5
const RIM: int = 12
## Between two small craft on their lanes, m, and about how fast ships one behind another cross the mouth, m/s.
const CRAFT_GAP_M: float = 20.0
const ROW_MPS: float = 100.0
## How far before the mouth the small craft wait for it to open, m.
const GATHER_M: float = 700.0

var lead: CapitalShip = null
var fit: VortexFit = null
## The point, once it is open, and how long its opener's drive holds it, s.
var point: JumpVortex = null
var hold_s: float = 0.0
## How far before its mouth its opener starts, m.
var way_m: float = 0.0
## Since when its opener could open it, but waits for the others; -1: not yet.
var waits_since_s: float = -1.0
## How much longer than else it waits for them, s.
var more_s: float = 0.0
## The others and their lanes, and how much later than the first those behind another cross, s; one in the funnel is out of the list.
var lanes: Dictionary[CapitalShip, Vector2] = {}
var after_s: Dictionary[CapitalShip, float] = {}

## Those that went in: their lane, and how much later than the first they were to cross, s (z).
var through: Dictionary[CapitalShip, Vector3] = {}

var _opens_from_s: float = 0.0
var _patience_s: float = GateJump.FOLLOW_WINDOW_S
var _placed := PackedVector2Array()  # every lane given so far
var _halves := PackedVector2Array()
var _craft: Dictionary[Combatant, Vector2] = {}  # small craft that go in too, and their lanes
var _leaves: Array[CarrierLeave] = []  # whose fighters follow through this point


func _init(p_lead: CapitalShip) -> void:
	lead = p_lead
	fit = VortexFit.for_ship(lead.widest_m(), lead.length_m())
	hold_s = JumpRun.hold_most_s(lead)
	way_m = JumpRun.mouth_m(lead)
	_take_lane(Vector2.ZERO, _half_of(lead))


## Where the point is, or would be if it were opened now.
func frame() -> Transform3D:
	if is_open():
		return point.true_frame()
	return Transform3D(Basis.looking_at(lead.global_basis.z, lead.global_basis.y), lead.global_transform * (lead.jump_anchor["position"] as Vector3))


func is_open() -> bool:
	return is_instance_valid(point) and point.is_active()


## The point was opened now.
func opened(p_point: JumpVortex) -> void:
	point = p_point
	point.limit_s = hold_s
	point.fleet_until_s = SimClock.now() + ends_in_s()


## How long from now its opener's drive gives out, were it opened now if it is not open yet, s.
func ends_in_s() -> float:
	return point.left_s() if point != null else VortexTiming.point_forming_s() + hold_s


## How long from now a ship may take to the mouth and still be through in time, s.
func latest_s() -> float:
	return ends_in_s() - CapitalWithdraw.PASSAGE_S - SPARE_S


## Its opener opens it no sooner than `from_s`, sim time, and then waits `patience_s` for the others at most.
func set_waits(from_s: float, patience_s: float) -> void:
	_opens_from_s = from_s
	_patience_s = patience_s


## How much longer the opener would wait for the others, s.
func waits_s() -> float:
	if point != null:
		return 0.0
	var now_s: float = SimClock.now()
	return maxf(_opens_from_s - now_s, 0.0) + (_patience_s + more_s if waits_since_s < 0.0 else maxf(waits_since_s + _patience_s + more_s - now_s, 0.0))


## Takes `ship` along; false when the mouth has no room for it, or it would not be there in time.
func take(ship: CapitalShip, rest: Vector3) -> bool:
	var at: Vector3 = _in_frame(ship)
	if at.z > -ship.half_extents().z:
		return false
	var side := Vector2(at.x, at.y)
	var later_s: float = 0.0
	var lane: Vector2 = FleetLanes.lane_for(side, _half_of(ship), _placed, _halves, fit.mouth_radius_m, true)
	if lane == Vector2.INF:
		var beside: Array[PackedVector2Array] = [PackedVector2Array([Vector2.ZERO]), PackedVector2Array([_half_of(lead)])]
		for other: CapitalShip in lanes:
			var apart_m: float = other.half_extents().z + ship.half_extents().z + FleetLanes.GAP_M
			if _in_frame(other).z - at.z < apart_m:
				beside[0].append(lanes[other])
				beside[1].append(_half_of(other))
			else:
				later_s = maxf(later_s, after_s[other] + apart_m / ROW_MPS)
		if later_s <= 0.0:
			return false
		lane = FleetLanes.lane_for(side, _half_of(ship), beside[0], beside[1], fit.mouth_radius_m, true)
	if lane == Vector2.INF or eta_s(ship, lane, rest) + later_s > latest_s() + waits_s():
		return false
	lanes[ship] = lane
	after_s[ship] = later_s
	_take_lane(lane, _half_of(ship))
	return true


## Whether `ship` goes in beside the opener and has room there already.
func goes_beside(ship: CapitalShip) -> bool:
	if not lanes.has(ship):
		return false
	var at: Vector3 = _in_frame(ship)
	var need: Vector2 = _half_of(ship) + _half_of(lead) + Vector2.ONE * FleetLanes.LEAST_GAP_M
	return at.z < -ship.half_extents().z and (absf(at.x) >= need.x or absf(at.y) >= need.y)


## What it has given out so far, and back to that (a sharing out that is tried).
func given() -> Array:
	return [lanes.duplicate(), after_s.duplicate(), _placed.duplicate(), _halves.duplicate()]


func give_back(to: Array) -> void:
	lanes.assign(to[0])
	after_s.assign(to[1])
	_placed = (to[2] as PackedVector2Array).duplicate()
	_halves = (to[3] as PackedVector2Array).duplicate()


## A small craft's lane into the point, or `Vector2.INF` with no room or time for it. The point waits and is held for it until `is_done`.
func take_craft(c: Combatant, rest: Vector3) -> Vector2:
	if _craft.has(c):
		if craft_s(c, _craft[c], rest) <= latest_s() + waits_s():
			return _craft[c]
		_craft.erase(c)
		return Vector2.INF
	var at: Vector3 = frame().affine_inverse() * c.ship.global_position
	var r: float = c.damageable.bounding_radius
	var lane: Vector2 = FleetLanes.lane_for(Vector2(at.x, at.y), Vector2(r, r), _placed, _halves, fit.mouth_radius_m, true, CRAFT_GAP_M)
	if lane == Vector2.INF or craft_s(c, lane, rest) > latest_s() + waits_s():
		return Vector2.INF
	_take_lane(lane, Vector2(r, r))
	_craft[c] = lane
	return lane


## About how long a small craft needs to the mouth on `lane`, s.
func craft_s(c: Combatant, lane: Vector2, rest: Vector3) -> float:
	var to: Vector3 = frame() * Vector3(lane.x, lane.y, 0.0)
	return CarrierLeave.turn_s(c.ship, to) + CarrierLeave.fly_s(c.ship, to, rest)


## Its craft wait for the point to open in front of where the mouth will be, on their lanes.
func gather(c: Combatant) -> void:
	var at: Vector3 = frame() * Vector3(_craft[c].x, _craft[c].y, -GATHER_M)
	CarrierWings.tell_place(c, lead, lead.global_transform.affine_inverse() * at,
			PackedInt64Array(_craft.keys().map(func(other: Combatant) -> int: return other.targetable.get_instance_id())))


## Whether everybody can still be through in time were it opened now.
func is_ready(rest: Vector3) -> bool:
	_drop_lost_craft()
	return slow(rest).is_empty() and not _craft.keys().any(func(c: Combatant) -> bool: return craft_s(c, _craft[c], rest) > latest_s())


## Those of the ships that cannot.
func slow(rest: Vector3) -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for ship: CapitalShip in lanes:
		if eta_s(ship, lanes[ship], rest) + after_s[ship] > latest_s():
			out.append(ship)
	return out


## `c` is through, or stays after all.
func is_done(c: Combatant) -> void:
	_craft.erase(c)


## The fighters of `leave` come through this point too: it is held for them as well.
func waits_for(leave: CarrierLeave) -> void:
	if leave != null and not _leaves.has(leave):
		_leaves.append(leave)


## About how long `ship` needs to cross the mouth on `lane`, its bow on the axis again by then, s.
func eta_s(ship: CapitalShip, lane: Vector2, rest: Vector3) -> float:
	var v: Vector3 = frame().basis.inverse() * (ship.linear_velocity - rest)
	var able: ShipCapability = ShipCapability.from_spec(ship.flight_spec, ship.layout)
	var angle: float = maxf((-ship.global_basis.z).angle_to(frame().basis.z) - deg_to_rad(TILT_DEG), 0.0)
	var turn_s: float = angle / maxf(0.5 * able.rate_max_rad.x, 1e-3)
	return turn_s + maxf(JumpRun.cross_s(-_in_frame(ship).z, v.z, THRUST_SHARE * able.a_main), _to_lane_s(ship, lane, v, able))


# How long until it is on its lane, s.
func _to_lane_s(ship: CapitalShip, lane: Vector2, v: Vector3, able: ShipCapability) -> float:
	var at: Vector3 = _in_frame(ship)
	var off: Vector2 = lane - Vector2(at.x, at.y)
	return aside_s(off.length(), Vector2(v.x, v.y).dot(off.normalized()), _aside(able, true), _aside(able, false), _sweep_m(ship))


## How long a ship takes to come to rest `off_m` to the side, moving there at `mps`, s: with `far` m/s2 until it is `near_m` from it, then
## with `near`.
static func aside_s(off_m: float, mps: float, far: float, near: float, near_m: float) -> float:
	if off_m <= near_m:
		return 2.0 * sqrt(off_m / near)
	var last: float = sqrt(2.0 * near * near_m)
	var most: float = maxf(sqrt(far * (off_m - near_m) + 0.5 * (mps * mps + last * last)), last)
	return maxf(most - mps, 0.0) / far + (most - last) / far + last / near


## How fast it may still move to the side `off_m` from its lane, m/s.
static func aside_mps(off_m: float, far: float, near: float, near_m: float) -> float:
	return sqrt(2.0 * near * minf(off_m, near_m) + 2.0 * far * maxf(off_m - near_m, 0.0))


## `ship` crossed the mouth: the funnel carries it, its bow along the axis.
func went_in(ship: CapitalShip, rest: Vector3) -> void:
	through[ship] = Vector3(lanes[ship].x, lanes[ship].y, after_s[ship])
	lanes.erase(ship)
	ship.set_course(frame().basis.z, rest + frame().basis.z * fit.depth_m, true)


## Flies the others that are `ready` toward their lanes: into the mouth as soon as it lets them in and they are there.
func fly(ready: Dictionary, rest: Vector3) -> void:
	var open_s: float = JumpRun.PASSABLE_S + SPARE_S + waits_s() - (point.age_s if is_open() else 0.0)
	var in_front_s: float = open_s
	var last_s: float = maxf(latest_s() + waits_s(), open_s)
	for ship: CapitalShip in lanes:
		var v: Vector3 = frame().basis.inverse() * (ship.linear_velocity - rest)
		var able: ShipCapability = ShipCapability.from_spec(ship.flight_spec, ship.layout)
		# Not on its lane yet by the end it goes in all the same: planned any later it would hold back its engines until it is too late.
		var cross_s: float = minf(maxf(open_s, _to_lane_s(ship, lanes[ship], v, able)), last_s)
		if after_s[ship] > 0.0:
			cross_s = clampf(in_front_s + after_s[ship], cross_s, last_s)
		else:
			in_front_s = maxf(in_front_s, cross_s)
		if ready.has(ship):
			_steer(ship, able, v, maxf(cross_s, 1.0), open_s, rest)


## The opener still turns onto its way: those of the others that are `ready` and that its bow or stern could reach lie still meanwhile.
func keep_clear(ready: Dictionary, rest: Vector3) -> void:
	for ship: CapitalShip in lanes:
		var reach_m: float = 0.5 * (ship.length_m() + lead.length_m()) + FleetLanes.GAP_M
		if ready.has(ship) and ship.global_position.distance_to(lead.global_position) < reach_m:
			ship.set_course(-ship.global_basis.z, rest)


# `v`: its velocity in the point's frame; it is to cross in `cross_s`, its bow not at the mouth before the funnel is open in `open_s`: that
# takes it by its bow, and lets one that came too early fly past.
func _steer(ship: CapitalShip, able: ShipCapability, v: Vector3, cross_s: float, open_s: float, rest: Vector3) -> void:
	var into: Transform3D = frame()
	var at: Vector3 = _in_frame(ship)
	var off: Vector2 = lanes[ship] - Vector2(at.x, at.y)
	var near_m: float = _sweep_m(ship)
	var brakes: float = _aside(able, off.length() > near_m)
	var wanted: Vector2 = off.normalized() * aside_mps(off.length(), _aside(able, true), _aside(able, false), near_m)
	var aside: Vector2 = (wanted - Vector2(v.x, v.y)) / SETTLE_S
	if off.length() > REST_M and Vector2(v.x, v.y).dot(off.normalized()) > 0.9 * wanted.length():
		aside -= off.normalized() * brakes  # it is on its way to rest already
	aside = aside.limit_length(_aside(able, true) / THRUST_SHARE)
	var push: float = 2.0 * (-at.z - v.z * cross_s) / (cross_s * cross_s)
	if open_s > 0.0:
		push = minf(push, 2.0 * (-at.z - ship.half_extents().z - v.z * open_s) / (open_s * open_s))
	var along: float = clampf(push, 0.0, able.a_main)  # none turns about to brake
	var side_m: float = minf(able.a_rcs.x, able.a_rcs.y)
	var most: float = minf(sin(deg_to_rad(TILT_DEG)), 0.8 * (off.length() + FleetLanes.LEAST_GAP_M) / ship.half_extents().z)
	var tilt: float = asin(clampf((aside.length() - side_m) / able.a_main, 0.0, most))
	var way: Vector2 = aside.normalized() * sin(tilt)
	ship.set_course(into.basis * Vector3(way.x, way.y, cos(tilt)), rest + into.basis * (v + Vector3(aside.x, aside.y, along) * HELM_S), is_open())


## Whether `ship` cannot be in time any more, whatever it does.
func is_late(ship: CapitalShip, rest: Vector3) -> bool:
	var into: Transform3D = frame()
	var able: ShipCapability = ShipCapability.from_spec(ship.flight_spec, ship.layout)
	return JumpRun.cross_s(-_in_frame(ship).z, maxf((ship.linear_velocity - rest).dot(into.basis.z), 0.0), able.a_main) > latest_s() + SPARE_S


## The point is held for those still on their way in, to the end of its opener's drive; behind the last of them it closes.
func hold() -> void:
	if not is_open():
		return
	_drop_lost_craft()
	_leaves = _leaves.filter(func(leave: CarrierLeave) -> bool: return not leave.pending().is_empty() or is_instance_valid(leave.carrier) and lanes.has(leave.carrier))
	if not lanes.is_empty() or not _craft.is_empty() or not _leaves.is_empty() or point.passing > 0:
		point.fleet_until_s = SimClock.now() + ends_in_s()
	else:
		point.fleet_until_s = minf(point.fleet_until_s, SimClock.now() + VortexTiming.POINT_AFTER_S)


# Nobody waits for a small craft that is destroyed or back in its pool.
func _drop_lost_craft() -> void:
	for c: Combatant in _craft.keys():
		if c.damageable.hull.destroyed or not c.ship.is_visible_in_tree():
			_craft.erase(c)


## Whether this share's point, with its opener's bow along `bow` (World), and `other`'s would be in each other's way: a funnel in the other
## funnel, or in the way into it.
static func meet(ship: CapitalBody, bow: Vector3, other: JumpShare) -> bool:
	var fit: VortexFit = VortexFit.for_ship(ship.widest_m(), ship.length_m())
	var way_m: float = JumpRun.mouth_m(ship)
	var up: Vector3 = ship.global_basis.y if absf(bow.dot(ship.global_basis.y.normalized())) < 0.9 else ship.global_basis.z
	var mine := Transform3D(Basis.looking_at(-bow, up), ship.global_position + bow * way_m)
	var theirs: Transform3D = other.frame()
	var reach_m: float = fit.mouth_radius_m + other.fit.mouth_radius_m + maxf(fit.depth_m, way_m) + maxf(other.fit.depth_m, other.way_m) + FleetLanes.APART_M
	if mine.origin.distance_to(theirs.origin) > reach_m:
		return false
	return _reaches(fit, mine, other.fit, theirs, other.way_m) or _reaches(other.fit, theirs, fit, mine, way_m)


# Whether the funnel `a` (its frame `at`) reaches into the funnel `b` (`into`) or the way of `way_m` before its mouth.
static func _reaches(a: VortexFit, at: Transform3D, b: VortexFit, into: Transform3D, way_m: float) -> bool:
	var across: Transform3D = into.affine_inverse() * at
	for i: int in RINGS + 1:
		var z: float = float(i) / RINGS
		var r: float = VortexTransit.radius_share_at(z) * a.mouth_radius_m
		for k: int in RIM:
			var p: Vector3 = across * Vector3(cos(TAU * k / RIM) * r, sin(TAU * k / RIM) * r, z * a.depth_m)
			if VortexHazard.inside(b, p, FleetLanes.APART_M) or p.z < 0.0 and p.z > -way_m and Vector2(p.x, p.y).length() < b.mouth_radius_m + FleetLanes.APART_M:
				return true
	return false


# What moves a ship to its side, m/s2: its thrusters, and its mains with its bow turned that way, all of it `far` from its lane.
static func _aside(able: ShipCapability, far: bool) -> float:
	var mains: float = able.a_main * sin(deg_to_rad(TILT_DEG)) * (1.0 if far else NEAR_SHARE)
	return maxf(THRUST_SHARE * (minf(able.a_rcs.x, able.a_rcs.y) + mains), 1e-3)


# How far its bow and stern swing out with its bow turned, m.
static func _sweep_m(ship: CapitalShip) -> float:
	return ship.half_extents().z * sin(deg_to_rad(TILT_DEG))


func _in_frame(ship: CapitalShip) -> Vector3:
	return frame().affine_inverse() * ship.global_position


static func _half_of(ship: CapitalShip) -> Vector2:
	return Vector2(ship.half_extents().x, ship.half_extents().y)


func _take_lane(lane: Vector2, half: Vector2) -> void:
	_placed.append(lane)
	_halves.append(half)
