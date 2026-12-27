class_name CapitalRetreat
extends RefCounted
## When an AI captain gives a fight up, and when the ship that runs may open its own jump point. `CapitalBrains` asks both twice a
## second; the running itself is the native brain's (`capital_brain/retreat.rs`).
##
## - **Breaking off** (`step`). It would be lost, at the rate it is being hurt (`SinkingClock`), before it could turn off its
##   enemies, gather speed, open its point and be through; and its target would clearly outlast it (`losing_by` times as long) and does not run itself. Until it is hurt
##   to `hurt_share` it fights on whatever the rate says. A ship that fades never breaks off: its way out is short and has a retreat of
##   its own (`PhaseTransit`).
## - **Opening** (`refusal`). Its bow points off its enemies and is steady, no other capital lies where the point forms (it would be
##   destroyed, friend or foe) or on the way to it, no station or wreck stands in either, no asteroid field reaches into them
##   (`JumpFields`), and with the engines it has left its run takes it wholly through before its drive
##   gives out (`JumpRun`). Else it runs on, or, with nobody to run from, turns to where its point has room (`open_heading`).

## Why it does not open its point yet (`refusal`).
const CLEAR: StringName = &""
const NOT_AWAY: StringName = &"not_away"
const MOUTH_TAKEN: StringName = &"mouth_taken"
const WAY_TAKEN: StringName = &"way_taken"
const TOO_SLOW: StringName = &"too_slow"
const TOO_FAST: StringName = &"too_fast"
const TURNING: StringName = &"turning"
const RUNS_FIRST: StringName = &"runs_first"
const OFF_LINE: StringName = &"off_line"
const STANDS_OPEN: StringName = &"stands_open"
const IN_FIELD: StringName = &"in_field"

## `capitals.json`'s `retreat` when it names none: the share left of the first thing it cannot lose from which it may break off,
## how much longer than it its target must be good for,
## how much sooner than it must, s, how fast it runs, m/s, how long at least before it opens its point, s, what it leaves of its
## time to hold the point, s, and the window its rate of loss is taken over, s.
const DEFAULTS: Dictionary = {"hurt_share": 0.35, "losing_by": 2.5, "spare_s": 10.0, "run_mps": 150.0, "run_first_s": 20.0, "margin_s": 2.0, "window_s": 30.0}
## Enemies further off are not run from, m (`NEAR_M` in `retreat.rs`).
const NEAR_M: float = 20000.0
## How far off straight away its bow may lie, degrees: where the brain's turn ends, and at most as it opens.
const TURN_END_DEG: float = 60.0
const OPEN_MOST_DEG: float = 75.0
## It opens only once it turns no faster than this, rad/s: the point stands where its bow pointed.
const STEADY_RAD_S: float = 0.01
## Room round the funnel and the way to it no other capital may lie in, m.
const ROOM_M: float = 200.0
## Turning to where its point has room it flies for a place this far off that way, m; the second turns it on the spot.
const LOOK_M: float = 20000.0
const TURN_M: float = 60.0
## How far off its bow it looks for room for its point, degrees.
const LOOK_DEG: Array[float] = [30.0, 60.0, 90.0, 120.0, 150.0, 180.0]
## The funnel for `_is_funnel_taken`, in mouth radii: how wide its narrow part is, and round its flare the rings (radius, depth as a share of
## the funnel's, thickness).
const NARROW: float = 0.5
const FLARE: Array[Vector3] = [Vector3(0.8, 0.06, 0.3), Vector3(0.6, 0.3, 0.3), Vector3(0.3, 0.08, 0.3)]
const CHORDS: int = 8
const FIGHTING: Array[StringName] = [&"approach", &"engage", &"screen"]

var _clocks: Dictionary = {}  # ship -> its SinkingClock
var _broke_off: Dictionary = {}  # ship -> sim time


static func rule(key: String) -> float:
	return float(CapitalData.table("retreat").get(key, DEFAULTS[key]))


func joined(ship: CapitalShip, core: Object) -> void:
	core.capital_set_retreat(ship.get_instance_id(), _broke_off.has(ship), rule("run_mps"))


