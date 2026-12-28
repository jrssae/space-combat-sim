class_name WingFit
extends RefCounted
## Which hulls fly together, and what a ship takes from the wing it joins: its home dock, its livery and number, and the rally
## behaviour. Static; the director's pool and the player's wing rule come in per call.
##
## Wing hulls: only the Starfuries and the Thunderbolt fly in a Starfury wing (`ShipCatalog.is_wing_hull`). A wing that holds
## one takes no other hull, and a group of other hulls (the raiders' RED) takes none of them (`hull_refusal`).


## Why `ship` may not fly in `wing`, or "": a Starfury wing takes only wing hulls, and a group of other hulls none.
static func hull_refusal(wing: Wing, ship: Combatant, pool: ShipPool, player_flies_alone: bool) -> String:
	var kind: int = _wing_kind(ship, pool, player_flies_alone)
	if wing == null or kind < 0:
		return ""
	var flown: Array[Combatant] = wing.members()
	if wing.leader != null:
		flown.append(wing.leader)
	for other: Combatant in flown:
		var other_kind: int = _wing_kind(other, pool, player_flies_alone) if other != ship else kind
		if other_kind >= 0 and other_kind != kind:
			return "only Starfuries and Thunderbolts fly in a Starfury wing" if other_kind == 1 \
					else "a Starfury or a Thunderbolt flies in no wing of other hulls"
	return ""


# Whether `c` flies a wing hull: 1 yes, 0 no, -1 unknown (a ship built outside the pool, as some tests make). The player
# leads a wing only in a wing hull.
static func _wing_kind(c: Combatant, pool: ShipPool, player_flies_alone: bool) -> int:
	if c == null:
		return -1
	if c.is_player:
		return 0 if player_flies_alone else 1
	var type: StringName = pool.type_of(c) if pool != null else &""
	if type == &"":
		return -1
	return 1 if ShipCatalog.is_wing_hull(type) else 0


## A ship that comes to `wing` through the scenario, a launch or a replenish takes the wing's home dock, unless the scenario
## gave it one of its own (or none on purpose).
static func give_home(wing: Wing, ship: Combatant) -> void:
	if wing != null and ship != null and not ship.home_assigned and wing.home != &"":
		ship.home = wing.home


## A Starfury that takes a place in a wing wears the wing's livery and `number` (the leader 01, a member its callsign's, or
## its slot's when it has another name), whatever the pool gave it. Hulls without a livery table are left alone.
static func paint(wing: Wing, member: Combatant, number: int, pool: ShipPool) -> void:
	if member == null or member.ship == null or member.ship.spec == null:
		return
	var section: Dictionary = MeshAssets.livery_section(member.ship.spec.asset_id)
	if not section.is_empty() and (pool == null or pool.type_of(member) == ShipPool.ALLY_TYPE):
		member.ship.set_livery(Livery.for_wing(wing.name, number, section).with_faction(Factions.table(), member.faction, section))


## A wing's AI ships rally on an engaged wingmate when they have nothing to attack (the rally behaviour).
static func give_rally(pilot: AiPilot) -> void:
	if pilot.behaviour(&"rally") == null:
		pilot.add_behaviour(AiBehaviour.new(&"rally"))


## Whoever leads a wing that has a patrol flies it.
static func patrol(wing: Wing, pilot: AiPilot) -> void:
	if wing.patrol != null and pilot != null:
		BehaviourFollowPath.attach(pilot, wing.patrol)


## A ship no longer leading a patrol leaves the route.
static func end_patrol(pilot: AiPilot) -> void:
	if pilot != null and pilot.context.route != null:
		pilot.context.route = null


## The number in `callsign` when it is one of `wing`'s own (`ALPHA 3` in ALPHA: 3), else `otherwise`.
static func wing_number(wing: Wing, callsign: String, otherwise: int) -> int:
	var parsed: Array = Livery.parse_name(callsign)
	return int(parsed[1]) if String(parsed[0]).to_lower() == wing.name.to_lower() and int(parsed[1]) > 0 else otherwise
