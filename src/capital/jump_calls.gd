class_name JumpCalls
extends RefCounted
## A ship about to jump, by its own point or by a gate, calls it, and allies that may go come along (`CapitalBrains.calls`, stepped with it).
##
## - **The call** is made once, the moment a ship first wants out through its own point or a gate (`CapitalBrains.jump_called`); a fleet that
##   leaves together makes one for all of it. It stands until the caller is gone or stays after all.
##   What the others hear of it comes later, when it goes (`goes`).
## - **Who answers.** Friendly warships within `NEAR_M` under their own brains: those on their way out already, and those free to go,
##   with no enemy within `NEAR_M` of them, no orders to attack, hold or escort another, and no fighters far from them. Allies in a fight
##   stay, and so do civilians, ships that fade out, raid carriers and the ship the player flies.
## - **By a point** they are guests of the caller's `JumpParty`: a lane beside the caller with room and time for them. The point
##   is no wider for them and closes when its opener's drive gives out. A ship that runs for its life waits for nobody.
## - **By its own point** an ally goes whose drive is charged, when the caller's has no lane for it or the caller takes a gate.
## - **By a gate** one that opens none now asks for itself and has its own turn, if the gate is within `GATE_MOST_S` of it. Any other stays.
## - **A mission's ships** neither call nor answer (`by_default`) but those its data tells to (`jump_call`, kept as `META` on the ship).
##
## An ally that was free to go is told to jump out like by an order; when nothing takes it, it has its own mind back.

## Whoever called a jump goes now: its own point opens, or it is about to enter the gate. Once a call.
signal jumping(ship: CapitalShip, via: StringName)

## What a scenario says of one ship: whether it calls its jumps and answers calls.
const META: StringName = &"jump_call"
const NEAR_M: float = CapitalRetreat.NEAR_M
## Allies are asked again this often while a call stands, s: one comes nearer, or its fight ends.
const ASK_S: float = 2.0
## An ally follows to a gate that is no further than this from it at a capital's pace to a way out, s.
const GATE_MOST_S: float = 120.0
## A ship with a fighter out further than this from it stays, m.
const CRAFT_M: float = 4000.0

## Whether ships call and answer when their data does not say: not in a mission.
var by_default: bool = true
## Calls made and answers to them so far (readouts).
var made: int = 0
var answered: int = 0

var _brains: CapitalBrains = null
var _calls: Array[Call] = []
var _follows: Dictionary[CapitalShip, Call] = {}  # those that would have stayed but for the call
var _gates: Dictionary[CapitalShip, Jumpgate] = {}  # of those, the ones that go by a gate
var _stranded: Dictionary[CapitalShip, bool] = {}  # those that wanted out and found no way
var _due_s: float = 0.0


## One call that stands: the caller, how it leaves, and those who share its point.
class Call:
	var caller: CapitalShip = null
	var via: StringName = &""
	var party: JumpParty = null
	var told: bool = false


## What a scenario's entry says of `ship`: `jump_call` true or false, or null when it does not say.
static func tell(ship: CapitalShip, jump_call: Variant) -> void:
	if jump_call is bool:
		ship.set_meta(META, jump_call)


func _init(brains: CapitalBrains = null) -> void:
	_brains = brains


## Whether `ship` leaves only because an ally called.
func follows(ship: CapitalShip) -> bool:
	return _follows.has(ship)


## Whose call `ship` follows, or null.
func leader_of(ship: CapitalShip) -> CapitalShip:
	var call: Call = _follows.get(ship)
	return call.caller if call != null and is_instance_valid(call.caller) else null


## The gate `ship` leaves by after its caller, or null.
func gate_of(ship: CapitalShip) -> Jumpgate:
	var gate: Variant = _gates.get(ship)
	return gate as Jumpgate if is_instance_valid(gate) else null


## `ship` wants out by `via`: it calls, once, and those allies answer that can. Returns those it leaves together with, or null.
func called(ship: CapitalShip, via: StringName) -> JumpParty:
	if via != CapitalWithdraw.VIA_OWN_POINT and via != CapitalWithdraw.VIA_GATE or ship.civilian or ship.post != null or _follows.has(ship) or not _speaks(ship):
		return _brains.party_of(ship)
	var party: JumpParty = _brains.party_of(ship)
	for call: Call in _calls:
		if call.caller == ship or party != null and call.party == party:
			if call.caller == ship:
				call.via = via
			return party
	var call := Call.new()
	call.caller = ship
	call.via = via
	call.party = party
	_calls.append(call)
	made += 1
	_brains.jump_called.emit(ship, via)
	if party == null:
		_ask(call)  # else a fleet's own ships and wings have their places first
	return _brains.party_of(ship)