## `ship` left play, or is whole again: what was known of its fight is forgotten.
func forget(ship: CapitalShip) -> void:
	_clocks.erase(ship)
	_broke_off.erase(ship)


## Whether `ship`'s captain gave its fight up.
func has_broken_off(ship: CapitalShip) -> bool:
	return _broke_off.has(ship)


## Several times a second: how fast each of `ships` is being lost, and who breaks off. `state_of(ship)` is `CapitalBrains.brain_state`,
## `way_of(ship)` is `CapitalWithdraw.way_out`.
func step(ships: Array[CapitalShip], core: Object, state_of: Callable, way_of: Callable) -> void:
	var now: float = SimClock.now()
	var hurt: Array[CapitalShip] = []
	for ship: CapitalShip in ships:
		if ship.is_hulk() or ship.post != null or JumpCapability.is_destroyed(ship):
			forget(ship)
			continue
		var left: PackedFloat32Array = SinkingClock.margins(ship)
		if not _clocks.has(ship):
			_clocks[ship] = SinkingClock.new(rule("window_s"))
		(_clocks[ship] as SinkingClock).sample(now, left)
		if not _broke_off.has(ship) and not CapitalData.fades(ship.type_id) and least(left) <= rule("hurt_share"):
			hurt.append(ship)
	for ship: CapitalShip in hurt:
		var left_s: float = (_clocks[ship] as SinkingClock).left_s()
		if left_s == INF:
			continue
		var state: Dictionary = state_of.call(ship)
		if not StringName(state.get("state", &"")) in FIGHTING:
			continue
		var foe: CapitalShip = CapitalShip.of_body(int(state["target"]))
		if foe != null and (_broke_off.has(foe) or (_clocks.has(foe) and (_clocks[foe] as SinkingClock).left_s() < rule("losing_by") * left_s)):
			continue  # it is not clearly losing
		var way: Dictionary = way_of.call(ship)
		if StringName(way["via"]) == CapitalWithdraw.VIA_NONE:
			continue  # nowhere to run to
		var need_s: float = escape_s(ship, foe) if StringName(way["via"]) == CapitalWithdraw.VIA_OWN_POINT else float(way["exit_s"])
		if left_s <= need_s + rule("spare_s"):
			_broke_off[ship] = now
			core.capital_set_retreat(ship.get_instance_id(), true, rule("run_mps"))


static func least(left: PackedFloat32Array) -> float:
	var out: float = 1.0
	for share: float in left:
		out = minf(out, share)
	return out


## About how long `ship` takes from now to get away from `foe` through its own point, s: the turn, the run through, a little to steady.
static func escape_s(ship: CapitalShip, foe: CapitalShip) -> float:
	var able: ShipCapability = ShipCapability.from_spec(ship.flight_spec, ship.layout)
	var turn_rad: float = 0.0
	var row: Array = TierDirector.row_pose(ship)  # a far ship's body stands where it was parked
	var pose: Transform3D = row[0] if not row.is_empty() else ship.global_transform
	if foe != null:
		turn_rad = maxf((-pose.basis.z).angle_to(pose.origin - TierDirector.flying_position(foe)) - deg_to_rad(TURN_END_DEG), 0.0)
	var rate: float = maxf(minf(able.rate_max_rad.x, able.rate_max_rad.y), 1e-3)
	var alpha: float = maxf(minf(able.alpha_max_rad.x, able.alpha_max_rad.y), 1e-4)
	var turn_s: float = turn_rad / rate + rate / alpha if turn_rad > 0.0 else 0.0
	return turn_s + minf(CapitalWithdraw.own_exit_s(ship, ship.linear_velocity), JumpRun.hold_most_s(ship))


