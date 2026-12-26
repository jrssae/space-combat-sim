class_name CapitalWithdraw
extends RefCounted
## Where a capital ship withdraws to (M10-T16, D12.10): nowhere when its hull fades out of normal space (`PhaseTransit`: it only gets
## away first); else through its own jump point when it can open one, else a friendly
## departure point within `FRIENDLY_POINT_M`, else the nearest jumpgate it fits (asking its traffic control, which flies it in),
## else nowhere (it fights on, and asks again once a drive of its own is ready: `waits_for_drive`). Per event: once when its brain asks. Pure but for the point it opens and the departure it books.

## How far a friendly departure point may be to be worth flying to, m.
const FRIENDLY_POINT_M: float = 20000.0
## A capital is through a point's funnel this long after it crosses the mouth, s, whatever its speed: while it is in there, its
## death would close the point on everyone behind it.
const PASSAGE_S: float = VortexTransit.MAX_TRANSIT_S
## On its way to a friendly ship's point it keeps this far off the friend and the rim, m.
const BESIDE_M: float = 100.0
## The place it steers for is this far off at least, m.
const FAR_M: float = 5000.0
## Of the room beside its hull in the mouth, the share it may still be off the axis by as its bow comes to the mouth.
const OFF_SHARE: float = 0.7
const VIA_NONE: StringName = &"none"
const VIA_OWN_POINT: StringName = &"own_point"
const VIA_FRIENDLY_POINT: StringName = &"friendly_point"
const VIA_GATE: StringName = &"gate"
const VIA_FADE: StringName = &"fade"


## What `ship` would leave through now, nothing booked: `{via, at, exit_s, far}` (`at` its universe point, null for none; the
## seconds it needs there; `far` when it is flown to and not opened ahead of the bow). With `by` it leaves by that gate and nothing else.
static func way_out(ship: CapitalShip, world: WorldFrame, pool: JumpPointPool, by: Jumpgate = null) -> Dictionary:
	var out: Dictionary = {"via": VIA_NONE, "at": null, "exit_s": INF, "far": false}
	if ship == null or world == null:
		return out
	if CapitalData.fades(ship.type_id):
		return {"via": VIA_FADE, "at": world.to_universe(PhaseTransit.way_off(ship)), "exit_s": PhaseTransit.exit_s(), "far": false}
	var at: Vector3 = Vector3.ZERO
	if by == null and ship.can_open_jump_point() and ship.jump_drive.is_ready(SimClock.now()) and not ship.jump_anchor.is_empty():
		out["via"] = VIA_OWN_POINT
		at = ship.global_transform * (ship.jump_anchor["position"] as Vector3)
	else:
		var friendly: JumpVortex = _friendly_point(ship, world, pool, CarrierJumps.attach(world)) if by == null else null
		var gate: Jumpgate = by if by != null else gate_for(ship, world) if friendly == null else null
		if friendly == null and gate == null:
			return out
		out["far"] = true
		out["via"] = VIA_FRIENDLY_POINT if friendly != null else VIA_GATE
		at = friendly.true_frame().origin if friendly != null else gate.global_position
	out["at"] = world.to_universe(at)
	out["exit_s"] = own_exit_s(ship, world.rest_velocity()) if out["via"] == VIA_OWN_POINT \
			else reach_s(ship, at, approach_mps(), world.rest_velocity())
	return out


## How long `ship` takes to be through its own point from now, opening it now, s.
static func own_exit_s(ship: CapitalBody, rest: Vector3) -> float:
	var in_s: float = JumpRun.cross_s(JumpRun.mouth_m(ship), maxf((ship.linear_velocity - rest).dot(-ship.global_basis.z), 0.0), JumpRun.accel_mps2(ship))
	return maxf(in_s, VortexTiming.point_forming_s()) + PASSAGE_S


## Whether `ship`, with nowhere to go now, has a jump drive that will open its own point later.
static func waits_for_drive(ship: CapitalShip) -> bool:
	return ship.can_open_jump_point() and not ship.jump_anchor.is_empty() and not ship.jump_drive.is_ready(SimClock.now())