## `ship` goes now, by its open point or into the gate: whoever called the jump says so, once (`jumping`).
func goes(ship: CapitalShip) -> void:
	var party: JumpParty = _brains.party_of(ship)
	for call: Call in _calls:  # one of its fleet may be the one that opens the point
		if not call.told and is_instance_valid(call.caller) and (call.caller == ship or party != null and call.party == party):
			call.told = true
			jumping.emit(call.caller, call.via)
			return


## `ship` runs already: whether an ally that called can take it along.
func joins(ship: CapitalShip) -> bool:
	return _calls.any(func(call: Call) -> bool:
		return call.via == CapitalWithdraw.VIA_OWN_POINT and call.party != _brains.party_of(ship) and _answers(ship, call.caller) and _by_point(call, ship))


## `ship` wanted out and found no way: it fights on, but goes with the next ally that calls.
func strand(ship: CapitalShip) -> void:
	_stranded[ship] = true


## The caller stays, or is lost: nobody follows it any more but those it has sent into its point.
func over(ship: CapitalShip) -> void:
	for call: Call in _calls.duplicate():
		if call.caller == ship:
			_calls.erase(call)
			for other: CapitalShip in _follows.keys():
				if _follows[other] == call and _brains.withdrawing_via(other) != CapitalWithdraw.VIA_FRIENDLY_POINT:
					let_go(other)


## The caller is through and in play again: nobody else answers, but those on their way out by points of their own go on.
func gone(ship: CapitalShip) -> void:
	_calls = _calls.filter(func(call: Call) -> bool: return call.caller != ship)
	for other: CapitalShip in _follows.keys():
		if leader_of(other) == ship and not _brains.withdrawing_via(other) in [CapitalWithdraw.VIA_FRIENDLY_POINT, CapitalWithdraw.VIA_OWN_POINT]:
			let_go(other)


## `ship` stays after all: it follows nobody, and nobody follows it.
func stays(ship: CapitalShip) -> void:
	_gates.erase(ship)
	_stranded.erase(ship)
	if _follows.erase(ship):
		_core().capital_set_orders(ship.get_instance_id(), 0, 0, false, false)
	over(ship)


## The player has other orders for `ship`: it follows no call.
func excuse(ship: CapitalShip) -> void:
	if _follows.has(ship):
		_brains.stay(ship)


## `ship` is out of play: gone through, or lost.
func forget(ship: CapitalShip) -> void:
	_follows.erase(ship)
	_gates.erase(ship)
	_stranded.erase(ship)
	if ship.is_hulk() or JumpCapability.is_destroyed(ship):
		over(ship)
	_calls = _calls.filter(func(call: Call) -> bool: return call.caller != ship)


## Nothing takes `ship` out any more: one that only followed has its own mind back, one that runs looks for its own way out.
func let_go(ship: CapitalShip) -> void:
	if not is_instance_valid(ship):
		return
	ship.release_helm()
	if _follows.has(ship):
		_brains.stay(ship)
	else:
		_core().capital_set_exit(ship.get_instance_id(), 0, 0.0, 0.0, 0.0)


func step(delta: float) -> void:
	_due_s -= delta
	if _due_s > 0.0:
		return
	_due_s = ASK_S
	for call: Call in _calls.duplicate():
		if not FleetGroup.is_in_play(call.caller):
			if is_instance_valid(call.caller):
				forget(call.caller)
			else:
				_calls.erase(call)
		else:
			_ask(call)


## `ships`, which are `caller`'s own, are to go with it, enemies near or not: those that can are seated before it opens its point.
func bring(caller: CapitalShip, ships: Array[CapitalShip]) -> void:
	for ship: CapitalShip in ships:
		tell(ship, true)
		strand(ship)
	for call: Call in _calls.duplicate():
		if call.caller == caller:
			_ask(call)