## Why `ship`, among the capitals `all`, does not open its own point now; `CLEAR` when it may. `runs_away`: only with its bow off its
## enemies. `shares`: the points of fleets on their way out, its own among them.
static func refusal(ship: CapitalBody, all: Array[CapitalShip], rest: Vector3, runs_away: bool = true, shares: Array[JumpShare] = []) -> StringName:
	if ship is CapitalShip and ((ship as CapitalShip).stands_open() or not DockCollars.clear_to_jump(ship as CapitalShip)):
		return STANDS_OPEN
	var bow: Vector3 = -ship.global_basis.z
	if runs_away:
		var away: Vector3 = _away(ship, all)
		if away != Vector3.ZERO and rad_to_deg(bow.angle_to(away)) > OPEN_MOST_DEG:
			return NOT_AWAY
	var way_m: float = JumpRun.mouth_m(ship)
	var fit: VortexFit = VortexFit.for_ship(ship.widest_m(), ship.length_m())
	var taken: StringName = _taken(ship, all, bow, shares)
	if taken != CLEAR:
		return taken
	if ship.angular_velocity.length() > STEADY_RAD_S:
		return TURNING
	var v: Vector3 = ship.linear_velocity - rest
	var in_s: float = JumpRun.cross_s(way_m, v.dot(bow), JumpRun.accel_mps2(ship))
	if in_s + CapitalWithdraw.PASSAGE_S > VortexTiming.point_forming_s() + JumpRun.hold_most_s(ship) - rule("margin_s"):
		return TOO_SLOW
	if v.dot(bow) * JumpRun.PASSABLE_S > way_m - ship.half_extents().z:
		return TOO_FAST
	var across: float = (v - bow * v.dot(bow)).length()
	var brakes: float = _brakes_mps2(ship)
	var stop_s: float = minf(across / brakes, in_s)
	if across * stop_s - 0.5 * brakes * stop_s * stop_s > CapitalWithdraw.OFF_SHARE * maxf(fit.mouth_radius_m - ship.cross_radius_m(), 0.0):
		return OFF_LINE
	return CLEAR


## Where `ship`, whose point has no room ahead of it, turns its bow to open it: the nearest way off its bow with room for the funnel, or out
## of an asteroid field. With an enemy to run from it turns for a field alone, and only to ways off its enemies. ZERO with none: then it runs.
static func open_heading(ship: CapitalBody, all: Array[CapitalShip], shares: Array[JumpShare] = []) -> Vector3:
	var away: Vector3 = _away(ship, all)
	var axes: Basis = ship.global_basis.orthonormalized()
	var in_field: bool = not JumpFields.is_open_way(ship, -axes.z)
	if away != Vector3.ZERO and not in_field:
		return Vector3.ZERO
	for deg: float in LOOK_DEG:
		for side: Vector3 in [axes.y, -axes.y, axes.x, -axes.x]:
			var way: Vector3 = (-axes.z).rotated(side, deg_to_rad(deg))
			if (away == Vector3.ZERO or rad_to_deg(way.angle_to(away)) <= OPEN_MOST_DEG) and _taken(ship, all, way, shares) == CLEAR:
				return way
	return JumpFields.way_to_open(ship) if in_field and away == Vector3.ZERO else Vector3.ZERO


## The place `ship` flies for as it turns that way, `why` its point has no room, from where it is; ZERO when it does not turn. Off a field
## it turns on the spot, for those that leave with it have to keep up; with an enemy near it runs there.
static func open_place(ship: CapitalBody, all: Array[CapitalShip], shares: Array[JumpShare], why: StringName) -> Vector3:
	var way: Vector3 = open_heading(ship, all, shares)
	return way * (TURN_M if why == IN_FIELD and _away(ship, all) == Vector3.ZERO and JumpFields.is_open_way(ship, way) else LOOK_M)


# Whether `other` is in normal space: one gone through its exit stays in the scene, hidden where it left.
static func _is_here(other: CapitalShip) -> bool:
	return is_instance_valid(other) and other.is_inside_tree() and (other.visible or other.is_tier_parked())


# The way from the hostile capitals near `ship`, the nearest counting most; ZERO with none near.
static func _away(ship: CapitalBody, all: Array[CapitalShip]) -> Vector3:
	var away := Vector3.ZERO
	for other: CapitalShip in all:
		if other == ship or not _is_here(other) or other.is_hulk():
			continue
		var off: Vector3 = ship.global_position - TierDirector.flying_position(other)
		if off.length() <= NEAR_M and Factions.relation(ship.faction, other.faction) == Factions.Relation.HOSTILE:
			away += off / maxf(off.length_squared() * off.length(), 1.0)
	return away


