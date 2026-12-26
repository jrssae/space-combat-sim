class_name GatePlayerLine
extends RefCounted
## The player's place in a gate's line (`GateLine`): the jump asks the gate's traffic control as soon as it starts, waits its turn
## like anybody else, flown to its place clear of the way in, and lines up once it is cleared; the HUD says which.

const NEXT_TEXT: String = "GATE: HOLD, YOU ARE NEXT"
const AHEAD_TEXT: String = "GATE: HOLD, %d AHEAD"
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
	var ahead: int = (gate.traffic.rules as GateTraffic).line.ahead_of(gate.traffic, gate.traffic.ticket_of(body))
	return AHEAD_TEXT % ahead if ahead > 0 else NEXT_TEXT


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
	return GateAutopilot.line_up(center, velocity, ship.global_basis, gate.global_transform * target, capability, 0.0)