## The calls that stand and who follows, for the console.
func describe() -> String:
	var parts: PackedStringArray = []
	for call: Call in _calls:
		if is_instance_valid(call.caller):
			parts.append("%s by %s, %d follow" % [call.caller.targetable.display_name, String(call.via).replace("_", " "),
					_follows.values().count(call)])
	return "%d made, %d answered%s" % [made, answered, ": " + "; ".join(parts) if not parts.is_empty() else ""]


# Every ally that may go is asked, those that run first, then the nearest.
func _ask(call: Call) -> void:
	var at: Vector3 = TierDirector.flying_position(call.caller)
	var asked: Array[Array] = []
	for ship: CapitalShip in _brains.ships():
		if _answers(ship, call.caller):
			asked.append([not _runs(ship), at.distance_squared_to(TierDirector.flying_position(ship)), asked.size(), ship])
	asked.sort()  # by the first that differs; no two have the same third
	for entry: Array in asked:
		var ship: CapitalShip = entry[3]
		var by_gate: bool = call.via == CapitalWithdraw.VIA_GATE
		if by_gate or not _by_point(call, ship):
			if not _by_own(call, ship) and by_gate:
				_by_gate(call, ship)


# Whether `ship` is one that goes with `caller` if it can.
func _answers(ship: CapitalShip, caller: CapitalShip) -> bool:
	if ship == caller or not FleetGroup.is_in_play(ship) or ship.pilot != null or ship.civilian or ship.post != null or CapitalData.fades(ship.type_id) \
			or _follows.has(ship) or _brains.party_of(ship) != null or not _speaks(ship) \
			or Factions.relation(ship.faction, caller.faction) != Factions.Relation.FRIENDLY \
			or Factions.relation(ship.faction, Factions.people(caller.faction)) != Factions.Relation.FRIENDLY \
			or TierDirector.flying_position(ship).distance_to(TierDirector.flying_position(caller)) > NEAR_M:
		return false
	var jumps: CarrierJumps = CarrierJumps.attach(ship.get_parent())
	if jumps.run_of(ship) != null:
		return false  # a raid's, which leaves as the raid says
	if not _runs(ship):
		return _stranded.has(ship) or _is_free(ship, caller)
	var transits: VortexTransits = VortexTransits.of(ship.get_parent())
	return _brains.withdrawing_via(ship) in [&"", CapitalWithdraw.VIA_GATE] and (transits == null or not transits.is_passing(ship))


# Whether it is on its way out already. The helm of one that makes for a gate is the gate's, not its brain's.
func _runs(ship: CapitalShip) -> bool:
	return not _follows.has(ship) and (_brains.brain_state(ship).get("state", &"") == &"withdraw" or _brains.withdrawing_via(ship) == CapitalWithdraw.VIA_GATE)


# Whether nothing keeps it here: no enemy near, no orders, none of its fighters far off.
func _is_free(ship: CapitalShip, caller: CapitalShip) -> bool:
	var raw: Array = _core().capital_brain_state(ship.get_instance_id())
	if raw.size() < 15 or int(raw[5]) == 1 or int(raw[11]) > 0 or bool(raw[14]):
		return false
	var charge: int = int(ship.get_meta(&"capital_charge", 0))
	var escorted := (instance_from_id(charge) if is_instance_id_valid(charge) else null) as CapitalShip
	if escorted != null and escorted.is_hulk():
		charge = 0
	if charge != 0 and charge != caller.get_instance_id() and (caller.pilot == null or charge != caller.pilot.get_instance_id()):
		return false
	return not _has_craft_far(ship) and not enemy_near(ship)


func _speaks(ship: CapitalShip) -> bool:
	return bool(ship.get_meta(META, by_default))


## Whether an enemy fighter or warship, as `ship` sees it, is within `NEAR_M` of it; not one without a gun that it leaves alone.
static func enemy_near(ship: CapitalShip) -> bool:
	var at: Vector3 = TierDirector.flying_position(ship)
	var pool: ShipPool = ShipPool.for_tree(ship.get_tree())
	if pool != null:
		for c: Combatant in pool.alive():
			if is_instance_valid(c.ship) and Factions.is_hostile(ship.faction, c.targetable.faction_seen_by(ship.faction)) \
					and TierDirector.flying_position(c.ship).distance_to(at) <= NEAR_M and not SimCore.spares(ship.faction, c.ship.get_instance_id()):
				return true
	for node: Node in ship.get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var other := node as CapitalShip
		if other != null and other != ship and FleetGroup.is_in_play(other) and Factions.is_hostile(ship.faction, other.targetable.faction_seen_by(ship.faction)) \
				and TierDirector.flying_position(other).distance_to(at) <= NEAR_M and not SimCore.spares(ship.faction, other.get_instance_id()):
			return true
	return false


