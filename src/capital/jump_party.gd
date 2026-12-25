class_name JumpParty
extends RefCounted
## Warships that leave together (a fleet sent away), shared out over the jump points they open (`JumpShare`). `CapitalBrains` makes one
## (`leave_together`), asks it whether an opener may open yet, and steps it.
##
## - **Sharing out** (`_plan`). The largest ship that can opens the first point. As many more are opened as it takes for everybody to be
##   through in time, the next largest first. Each other ship goes with the nearest point that has room and time for it.
## - **Changes.** One too late for its point, or whose point is lost, goes to another; the ships are shared out again, but for those whose
##   point is open already. One with no point left leaves the party: it finds its way out alone, or stays until there is one.
## - **Nobody is waited for** who is wrecked, or needs longer than `GateJump.FOLLOW_WINDOW_S` more than there is.

const STEP_S: float = 0.1
## Those no point has room or time for yet are shared out again this much later, s, while one is still to open.
const AGAIN_S: float = 2.0
## Why an opener does not open yet (`CapitalBrains.refused`).
const WAITS: StringName = &"waits_for_its_fleet"

var shares: Array[JumpShare] = []

var _ships: Array[CapitalShip] = []  # with no open point yet
var _ready: Dictionary = {}  # those whose brains have called them out
var _late: Dictionary = {}  # ship -> the openers it was too late for
var _send: Callable  # func(ship, point, until_s): `ship` is to go in there, by then
var _lose: Callable  # func(ship, point): it cannot be in time any more
var _plans: bool = true
var _due_s: float = 0.0
var _again_s: float = 0.0


func _init(ships: Array[CapitalShip], send: Callable, lose: Callable) -> void:
	_ships = ships.duplicate()
	_send = send
	_lose = lose


## Whether `ship` still leaves with the others, as an opener or behind one.
func has(ship: CapitalShip) -> bool:
	return _ships.has(ship) or shares.any(func(s: JumpShare) -> bool: return s.lead == ship or s.lanes.has(ship))


## Whether it opens a point itself.
func opens(ship: CapitalShip) -> bool:
	return shares.any(func(s: JumpShare) -> bool: return s.lead == ship)


## `ship` wants out now: it may be flown.
func call_out(ship: CapitalShip, rest: Vector3) -> void:
	_ready[ship] = true
	if _plans:
		_plan(rest)


## Whether `lead` may open its point now: everyone who goes with it can be through in time, or has been waited for long enough. `hurries`:
## it waits for nobody.
func may_open(lead: CapitalShip, rest: Vector3, hurries: bool) -> bool:
	var share: JumpShare = _share_of(lead)
	if share == null:
		return true
	if share.waits_since_s < 0.0:
		share.waits_since_s = SimClock.now()
	if share.is_ready(rest):
		return true
	if share.waits_s() > 0.0 and not hurries:
		return false
	for ship: CapitalShip in share.slow(rest):
		if hurries or share.is_late(ship, rest):
			_miss(ship, share)
	return true


## `lead` opened `point`: those who go with it are sent in.
func opened(lead: CapitalShip, point: JumpVortex, leave: CarrierLeave) -> void:
	var share: JumpShare = _share_of(lead)
	if share == null:
		return
	share.opened(point)
	share.waits_for(leave)
	_ships.erase(lead)
	for ship: CapitalShip in share.lanes.keys():
		_ships.erase(ship)
		_send.call(ship, point, _until_s(share))


## `ship` lost its point, or was too late for it: it goes to another if it can.
func missed(ship: CapitalShip) -> void:
	for share: JumpShare in shares:
		if share.lanes.has(ship):
			_miss(ship, share)


## `ship` is no longer one of them.
func drop(ship: CapitalShip) -> void:
	_ships.erase(ship)
	_ready.erase(ship)
	_late.erase(ship)
	for share: JumpShare in shares.duplicate():
		share.lanes.erase(ship)
		if share.lead == ship and not share.is_open():
			shares.erase(share)
			_plans = true


## The share whose point `c` goes through, open or not yet, and its lane there, `[]` with none.
func way_for(c: Combatant, rest: Vector3) -> Array:
	var near: Array[JumpShare] = shares.duplicate()
	near.sort_custom(func(a: JumpShare, b: JumpShare) -> bool:
		return a.frame().origin.distance_squared_to(c.ship.global_position) < b.frame().origin.distance_squared_to(c.ship.global_position))
	for share: JumpShare in near:
		var lane: Vector2 = share.take_craft(c, rest)
		if lane != Vector2.INF:
			return [share, lane]
	return []


## Whether a point of theirs is still to open.
func opens_more() -> bool:
	return _plans or shares.any(func(s: JumpShare) -> bool: return s.point == null)


## A share's opener, its point once open, and how many go with it (the readout).
func describe() -> String:
	var parts: PackedStringArray = []
	for share: JumpShare in shares:
		parts.append("%s %s, %d with it" % [share.lead.targetable.display_name if is_instance_valid(share.lead) else "a lost ship",
				"open" if share.is_open() else "to open", share.lanes.size()])
	return "; ".join(parts)