## About how long `ship` needs to fly to `at` (World) at `mps` from the speed it has, and through the mouth there, s.
static func reach_s(ship: CapitalBody, at: Vector3, mps: float, rest: Vector3) -> float:
	var way: Vector3 = at - TierDirector.flying_position(ship)
	var out: float = way.length() / mps + PASSAGE_S
	var real := ship as CapitalShip
	var a_main: float = ShipCapability.from_spec(real.flight_spec, real.layout).a_main if real != null and real.flight_spec != null else 0.0
	if a_main > 0.0:
		var short_mps: float = mps - clampf((TierDirector.flying_velocity(ship) - rest).dot(way.normalized()), 0.0, mps)
		out += short_mps * short_mps / (2.0 * a_main * mps)
	return out


## How fast a capital flies to its way out, m/s.
static func approach_mps() -> float:
	return maxf(float(CapitalData.table("capital_brain").get("leave_mps", 40.0)), 1.0)


## Books `ship`'s way out and returns `{via, at}` (`at` the universe point its helm flies for, null for none). `pool` opens its
## own point; `on_through(ship)` runs once it is through, `on_lost` when a point is gone before that; `leave`'s fighters
## follow it from the mouth. Its own point is given back too (`opened`), a friend's as `point`. `by` as in `way_out`.
static func find_exit(ship: CapitalShip, world: WorldFrame, pool: JumpPointPool, on_through: Callable,
		leave: CarrierLeave = null, on_lost: Callable = Callable(), by: Jumpgate = null) -> Dictionary:
	var none: Dictionary = {"via": VIA_NONE, "at": null}
	if ship == null or world == null:
		return none
	var brains: CapitalBrains = CapitalBrains.of(world)
	if CapitalData.fades(ship.type_id):
		var did: Array[bool] = [false]
		PhaseTransit.attach(world).leave(ship, on_through, brains.wants_out.bind(did) if brains != null else Callable(),
				brains.stay if brains != null else Callable())
		return {"via": VIA_FADE, "at": world.to_universe(PhaseTransit.way_off(ship))}
	var carriers: CarrierJumps = CarrierJumps.attach(world)
	if by == null and ship.can_open_jump_point() and ship.jump_drive.is_ready(SimClock.now()):
		var own: JumpVortex = ship.open_own_point(pool, JumpVortex.Direction.DEPARTURE)
		if own != null:
			if brains != null:
				brains.calls.goes(ship)
			send(ship, own, carriers, on_through, leave, on_lost)
			# Well past the funnel: a helm slows down for a place it comes to, and one with weak retros turns end for end to do so, which
			# swings its fighters' places astern to the far side of the mouth.
			return {"via": VIA_OWN_POINT, "at": world.to_universe(_inside(own) + own.true_frame().basis.z * FAR_M), "opened": own}
	var friendly: JumpVortex = _friendly_point(ship, world, pool, carriers) if by == null else null
	if friendly != null:
		send(ship, friendly, carriers, on_through, leave, on_lost)
		return {"via": VIA_FRIENDLY_POINT, "at": world.to_universe(way_in(ship, friendly)), "point": friendly}
	var gate: Jumpgate = by if by != null else gate_for(ship, world)
	if gate != null:
		# The gate's traffic control flies it in on its helm (round to the axis, bow on it, through the mouth) under its grant.
		var asked: Array[WeakRef] = []  # weak: the ticket holds this call, which must not hold the ticket
		var on_mouth: Callable = func(_body: Node3D) -> void:
			var ticket := asked[0].get_ref() as TrafficTicket if not asked.is_empty() else null
			if ticket != null and leave != null:
				leave.follow_gate(gate, ticket)
		var on_leaving: Callable = func(_body: Node3D) -> void:
			if is_instance_valid(brains):
				brains.calls.goes(ship)
		asked.append(weakref(gate.traffic.ask_departure([ship] as Array[Node3D], on_through,
				{"cruise_mps": approach_mps(), "on_mouth": on_mouth, "on_leaving": on_leaving}, String(ship.name))))
		return {"via": VIA_GATE, "at": world.to_universe(gate.global_position)}
	return none


