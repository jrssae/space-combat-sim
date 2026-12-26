class_name HangarCraft
extends RefCounted
## How a hangar's craft are made ready from the ship pool: which kind of pilot and name they get, and that they fly for the
## carrier's side. Static; the hangar passes everything in and takes the combatant back.


## Takes a craft of `type` from `pool` for cradle `index` of `carrier_ship` (`body` is its node), placed on that cradle, or null when the pool,
## the world or a brain cannot be had. `sent` seeds the names; `callsign_wing` picks a fighter's callsign.
static func acquire(pool: ShipPool, world: WorldFrame, carrier_ship: CapitalShip, body: RigidBody3D, cradles: CarrierCradles,
		index: int, type: StringName, sent: int, callsign_wing: int) -> Combatant:
	if pool == null or world == null or pool.free_count(type) <= 0:
		return null
	var at: UniversePos = world.to_universe(body.global_transform * cradles.positions[index])
	var fighter: bool = is_fighter(type)
	var callsign: String = ShipCatalog.entry_text(type, "callsign").capitalize() if not fighter else \
			HangarRules.callsign(carrier_ship.faction, callsign_wing)
	var label: String = pool.next_name(callsign if not callsign.is_empty() else "Craft") if fighter \
			else pool.name_for(type, hash([String(carrier_ship.name), "hangar name", sent]), callsign if not callsign.is_empty() else "Craft")
	var made: Dictionary = BrainFactory.from_behaviour(behaviour(type), at, hash([label, String(carrier_ship.name), sent]))
	if not bool(made.get("ok", false)):
		return null
	var combatant: Combatant = pool.acquire(label, at, body.global_basis * cradles.bases[index], body.linear_velocity,
			made["brain"] as PilotBrain, type)
	if combatant != null and combatant.faction != carrier_ship.faction:
		give_faction(combatant, carrier_ship.faction)
	# A crew shuttle wears its ship's colours, its number kept by its cradle across trips.
	HomeLivery.paint(combatant, String(carrier_ship.type_id), "%s %s" % [String(carrier_ship.name), type], index)
	if combatant != null and not carrier_ship.lights.on:
		combatant.ship.running_lights = false  # out of a dark ship, dark
	return combatant


## Adds ships to `pool` until it can field `stock`; `prepared` (craft type -> count) is what was built for it before, brought up to date.
## Returns how many were built.
static func fill_pool(pool: ShipPool, stock: Dictionary, prepared: Dictionary) -> int:
	var built: int = 0
	for type: Variant in stock:
		var more: int = int(stock[type]) - int(prepared.get(type, 0))
		if more > 0:
			built += pool.prepare(type, more)
			prepared[type] = int(stock[type])
	return built


## The types of the next `count` fighters of `stock`, fewer when it runs out.
static func next_fighters(stock: Dictionary, count: int) -> Array[StringName]:
	var out: Array[StringName] = []
	for type: Variant in stock:
		if is_fighter(type):
			for k: int in mini(int(stock[type]), count - out.size()):
				out.append(type)
	return out


static func is_fighter(type: StringName) -> bool:
	return ShipCatalog.entry_text(type, "role") == "fighter"


# A launched craft's pilot: its catalogue profile, a civilian shuttle holding where it is let go.
static func behaviour(type: StringName) -> Dictionary:
	var profile: String = ShipCatalog.entry_text(type, "ai_profile")
	if profile.is_empty() or profile == "civilian":
		return {"type": "idle", "hold": false}
	return {"type": "ai", "profile": profile}


# A pooled ship flies for the carrier's side: its hull, marker, guns, targeting and pilot all read it (as the bench's sides).
static func give_faction(c: Combatant, faction: StringName) -> void:
	c.faction = faction
	c.targetable.faction = faction
	c.damageable.faction = faction
	c.cannon.faction = faction
	c.ship.targeting.system.own_faction = faction
