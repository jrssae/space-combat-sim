class_name GatePlayerLine
extends RefCounted
## The player's place in a gate's line (`GateLine`): the jump asks the gate's traffic control as soon as it starts, waits its turn
## like anybody else, flown to its place clear of the way in, and lines up once it is cleared; the HUD says which.

const NEXT_TEXT: String = "GATE: HOLD, YOU ARE NEXT"
const AHEAD_TEXT: String = "GATE: HOLD, %d AHEAD"
## What holds the player, after either of the two.
const COMING_OUT_TEXT: String = ", SHIP COMING OUT"
const MANY_OUT_TEXT: String = ", %d SHIPS COMING OUT"
const WAY_OUT_TEXT: String = ", WAITING FOR A CLEAR WAY OUT"
const CLOSING_TEXT: String = ", JUMP POINT CLOSING, %d S"
const SOON_TEXT: String = ", ABOUT %d S"
const BLOCKED_TEXT: String = ", SHIP IN THE WAY"
const WRECK_TEXT: String = ", WRECK IN THE WAY"
## The wait for the ships ahead is told in steps of this, s: it is a guess.
const WAIT_STEP_S: float = 5.0
## Within this of its place, m, and slower than this against the gate, m/s, a small ship settles there, its nose the way it will jump.
const SETTLE_M: float = 120.0
const SETTLE_MPS: float = 20.0
const SETTLE_RATE: float = 0.25
const CLEARED_TEXT: String = "GATE: CLEARED TO JUMP"
const OUT_TEXT: String = "GATE: CLOSED, OPEN IN %d S"
## The gate gives nobody the way until the player's jump is over, this long at most past its hold for the wing, s.
const RETURN_S: float = 15.0


## The player's `body` asks `gate` to jump; `on_through` runs once it is through.
static func ask(gate: Jumpgate, body: RigidBody3D, on_through: Callable) -> void:
	gate.traffic.ask_departure([body] as Array[Node3D], on_through,
			{"swallow_s": GateJump.SWALLOW_S, "player": true, "lining_up": true, "instruction": TrafficControl.HOLD}, "player")


## Whether the player waits: it is not its turn, or an arrival has the gate.
static func holds(gate: Jumpgate, body: Node) -> bool:
	return is_instance_valid(gate) and gate.traffic.instruction_of(body) == TrafficControl.HOLD


## What the gate tells the player, "" when it has asked for nothing.
static func text(gate: Jumpgate, body: Node) -> String:
	if not is_instance_valid(gate) or gate.traffic.ticket_of(body) == null:
		return ""
	if gate.out_left_s() > 0.0:
		return out_text(gate)
	if not holds(gate, body):
		return CLEARED_TEXT
	var ticket: TrafficTicket = gate.traffic.ticket_of(body)
	var ahead: int = (gate.traffic.rules as GateTraffic).line.ahead_of(gate.traffic, ticket)
	return (AHEAD_TEXT % ahead if ahead > 0 else NEXT_TEXT) + _why(gate, ticket, ahead)


# What holds the line up now: ships coming out, a hull in the way of the next in line, a jump point that closes behind the last ship, or
# the ships ahead and about how long they need.
static func _why(gate: Jumpgate, ticket: TrafficTicket, ahead: int) -> String:
	var rules := gate.traffic.rules as GateTraffic
	if rules.arrival_first(gate.traffic):
		if rules.line.clearing_s() > 0.0 and not gate.vortex.is_active():
			return WAY_OUT_TEXT
		var coming: int = gate.pending_arrivals()
		return MANY_OUT_TEXT % coming if coming > 1 else COMING_OUT_TEXT
	var hull: Node3D = rules.line.held_by()
	if hull != null:
		return WRECK_TEXT if GateLine.is_dead(hull) else BLOCKED_TEXT
	if ahead > 0:
		var wait_s: float = rules.line.wait_s(gate.traffic, ticket)
		return SOON_TEXT % roundi(ceilf(wait_s / WAIT_STEP_S) * WAIT_STEP_S) if is_finite(wait_s) else ""
	return CLOSING_TEXT % ceili(gate.vortex.over_in_s()) if gate.vortex.is_active() else ""


## That `gate` is out of action and for how long, "" when it works or there is none.
static func out_text(gate: Jumpgate) -> String:
	return OUT_TEXT % ceili(gate.out_left_s()) if is_instance_valid(gate) and gate.out_left_s() > 0.0 else ""


## Why the player's jump ends now, "" while it goes on: the gate is gone, or its vortex was hit during the run-in and `body` can still stop
## short of it.
static func why_off(gate: Jumpgate, body: Node3D, state: GateJump.State) -> String:
	if not is_instance_valid(gate):
		return "the gate is gone"
	if state != GateJump.State.RUN_IN or not gate.is_shut() or gate.to_local(body.global_position).z >= 0.0:
		return ""
	var entry: Dictionary = gate.traffic.entry_of(body)
	return "" if entry.is_empty() or (gate.traffic.rules as GateTraffic).goes_on(entry) else "the jump point is collapsing"


## The run-in starts: the gate opens for it from now on.
static func run_in(gate: Jumpgate, body: Node3D) -> void:
	var entry: Dictionary = gate.traffic.entry_of(body)
	entry.erase("lining_up")
	entry["z"] = gate.to_local(body.global_position).z


## The player goes through and comes back out of the same gate.
static func gone_through(gate: Jumpgate) -> void:
	(gate.traffic.rules as GateTraffic).line.expect_return(GateJump.HOLD_MAX_S + RETURN_S)


## The player's jump is over.
static func returned(gate: Jumpgate) -> void:
	if is_instance_valid(gate):
		(gate.traffic.rules as GateTraffic).line.expect_return(0.0)


## The command that flies the waiting ship to its place, its middle at `center` (World) and `local` (gate-local), `velocity` against
## the gate's rest; a capital's as `GateHullRun` flies it.
static func fly(gate: Jumpgate, ship: Ship, center: Vector3, velocity: Vector3, capability: ShipCapability,
		for_hull: bool) -> FlightCommand:
	var entry: Dictionary = gate.traffic.entry_of(ship.flown_body())
	var local: Vector3 = gate.local_of(center)
	var place: Vector3 = entry.get("place", local)
	if for_hull:
		var to_gate: Basis = gate.global_basis.inverse()
		var next: Vector3 = (gate.traffic.rules as GateTraffic).line.toward(local, place, ship.bow_reach_m())
		return GateHullRun.line_up(local, to_gate * velocity, to_gate * ship.global_basis, next, capability,
				GateFacing.reverse(ship.flown_body()))
	var target: Vector3 = GateTraffic.round_to(local, place)
	if target == place and local.distance_to(place) <= SETTLE_M and velocity.length() <= SETTLE_MPS:
		return GateAutopilot.fly_at(velocity, gate.global_basis * (place - local) * SETTLE_RATE * minf(SETTLE_MPS / SETTLE_M / SETTLE_RATE, 1.0),
				ship.global_basis, capability, true, (gate.global_basis * gate.departure_forward).normalized())
	return GateAutopilot.line_up(center, velocity, ship.global_basis, gate.global_transform * target, capability, 0.0)
