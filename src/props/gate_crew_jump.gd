class_name GateCrewJump
extends RefCounted
## The fighters of the carrier the player flies, when it jumps through a gate: called up whatever their orders, they form up astern, go in
## after the ship in its group (`CarrierLeave.follow_gate`) and come out with it, under the orders they had. One too far off to follow
## stays, unhurt. `GateWingJump` steps it with the player's wingmen.

## While one is on its way the vortex is kept open at least this much longer, each tick.
const KEEP_OPEN_S: float = 1.0

## Those through the gate, waiting to come out.
var wing := OwnJumpWing.new()

var _ship: CapitalShip = null
var _gate: Jumpgate = null
var _leave: CarrierLeave = null


func begin(services: GameServices, gate: Jumpgate) -> void:
	var ship: CapitalShip = services.own_ship.flown() if services.own_ship != null else null
	var brains: CapitalBrains = CapitalBrains.of(services.world)
	if ship == null or ship.hangar == null or ship.hangar.out_count() == 0 or brains == null:
		return
	_ship = ship
	_gate = gate
	_leave = brains.call_up(ship)
	_leave.comes_back = true
	_leave.on_followed = func(craft: Ship) -> void: wing.take(craft, gate.vortex)
	_leave.on_stayed = func(_craft: Ship) -> void: pass
	_leave.form_up()
	if services.capital_orders != null:
		services.capital_orders.call_wings(ship)


## The ship runs in: they close up astern, and follow as it crosses the mouth.
func on_run_in() -> void:
	if _leave == null or _gate.traffic.ticket_of(_ship) == null:
		return
	_leave.go()
	var ticket: WeakRef = weakref(_gate.traffic.ticket_of(_ship))  # weak: the ticket holds this call, which must not hold the ticket
	_gate.traffic.entry_of(_ship)["on_mouth"] = func(_body: Node3D) -> void:
		if _leave != null and ticket.get_ref() != null:
			_leave.follow_gate(_gate, ticket.get_ref() as TrafficTicket)


func step() -> void:
	if _leave == null or not is_instance_valid(_gate) or not _gate.vortex.is_active():
		return
	if wing.away.is_empty():
		_leave.let_near(_gate.vortex)
	if is_pending() and _gate.vortex.direction == JumpVortex.Direction.DEPARTURE:
		_gate.vortex.extend(KEEP_OPEN_S)


## Whether one is still on its way in.
func is_pending() -> bool:
	return _leave != null and is_instance_valid(_gate) and _leave.crew().any(func(c: Combatant) -> bool: return _gate.traffic.ticket_of(c.ship) != null)


## The cut to black: one in the funnel comes along, one still outside stays.
func take_rest() -> void:
	if _leave == null or not is_instance_valid(_gate):
		return
	var transits: VortexTransits = VortexTransits.for_node(_gate)
	for c: Combatant in _leave.crew():
		if wing.away.has(c.ship):
			continue
		var comes: bool = transits.is_passing(c.ship)
		_gate.cancel_departure(c.ship)
		if comes:
			transits.cancel(c.ship)
			wing.take(c.ship, _gate.vortex)
		else:
			_gate.vortex.let_off(c.ship)


## Out of the arrival round their ship, at `velocity` (World).
func bring_out(velocity: Vector3) -> void:
	if _leave != null and is_instance_valid(_gate):
		wing.bring_out(_gate.vortex, velocity)


## The jump is over, or called off.
func finish(brains: CapitalBrains) -> void:
	if _leave == null:
		return
	if is_instance_valid(_gate):
		for c: Combatant in _leave.crew():
			_gate.cancel_departure(c.ship)
		wing.put_back(_gate.vortex)
	if is_instance_valid(_ship) and brains != null:
		brains.call_off(_ship)
	_leave = null
	_ship = null
	_gate = null