## Sends `ship` into `point`, `leave`'s fighters after it, told `CarrierLeave.TURN_S` before it crosses the mouth. Not in by `until_s` it stays.
static func send(ship: CapitalShip, point: JumpVortex, carriers: CarrierJumps, on_through: Callable, leave: CarrierLeave,
		on_lost: Callable = Callable(), until_s: float = INF) -> void:
	var on_near: Callable = func(_body: Node3D, crosses_in_s: float) -> void:
		if leave != null:
			leave.follow_point(point, carriers, crosses_in_s)
	if leave != null:
		leave.let_near(point)
	var on_stay: Callable = func(_body: Node3D) -> void:
		if on_lost.is_valid():
			on_lost.call()
	carriers.send_through_point(ship, point, on_through,
			{"on_near": on_near, "near_s": CarrierLeave.TURN_S, "swallow_s": PASSAGE_S, "on_stay": on_stay, "runs": point.opener == ship, "until_s": until_s,
			"line_z": -ship.half_extents().z if point.limit_s < INF and point.opener != ship else 0.0})  # beside others, from its bow on


## Where `ship` steers for now to go into a friendly `point`, World: round the hull of its opener lying before it, onto the axis, and
## in with room all round. Asked again as it flies, always a way off, since a helm slows down for a place it comes to.
static func way_in(ship: CapitalBody, point: JumpVortex) -> Vector3:
	var frame: Transform3D = point.true_frame()
	var at: Vector3 = frame.affine_inverse() * ship.global_position
	var opener: CapitalBody = point.opener as CapitalBody if is_instance_valid(point.opener) and point.opener != ship else null
	var opener_z: Vector2 = Vector2.INF  # its stern and its bow
	var clear_m: float = 0.0
	if opener != null and opener.is_visible_in_tree():
		opener_z = Vector2.ONE * (frame.affine_inverse() * opener.global_position).z + Vector2(-1.0, 1.0) * opener.half_extents().z
		clear_m = opener.cross_radius_m() + ship.cross_radius_m() + BESIDE_M
	var to: Vector3 = steer(at, ship.half_extents().z, ship.cross_radius_m(), point.fit.mouth_radius_m, opener_z, clear_m)
	return ship.global_position + frame.basis * (to - at).normalized() * maxf(at.distance_to(to), FAR_M)


## `way_in` by the numbers, in the point's frame: a ship at `at`, `half_m` long to each end and `reach_m` across from its middle, the
## opener's hull before the mouth from `opener_z.x` to `opener_z.y` (none when that is not before it), kept `clear_m` off.
static func steer(at: Vector3, half_m: float, reach_m: float, mouth_m: float, opener_z: Vector2, clear_m: float) -> Vector3:
	var off_m: float = Vector2(at.x, at.y).length()
	var aside: Vector3 = Vector3(at.x, at.y, 0.0) / off_m if off_m > 1.0 else Vector3.DOWN
	if opener_z.y < 0.0 and at.z < opener_z.y:
		if at.z < opener_z.x and off_m < clear_m - 1.0:  # behind it: out to its side before its stern
			return aside * clear_m + Vector3(0.0, 0.0, maxf(at.z, opener_z.x - half_m))
		return aside * clear_m + Vector3(0.0, 0.0, opener_z.y)
	var spare_m: float = OFF_SHARE * maxf(mouth_m - reach_m, 0.0)
	if off_m <= spare_m and at.z < 0.0:
		return Vector3(0.0, 0.0, at.z + maxf(off_m, half_m))
	if at.z < -half_m:
		return aside * 0.5 * spare_m + Vector3(0.0, 0.0, -half_m)  # in line by the time its bow is at the mouth
	var past_rim_m: float = mouth_m + reach_m + BESIDE_M  # beside the mouth or behind it: out past the rim, then round to the front
	return aside * (past_rim_m + BESIDE_M) + Vector3(0.0, 0.0, at.z if off_m < past_rim_m else -2.0 * half_m)


