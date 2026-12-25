class_name CollapserAim
extends RefCounted
## The vortex collapser (`JumpCollapser`) as a pilot's weapon mode (`FlownWeapons.Mode.COLLAPSER`): the pilot selects a ship, never an opening.
## This finds the opening that ship goes out by, whoever's it is, and says whether the shot is possible now, or why not.

enum Verdict { READY, CHARGES, RECHARGES, UNFIT, NO_TARGET, NO_OPENING, NOT_OPEN, COLLAPSES, TOO_FAR, TOO_LATE }


## The opening `target` is in, flies to or has opened for itself: a jump point, its own or another ship's, or the vortex of the gate whose
## line it stands in, open or not. Null for one that is not leaving.
static func opening_of(world: Node, target: Node3D) -> JumpVortex:
	var body := target as RigidBody3D
	if body == null or world == null:
		return null
	var transits: VortexTransits = VortexTransits.of(world)
	var openings: Array[JumpVortex] = []
	for node: Node in world.get_tree().get_nodes_in_group(JumpVortex.GROUP):
		var vortex := node as JumpVortex
		if vortex.is_active() and vortex.direction == JumpVortex.Direction.DEPARTURE:
			openings.append(vortex)
	if transits != null:
		for vortex: JumpVortex in openings:
			if transits.bodies_in(vortex).has(body):
				return vortex
	var sent_to: JumpVortex = _point_sent_to(world, body)
	if sent_to != null:
		return sent_to
	for vortex: JumpVortex in openings:
		if is_same(vortex.opener, body) and vortex.opener_through_at_s < 0.0:
			return vortex
	for node: Node in world.get_tree().get_nodes_in_group(Jumpgate.GROUP):
		var gate := node as Jumpgate
		var ticket: TrafficTicket = gate.traffic.ticket_of(body)
		if ticket != null and ticket.kind == TrafficTicket.DEPART:
			return gate.vortex
	return null


# The jump point `body` has been sent into: one of those on their way, or of a fleet that shares its points.
static func _point_sent_to(world: Node, body: RigidBody3D) -> JumpVortex:
	var jumps := world.get_node_or_null(NodePath(CarrierJumps.NODE_NAME)) as CarrierJumps
	if jumps != null:
		for entry: Dictionary in jumps.departures:
			if is_same(entry["body"], body) and is_instance_valid(entry["point"]):
				return entry["point"] as JumpVortex
	var brains: CapitalBrains = CapitalBrains.of(world) if body is CapitalShip else null
	var party: JumpParty = brains.party_of(body as CapitalShip) if brains != null else null
	if party != null:
		for share: JumpShare in party.shares:
			if share.is_open() and share.lanes.has(body as CapitalShip):
				return share.point
	return null


## Whether `ship` can fire at the opening of `target` (null: nobody is selected) now: `{verdict, level, left_s, vortex, at_gate, away_m}`. `level` is
## how ready the weapon is, 0 to 1, or how far its ball has grown; `left_s` its recharge.
static func look(collapser: JumpCollapser, ship: CapitalShip, target: Node3D) -> Dictionary:
	var out: Dictionary = {"verdict": Verdict.READY, "level": 1.0, "left_s": 0.0, "vortex": null, "at_gate": false, "away_m": 0.0}
	var recharge: Dictionary = collapser.recharge_state(ship)
	if collapser.growth_of(ship) >= 0.0:
		out["verdict"] = Verdict.CHARGES
		out["level"] = collapser.growth_of(ship)
	elif not recharge.is_empty():
		out.merge(recharge, true)
		out["verdict"] = Verdict.RECHARGES
	elif not collapser.is_fit(ship) or collapser.ball_of(ship) != null:
		out["verdict"] = Verdict.UNFIT
	elif target == null:
		out["verdict"] = Verdict.NO_TARGET
	else:
		var vortex: JumpVortex = opening_of(collapser.get_parent(), target)
		out["verdict"] = _verdict_on(collapser, ship, vortex)
		if vortex != null:
			out["vortex"] = vortex
			out["at_gate"] = vortex.frame_owner is Jumpgate
			out["away_m"] = JumpCollapser.away_m(ship, vortex)
	return out


static func _verdict_on(collapser: JumpCollapser, ship: CapitalShip, vortex: JumpVortex) -> Verdict:
	if vortex == null:
		return Verdict.NO_OPENING
	if vortex.is_active() and vortex.timing.is_doomed():
		return Verdict.COLLAPSES
	if not collapser.is_open_way_out(vortex):
		return Verdict.NOT_OPEN
	var away_m: float = JumpCollapser.away_m(ship, vortex)
	if away_m > JumpCollapser.rule("range_m"):
		return Verdict.TOO_FAR
	return Verdict.READY if collapser.is_in_time(vortex, away_m) else Verdict.TOO_LATE  # as a captain: a ball too late is spent for nothing


## `ship` fires at the opening of `target`; nothing happens when it cannot. Returns whether it fired.
static func fire(collapser: JumpCollapser, ship: CapitalShip, target: Node3D) -> bool:
	var seen: Dictionary = look(collapser, ship, target)
	return seen["verdict"] == Verdict.READY and collapser.fire_at(ship, seen["vortex"] as JumpVortex).is_empty()
