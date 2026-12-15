class_name CargoTraffic
extends TrafficRules
## Babylon 5's cargo bay's rules for its traffic control (M10-T101, Q138; docs/research/traffic-control-design.md): one ship
## on the cargo lane at a time. A player who asks for a cargo visit while a freighter's cargo is being worked (or it is pulling
## out) is told to hold at the waiting spot beside the lane and goes in once the bay is free; a freighter still positioning (on
## its way in or backing in, no pods at work yet) gives way to the player, holds at the same spot and comes in after. While the
## player's visit is under way (next in line included) or its ship lies on the cargo lane, no freighter takes the lane.
## The phases and the waiting spot are pure (static); the rest reads `StationTraffic`'s freighters and the player's visit
## (`CargoBayHost`), and each holds a ticket here for the console. The flying stays theirs.

enum Phase { FREE, POSITIONING, WORKING, LEAVING }
const PHASE_NAMES: Array[String] = ["free", "positioning", "working", "leaving"]
## The waiting spot lies this far out along the lane from the hold point and this far off the lane, m: clear of a Saturn 8 at the
## hold point or turning at the turning point, of the cargo pods (they fly between the bay and the hull) and of the freighters'
## way in and out along the lane, and within the cargo bay's reach.
const SPOT_OUT_M: float = 400.0
const SPOT_SIDE_M: float = 500.0
const PLAYER_LABEL: String = "player's cargo visit"
const FREIGHTER_LABEL: String = "freighter "

var _services: GameServices = null
var _ships: TrafficShips = null
var _cargo: TrafficCargo = null


func _init(p_services: GameServices = null, p_ships: TrafficShips = null, p_cargo: TrafficCargo = null) -> void:
	_services = p_services
	_ships = p_ships
	_cargo = p_cargo


static func phase_name(phase: Phase) -> String:
	return PHASE_NAMES[phase]


## A traffic freighter's phase on the cargo lane from its cargo state (`StationTraffic`'s `cargo_state`): no pods yet, pods at
## work, or done and pulling out.
static func phase_of(cargo_state: StringName) -> Phase:
	if cargo_state == &"":
		return Phase.POSITIONING
	if cargo_state == &"working":
		return Phase.WORKING
	return Phase.LEAVING


## The phase that decides when two freighters are on the lane at once (a console spawn): work outranks pulling out, which outranks
## positioning.
static func busier(a: Phase, b: Phase) -> Phase:
	return a if _rank(a) >= _rank(b) else b


## The player waits in line: the bay's freighter is being worked or is pulling out.
static func player_waits(phase: Phase) -> bool:
	return phase == Phase.WORKING or phase == Phase.LEAVING


## The bay's freighter gives way to the player: it is still positioning, so the player goes in first.
static func gives_way(phase: Phase) -> bool:
	return phase == Phase.POSITIONING


## The waiting spot in the station's frame: `SPOT_OUT_M` out from `hold` along the lane (`toward` points into the bay) and
## `SPOT_SIDE_M` off it straight away from `away_from` (toward what to keep clear of: Babylon 5's docking lane runs below the cargo
## lane); with none, to the lane's side.
static func spot(hold: Vector3, toward: Vector3, away_from: Vector3 = Vector3.ZERO) -> Vector3:
	var along: Vector3 = toward.normalized()
	var side: Vector3 = -(away_from - along * away_from.dot(along))
	if side.length_squared() < 1e-6:
		side = along.cross(Vector3.UP)
		if side.length_squared() < 1e-6:
			side = along.cross(Vector3.RIGHT)
	return hold - along * SPOT_OUT_M + side.normalized() * SPOT_SIDE_M


## From `at` to the nearest point of `plan`'s docking lane line (the station's frame): what the waiting spot keeps away from.
static func to_dock_lane(plan: DockingPlan, at: Vector3) -> Vector3:
	if plan == null or not plan.valid:
		return Vector3.ZERO
	var a: Vector3 = plan.dock_in[0]["at"]
	var axis: Vector3 = (plan.mouth - a).normalized()
	return a + axis * (at - a).dot(axis) - at