# What has the place of `ship`'s point, or the way to it, were its bow along `bow`: `MOUTH_TAKEN`, `WAY_TAKEN`, `IN_FIELD`, or `CLEAR`. Those that go in
# with it fly beside it; of the points in `shares` the ones open, or before its own, have their place.
static func _taken(ship: CapitalBody, all: Array[CapitalShip], bow: Vector3, shares: Array[JumpShare] = []) -> StringName:
	var way_m: float = JumpRun.mouth_m(ship)
	var fit: VortexFit = VortexFit.for_ship(ship.widest_m(), ship.length_m())
	var up: Vector3 = ship.global_basis.y if absf(bow.dot(ship.global_basis.y.normalized())) < 0.9 else ship.global_basis.z
	var into: Transform3D = Transform3D(Basis.looking_at(-bow, up), ship.global_position + bow * way_m).affine_inverse()
	var own: JumpShare = null
	for share: JumpShare in shares:
		if share.lead == ship and not share.is_open():
			own = share
		elif (share.is_open() or own == null) and JumpShare.meet(ship, bow, share):
			return MOUTH_TAKEN
	for other: CapitalShip in all:
		if other == ship or not _is_here(other):
			continue
		if own != null and own.goes_beside(other):
			continue
		var at: Vector3 = into * TierDirector.flying_position(other)
		var reach_m: float = other.damageable.bounding_radius + ROOM_M
		if VortexHazard.inside(fit, at, reach_m):
			return MOUTH_TAKEN
		var beside_m: float = Vector2(at.x, at.y).length() - reach_m - ship.cross_radius_m()
		if at.z > -way_m and at.z < 0.0 and beside_m < 0.0:
			return WAY_TAKEN
	var stands: StringName = _stands_in(ship, bow, way_m, fit)
	return IN_FIELD if stands == CLEAR and not JumpFields.is_open_way(ship, bow) else stands


# Whether a station or a wreck stands where the point would form, or on the way to it (the core knows their hulls as they are).
static func _stands_in(ship: CapitalBody, bow: Vector3, way_m: float, fit: VortexFit) -> StringName:
	var core: Object = SimCore.for_tree(ship.get_tree()).core
	var at: Vector3 = ship.global_position
	var mouth: Vector3 = at + bow * way_m
	if core.capital_way_taken(mouth, mouth + bow * fit.depth_m, fit.mouth_radius_m + ROOM_M) and _is_funnel_taken(core, mouth, bow, fit):
		return MOUTH_TAKEN
	return WAY_TAKEN if core.capital_way_taken(at, mouth, ship.cross_radius_m() + ROOM_M) else CLEAR


# The same, closer: the core's ways are round at their ends, and one as wide as a wide mouth reaches back past the ship. So rings of thin
# ones follow the funnel's flare, and one its narrow part.
static func _is_funnel_taken(core: Object, mouth: Vector3, bow: Vector3, fit: VortexFit) -> bool:
	var r: float = fit.mouth_radius_m
	var core_m: float = NARROW * r
	if core.capital_way_taken(mouth + bow * core_m, mouth + bow * maxf(fit.depth_m - core_m, core_m), core_m + ROOM_M):
		return true
	var side: Vector3 = bow.cross(Vector3.UP if absf(bow.y) < 0.9 else Vector3.RIGHT).normalized()
	for ring: Vector3 in FLARE:
		for k: int in CHORDS:
			var from: Vector3 = side.rotated(bow, TAU * k / CHORDS) * ring.x * r
			var to: Vector3 = side.rotated(bow, TAU * (k + 1) / CHORDS) * ring.x * r
			var middle: Vector3 = mouth + bow * ring.y * fit.depth_m
			if core.capital_way_taken(middle + from, middle + to, ring.z * r + ROOM_M):
				return true
	return false


# What stops its slide, m/s2: its side thrusters.
static func _brakes_mps2(body: CapitalBody) -> float:
	var ship := body as CapitalShip
	if ship == null or ship.flight_spec == null:
		return 1.0
	var able: ShipCapability = ShipCapability.from_spec(ship.flight_spec, ship.layout)
	return maxf(minf(able.a_rcs.x, able.a_rcs.y), 1e-3)