# Whether a fighter of `ship`'s is out and too far off to follow it.
static func _has_craft_far(ship: CapitalShip) -> bool:
	var at: Vector3 = TierDirector.flying_position(ship)
	var racks: WarshipRacks = WarshipRacks.of(ship)
	if racks != null and racks.craft_out().any(func(hull: CapitalShip) -> bool: return hull.global_position.distance_to(at) > CRAFT_M):
		return true
	var out: Array[Combatant] = []
	if ship.hangar != null:
		for entry: Dictionary in ship.hangar.craft_out():
			out.append(entry["combatant"])
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement != null:
		out.append_array(complement.craft_out())
	return out.any(func(c: Combatant) -> bool:
		return is_instance_valid(c) and is_instance_valid(c.ship) and TierDirector.flying_position(c.ship).distance_to(at) > CRAFT_M)


# `ship` goes in beside the caller; false when the point has no lane or no time for it.
func _by_point(call: Call, ship: CapitalShip) -> bool:
	var rest: Vector3 = _brains.rest()
	var party: JumpParty = _brains.party_of(call.caller)
	var alone: bool = party == null
	if alone:
		party = _brains.party_for([call.caller] as Array[CapitalShip])
		party.call_out(call.caller, rest)
		if not party.opens(call.caller):
			return false  # its point is open already, or its drive is not ready
	if call.party == null or call.party == party and party.is_of_one():
		_set_waits(party, call.caller)
	var brought: bool = _brains.in_play.keep(ship)
	if not party.seat(ship, rest):
		if brought:
			_brains.in_play.let_park(ship)
		return false
	if alone:
		_brains.add_party(party)
		call.party = party
	party.let_go = let_go
	answered += 1
	if _runs(ship):
		over(ship)  # it called too
		_brains.give_up_gate(ship)
	else:
		_follow(ship, call)
	party.join(ship)
	return true


# How long a caller waits for its allies: under orders as long as a fleet does; one that runs opens its point as soon as it may.
func _set_waits(party: JumpParty, caller: CapitalShip) -> void:
	var from_s: float = _brains.opens_from_s(caller)
	party.set_waits(from_s, 0.0 if from_s > 0.0 else GateJump.FOLLOW_WINDOW_S)


# `ship`, its drive charged, opens a point of its own; false when it cannot now. The caller's, open or not, keeps its place (`JumpShare.meet`).
func _by_own(call: Call, ship: CapitalShip) -> bool:
	if _runs(ship) or CapitalWithdraw.way_out(ship, _brains.get_parent() as WorldFrame, null)["via"] != CapitalWithdraw.VIA_OWN_POINT:
		return false
	if call.via == CapitalWithdraw.VIA_OWN_POINT and _brains.party_of(call.caller) == null:
		call.party = _brains.party_for([call.caller] as Array[CapitalShip])
		call.party.call_out(call.caller, _brains.rest())
		_brains.add_party(call.party)
	answered += 1
	_follow(ship, call)
	_brains.add_party(_brains.party_for([ship] as Array[CapitalShip]))
	return true


# `ship` asks for the caller's gate, if that is not too far for it.
func _by_gate(call: Call, ship: CapitalShip) -> void:
	var gate: Jumpgate = CapitalWithdraw.gate_for(call.caller, _brains.get_parent() as WorldFrame)
	if gate == null or _runs(ship) or not CapitalWithdraw.takes(gate, ship):
		return
	if CapitalWithdraw.reach_s(ship, gate.global_position, CapitalWithdraw.approach_mps(), _brains.rest()) > GATE_MOST_S:
		return
	answered += 1
	_gates[ship] = gate
	_follow(ship, call)


# From now on `ship` leaves as if ordered to.
func _follow(ship: CapitalShip, call: Call) -> void:
	_follows[ship] = call
	var id: int = ship.get_instance_id()
	_core().capital_set_exit(id, 0, 0.0, 0.0, 0.0)
	_core().capital_set_orders(id, 0, 0, false, true)


func _core() -> Object:
	return SimCore.for_tree(_brains.get_tree()).core