## How the cargo bay stands for the player's visit: free, or its freighter on the cargo lane still positioning, being worked by
## the pods, or pulling out. A freighter giving way, or waiting out a visit off the lane, leaves it free.
func phase() -> Phase:
	var out: Phase = Phase.FREE
	if _ships == null:
		return out
	for entry: Dictionary in _ships.own:
		if entry["kind"] == &"freighter" and entry["state"] == &"lane" and TrafficShips.still_ours(entry):
			out = busier(out, phase_of(entry["cargo_state"]))
	return out


## The player's visit asks for the bay (Q138): true while it waits next in line (a freighter worked or pulling out); otherwise
## every freighter still positioning gives way and the player goes in.
func player_asks() -> bool:
	if player_waits(phase()):
		return true
	give_way_to_player()
	return false


## Every freighter still positioning on the cargo lane gives way to the player's visit. Returns how many gave way.
func give_way_to_player() -> int:
	return _cargo.give_way_at_cargo_bay() if _cargo != null else 0


## Whether a freighter may take the cargo lane now: the player's visit does not hold the bay (Q138: one ship at a time).
func freighter_may_enter() -> bool:
	return not _player_holds()


func step(control: TrafficControl) -> void:
	_sync_player(control)
	_sync_freighters(control)


func describe() -> PackedStringArray:
	return PackedStringArray(["  bay %s, the player %s" % [phase_name(phase()), "holds it" if _player_holds() else "does not hold it"]])


func _player_holds() -> bool:
	return _services != null and _services.cargo_bay != null and _services.cargo_bay.holds_bay()


# The player's visit holds a ticket while it is under way: holding at the waiting spot next in line, cleared once it goes in.
func _sync_player(control: TrafficControl) -> void:
	var host: CargoBayHost = _services.cargo_bay if _services != null else null
	var ship: Node3D = _services.ship if _services != null else null
	var visiting: bool = host != null and host.visit != null and is_instance_valid(ship)
	for ticket: TrafficTicket in control.tickets.duplicate():
		if ticket.label == PLAYER_LABEL and (not visiting or ticket.entries.is_empty() or ticket.entries[0]["body"] != ship):
			control.release(ticket)
	if not visiting:
		return
	var ticket: TrafficTicket = control.ticket_of(ship)
	if ticket == null:
		ticket = control.ask(TrafficTicket.IN, [ship] as Array[Node3D], Callable(), {}, PLAYER_LABEL)
	ticket.entries[0]["instruction"] = TrafficControl.HOLD if host.visit.state == CargoVisit.State.QUEUE \
			else TrafficControl.CLEARED


# Each freighter on its way to the cargo bay or on its lane holds a ticket: holding while it waits at its entry or gives way,
# cleared on the lane.
func _sync_freighters(control: TrafficControl) -> void:
	var seen: Array[Node] = []
	if _ships != null:
		for entry: Dictionary in _ships.own:
			if entry["kind"] != &"freighter" or not TrafficShips.still_ours(entry):
				continue
			var c: Combatant = entry["combatant"]
			if not is_instance_valid(c) or not is_instance_valid(c.ship):
				continue
			seen.append(c.ship)
			var ticket: TrafficTicket = control.ticket_of(c.ship)
			if ticket == null:
				ticket = control.ask(TrafficTicket.IN, [c.ship] as Array[Node3D], Callable(), {}, FREIGHTER_LABEL + c.display_name)
			var state: StringName = entry["state"]
			ticket.entries[0]["instruction"] = TrafficControl.CLEARED if state == &"lane" \
					else TrafficControl.HOLD if state == &"give_way" or state == &"transit" and not freighter_may_enter() else &""
	for ticket: TrafficTicket in control.tickets.duplicate():
		if ticket.label.begins_with(FREIGHTER_LABEL) and (ticket.entries.is_empty() or not seen.has(ticket.entries[0]["body"])):
			control.release(ticket)


static func _rank(p: Phase) -> int:
	match p:
		Phase.WORKING:
			return 3
		Phase.LEAVING:
			return 2
		Phase.POSITIONING:
			return 1
	return 0