# The far end of a point's funnel, World: what a ship flies for to go through it.
static func _inside(point: JumpVortex) -> Vector3:
	return point.true_frame() * Vector3(0.0, 0.0, point.fit.depth_m)


# About how much longer a friend's `point` takes ships in, s: until it closes behind an opener that is leaving through it itself, else
# until its opener's drive gives out.
static func _open_for_s(point: JumpVortex, world: WorldFrame) -> float:
	if point.opener_through_at_s >= 0.0:
		return point.behind_opener_s()
	var opener := point.opener as CapitalShip
	var brains: CapitalBrains = CapitalBrains.of(world)
	if opener == null or brains == null or brains.withdrawing_via(opener) != VIA_OWN_POINT:
		return JumpRun.left_s(point)
	var way: Vector3 = point.true_frame().origin - opener.global_position
	var mps: float = maxf((opener.linear_velocity - world.rest_velocity()).dot(way.normalized()), 0.0)
	return JumpRun.cross_s(way.length(), mps, JumpRun.accel_mps2(opener)) + PASSAGE_S + VortexTiming.POINT_AFTER_S


# The nearest open departure point a friendly ship holds within reach, wide enough for `ship` and open until it is through.
static func _friendly_point(ship: CapitalShip, world: WorldFrame, pool: JumpPointPool, carriers: CarrierJumps) -> JumpVortex:
	var candidates: Array[JumpVortex] = carriers.held_departures()
	if pool != null:
		candidates.append_array(pool.points())
	var best: JumpVortex = null
	var best_d: float = FRIENDLY_POINT_M
	for point: JumpVortex in candidates:
		if point == null or not is_instance_valid(point) or not point.is_active() or not point.held or point.fleet_until_s >= 0.0 or point.timing.is_doomed():
			continue  # a fleet's has its lanes given out already, and one that was hit is about to collapse
		if point.direction != JumpVortex.Direction.DEPARTURE or point.opener == null or not is_instance_valid(point.opener) \
				or point.fit.mouth_radius_m < ship.cross_radius_m():
			continue
		var opener_side: StringName = point.opener.get("faction") if point.opener.get("faction") != null else &""
		if opener_side.is_empty() or Factions.relation(ship.faction, opener_side) != Factions.Relation.FRIENDLY:
			continue
		if reach_s(ship, point.true_frame().origin, approach_mps(), world.rest_velocity()) > _open_for_s(point, world):
			continue
		var d: float = ship.global_position.distance_to(point.true_frame().origin)
		if d < best_d:
			best_d = d
			best = point
	return best


## Takes back what `ship` asked a gate for; false when it had asked for none.
static func give_up_gate(ship: CapitalShip) -> bool:
	var asked: bool = false
	for node: Node in ship.get_tree().get_nodes_in_group(Jumpgate.GROUP):
		var gate := node as Jumpgate
		if gate != null and gate.traffic != null and gate.traffic.ticket_of(ship) != null:
			gate.traffic.cancel(ship)
			asked = true
	return asked


## Whether `ship` goes through `gate`: its data allows gates and its hull fits the mouth.
static func takes(gate: Jumpgate, ship: CapitalShip) -> bool:
	return CapitalData.uses_gates(ship.type_id) and GateFit.of_capital(ship).refusal(gate.vortex.fit).is_empty()


## The nearest gate `ship` goes through, or null.
static func gate_for(ship: CapitalShip, world: WorldFrame) -> Jumpgate:
	var best: Jumpgate = null
	if not CapitalData.uses_gates(ship.type_id):
		return null
	var fit: GateFit = null
	for node: Node in ship.get_tree().get_nodes_in_group(Jumpgate.GROUP):
		var gate := node as Jumpgate
		if gate == null or not gate.is_inside_tree() or gate.vortex == null or not world.is_ancestor_of(gate):
			continue
		if best == null or ship.global_position.distance_squared_to(gate.global_position) \
				< ship.global_position.distance_squared_to(best.global_position):
			if fit == null:
				fit = GateFit.of_capital(ship)
			if fit.refusal(gate.vortex.fit).is_empty():
				best = gate
	return best