## False once nobody is left in it.
func step(delta: float, rest: Vector3) -> bool:
	_due_s -= delta
	if _due_s > 0.0:
		return true
	_due_s = STEP_S
	_ships = _ships.filter(_is_fit)
	for share: JumpShare in shares.duplicate():
		for ship: Variant in share.lanes.keys():
			if not _is_fit(ship):
				share.lanes.erase(ship)
		if share.point != null and not share.is_open() or share.point == null and not _is_fit(share.lead):
			for ship: CapitalShip in share.lanes.keys():
				_miss(ship, share)
			shares.erase(share)
			_plans = true
			continue
		if share.is_open():
			var transits: VortexTransits = VortexTransits.for_node(share.point)
			for ship: CapitalShip in share.lanes.keys():
				if transits.is_passing(ship):
					share.went_in(ship, rest)
				elif share.is_late(ship, rest):
					_lose.call(ship, share.point)
		share.hold()
	_again_s -= STEP_S
	if _again_s <= 0.0 and _again_s + STEP_S > 0.0:
		_plans = true
	if _plans and not _ready.is_empty():
		_plan(rest)
	for share: JumpShare in shares:
		if share.is_open() or share.lead.angular_velocity.length() <= CapitalRetreat.STEADY_RAD_S:
			share.fly(_ready, rest)
	return not (shares.is_empty() and _ships.is_empty())


static func _is_fit(ship: Variant) -> bool:
	return is_instance_valid(ship) and FleetGroup.is_in_play(ship as CapitalShip)


func _share_of(lead: CapitalShip) -> JumpShare:
	for share: JumpShare in shares:
		if share.lead == lead:
			return share
	return null


func _miss(ship: CapitalShip, share: JumpShare) -> void:
	share.lanes.erase(ship)
	_late.get_or_add(ship, []).append(share.lead)
	if not _ships.has(ship):
		_ships.append(ship)
	_plans = true


# Shares out everybody whose point is not open yet; those no point takes are out of the party.
func _plan(rest: Vector3) -> void:
	_plans = false
	var open: Array[JumpShare] = shares.filter(func(s: JumpShare) -> bool: return s.is_open())
	var free: Array[CapitalShip] = _ships.duplicate()
	var openers: Array[CapitalShip] = free.filter(func(s: CapitalShip) -> bool:
		return s.can_open_jump_point() and not s.jump_anchor.is_empty() and s.jump_drive.is_ready(SimClock.now()))
	openers.sort_custom(func(a: CapitalShip, b: CapitalShip) -> bool:
		return a.length_m() > b.length_m() if a.length_m() != b.length_m() else free.find(a) < free.find(b))
	var waited: Dictionary = {}
	for share: JumpShare in shares:
		waited[share.lead] = share.waits_since_s
	var went: Dictionary = {}  # open share -> what it has given out already
	for share: JumpShare in open:
		went[share] = share.given()
	var left: Array[CapitalShip] = []
	for n: int in openers.size() + 1:
		for share: JumpShare in open:
			share.give_back(went[share])
		shares = open.duplicate()
		for lead: CapitalShip in openers.slice(0, n):
			shares.append(JumpShare.new(lead))
			shares[-1].waits_since_s = waited.get(lead, -1.0)
		left = _share_out(free, rest)
		if left.is_empty():
			break
	for share: JumpShare in open:
		for ship: CapitalShip in share.lanes:
			if not (went[share][0] as Dictionary).has(ship):
				_ships.erase(ship)
				_send.call(ship, share.point, _until_s(share))
	for share: JumpShare in shares:
		if not share.is_open():
			share.lead.release_helm()  # its brain takes it out
	for ship: CapitalShip in left:
		ship.release_helm()
		if shares.size() > open.size():
			_again_s = AGAIN_S  # the points still to open come nearer, or it does
		else:
			_ships.erase(ship)


# Until when a ship may cross the mouth of `share`'s open point, s of sim time.
static func _until_s(share: JumpShare) -> float:
	return SimClock.now() + share.latest_s() + 0.5 * JumpShare.SPARE_S


func _share_out(free: Array[CapitalShip], rest: Vector3) -> Array[CapitalShip]:
	var left: Array[CapitalShip] = []
	for ship: CapitalShip in free:
		if opens(ship):
			continue
		var near: Array[JumpShare] = shares.filter(func(s: JumpShare) -> bool: return not (_late.get(ship, []) as Array).has(s.lead))
		near.sort_custom(func(a: JumpShare, b: JumpShare) -> bool:
			return a.frame().origin.distance_squared_to(ship.global_position) < b.frame().origin.distance_squared_to(ship.global_position))
		if not near.any(func(s: JumpShare) -> bool: return s.take(ship, rest)):
			left.append(ship)
	return left
