class_name CapitalWithdraw
extends RefCounted
## Where a capital ship withdraws to (M10-T16, D12.10): through its own jump point when it can open one, else a friendly
## departure point within `FRIENDLY_POINT_M`, else the nearest jumpgate (asking its traffic control, which flies it in), else
## nowhere (it fights on). Per event: once when its brain asks. Pure but for the point it opens and the departure it books.

## How far a friendly departure point may be to be worth flying to, m.
const FRIENDLY_POINT_M: float = 20000.0
## A capital is through a point's funnel this long after it crosses the mouth, s, whatever its speed: while it is in there, its
## death would close the point on everyone behind it.
const PASSAGE_S: float = VortexTransit.MAX_TRANSIT_S
const VIA_NONE: StringName = &"none"
const VIA_OWN_POINT: StringName = &"own_point"
const VIA_FRIENDLY_POINT: StringName = &"friendly_point"
const VIA_GATE: StringName = &"gate"


## What `ship` would leave through now, nothing booked: `{via, at, exit_s, far}` (`at` its universe point, null for none; the
## seconds it needs there; `far` when it is flown to and not opened ahead of the bow).
static func way_out(ship: CapitalShip, world: WorldFrame, pool: JumpPointPool) -> Dictionary:
	var out: Dictionary = {"via": VIA_NONE, "at": null, "exit_s": INF, "far": false}
	if ship == null or world == null:
		return out
	var at: Vector3 = Vector3.ZERO
	if ship.can_open_jump_point() and ship.jump_drive.is_ready(SimClock.now()) and not ship.jump_anchor.is_empty():
		out["via"] = VIA_OWN_POINT
		at = ship.global_transform * (ship.jump_anchor["position"] as Vector3)
	else:
		var friendly: JumpVortex = _friendly_point(ship, world, pool, CarrierJumps.attach(world))
		var gate: Jumpgate = _nearest_gate(ship, world) if friendly == null else null
		if friendly == null and gate == null:
			return out
		out["far"] = true
		out["via"] = VIA_FRIENDLY_POINT if friendly != null else VIA_GATE
		at = friendly.true_frame().origin if friendly != null else gate.global_position
	out["at"] = world.to_universe(at)
	out["exit_s"] = reach_s(ship, at, approach_mps(), world.rest_velocity())
	return out


## About how long `ship` needs to fly to `at` (World) at `mps` from the speed it has, and through the mouth there, s.
static func reach_s(ship: CapitalBody, at: Vector3, mps: float, rest: Vector3) -> float:
	var way: Vector3 = at - ship.global_position
	var out: float = way.length() / mps + PASSAGE_S
	var real := ship as CapitalShip
	var a_main: float = ShipCapability.from_spec(real.flight_spec, real.layout).a_main if real != null and real.flight_spec != null else 0.0
	if a_main > 0.0:
		var short_mps: float = mps - clampf((ship.linear_velocity - rest).dot(way.normalized()), 0.0, mps)
		out += short_mps * short_mps / (2.0 * a_main * mps)
	return out


## How fast a capital flies to its way out, m/s.
static func approach_mps() -> float:
	return maxf(float(CapitalData.table("capital_brain").get("approach_mps", 40.0)), 1.0)


## Books `ship`'s way out and returns `{via, at}` (`at` the universe point its helm flies for, null for none). `pool` opens its
## own point; `on_through(ship)` runs once it is through; `leave`'s fighters follow it from the mouth.
static func find_exit(ship: CapitalShip, world: WorldFrame, pool: JumpPointPool, on_through: Callable,
		leave: CarrierLeave = null) -> Dictionary:
	var none: Dictionary = {"via": VIA_NONE, "at": null}
	if ship == null or world == null:
		return none
	var carriers: CarrierJumps = CarrierJumps.attach(world)
	if ship.can_open_jump_point() and ship.jump_drive.is_ready(SimClock.now()):
		var own: JumpVortex = ship.open_own_point(pool, JumpVortex.Direction.DEPARTURE)
		if own != null:
			send(ship, own, carriers, on_through, leave)
			return {"via": VIA_OWN_POINT, "at": world.to_universe(_inside(own))}
	var friendly: JumpVortex = _friendly_point(ship, world, pool, carriers)
	if friendly != null:
		send(ship, friendly, carriers, on_through, leave)
		return {"via": VIA_FRIENDLY_POINT, "at": world.to_universe(_inside(friendly))}
	var gate: Jumpgate = _nearest_gate(ship, world)
	if gate != null:
		# The gate's traffic control flies it in on its helm (round to the axis, bow on it, through the mouth) under its grant.
		var asked: Array[WeakRef] = []  # weak: the ticket holds this call, which must not hold the ticket
		var on_mouth: Callable = func(_body: Node3D) -> void:
			var ticket := asked[0].get_ref() as TrafficTicket if not asked.is_empty() else null
			if ticket != null and leave != null:
				leave.follow_gate(gate, ticket)
		asked.append(weakref(gate.traffic.ask_departure([ship] as Array[Node3D], on_through,
				{"cruise_mps": approach_mps(), "on_mouth": on_mouth}, String(ship.name))))
		return {"via": VIA_GATE, "at": world.to_universe(gate.global_position)}
	return none


## Sends `ship` into `point`, `leave`'s fighters after it as it crosses the mouth.
static func send(ship: CapitalShip, point: JumpVortex, carriers: CarrierJumps, on_through: Callable, leave: CarrierLeave) -> void:
	var on_mouth: Callable = func(_body: Node3D) -> void:
		if leave != null:
			leave.follow_point(point, carriers)
	carriers.send_through_point(ship, point, on_through, {"on_mouth": on_mouth, "swallow_s": PASSAGE_S})


# The far end of a point's funnel, World: what a ship flies for to go through it.
static func _inside(point: JumpVortex) -> Vector3:
	return point.true_frame() * Vector3(0.0, 0.0, point.fit.depth_m)


# The nearest open departure point a friendly ship holds within reach.
static func _friendly_point(ship: CapitalShip, world: WorldFrame, pool: JumpPointPool, carriers: CarrierJumps) -> JumpVortex:
	var candidates: Array[JumpVortex] = carriers.held_departures()
	if pool != null:
		candidates.append_array(pool.points())
	var best: JumpVortex = null
	var best_d: float = FRIENDLY_POINT_M
	for point: JumpVortex in candidates:
		if point == null or not is_instance_valid(point) or not point.is_active() or not point.held:
			continue
		if point.direction != JumpVortex.Direction.DEPARTURE or point.opener == null or not is_instance_valid(point.opener):
			continue
		var opener_side: StringName = point.opener.get("faction") if point.opener.get("faction") != null else &""
		if opener_side.is_empty() or Factions.relation(ship.faction, opener_side) != Factions.Relation.FRIENDLY:
			continue
		var d: float = ship.global_position.distance_to(point.true_frame().origin)
		if d < best_d:
			best_d = d
			best = point
	return best


static func _nearest_gate(ship: CapitalShip, world: WorldFrame) -> Jumpgate:
	var best: Jumpgate = null
	if not CapitalData.uses_gates(ship.type_id):
		return null
	for node: Node in ship.get_tree().get_nodes_in_group(Jumpgate.GROUP):
		var gate := node as Jumpgate
		if gate == null or not gate.is_inside_tree() or gate.vortex == null or not world.is_ancestor_of(gate):
			continue
		if best == null or ship.global_position.distance_squared_to(gate.global_position) \
				< ship.global_position.distance_squared_to(best.global_position):
			best = gate
	return best
