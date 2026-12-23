class_name CapitalPage
extends RefCounted
## The comms menu's rings of orders for a capital whose systems the player commands one by one (Q207), pure but for reading the
## ship: one entry per system the hull has, in a fixed order. A ring is built for the ship it is given and its entries carry that
## ship, so an ally's or a fleet's can use the same ones.

## What an entry's payload starts with; the rest is `<ship's instance id>:<system>:<order>`.
const PAYLOAD_PREFIX: String = "ship:"
const TURRETS: String = "turrets"
## The turret orders in ring order: on my target first, so A at once gives it.
const TURRET_RING: Array[TurretOrders.Order] = [TurretOrders.Order.MY_TARGET, TurretOrders.Order.CEASE_FIRE, TurretOrders.Order.AT_WILL]
const TURRET_DETAILS: Dictionary[TurretOrders.Order, String] = {
	TurretOrders.Order.MY_TARGET: "Follows the target you select; guns that cannot bear pick their own",
	TurretOrders.Order.CEASE_FIRE: "The turrets track but hold their fire; interceptors stay on",
	TurretOrders.Order.AT_WILL: "Each gun picks its own target",
}


## `ship`'s first ring: what its hull has. `turrets` is the order its turrets are under, `target` the name of the hostile the
## player has selected ("" for none).
static func systems(ship: CapitalShip, turrets: TurretOrders.Order, target: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if TurretOrders.weapons_of(ship) > 0:
		out.append({"label": "TURRETS", "sub": TurretOrders.NAMES[turrets], "detail": "Orders for the guns that fire by themselves",
				"page": {"title": "TURRETS", "entries": turret_ring(ship, turrets, target)}})
	return out


## `ship`'s turret orders; the one in force says "now". On my target names what it goes for in its detail, where the longest name fits.
static func turret_ring(ship: CapitalShip, now: TurretOrders.Order, target: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for order: TurretOrders.Order in TURRET_RING:
		var sub: String = "now" if order == now else ""
		var detail: String = TURRET_DETAILS[order]
		if order == TurretOrders.Order.MY_TARGET and target.is_empty():
			sub = "now: none selected" if order == now else "none selected"
		elif order == TurretOrders.Order.MY_TARGET:
			detail = "%s; guns that cannot bear pick their own" % target
		out.append({"label": TurretOrders.NAMES[order].to_upper(), "sub": sub, "detail": detail,
				"payload": "%s%d:%s:%d" % [PAYLOAD_PREFIX, ship.get_instance_id(), TURRETS, order]})
	return out


## The selected station's or ally's own ring as one entry of another's.
static func guest(page: Dictionary) -> Dictionary:
	return {"label": str(page["title"]), "sub": "your target", "color": Factions.FRIENDLY_COLOR, "page": page}


static func is_payload(payload: Variant) -> bool:
	return payload is String and (payload as String).begins_with(PAYLOAD_PREFIX)


## `{ship, system, order}` of an entry's payload, {} when its ship is gone.
static func read(payload: String) -> Dictionary:
	var parts: PackedStringArray = payload.trim_prefix(PAYLOAD_PREFIX).split(":")
	var id: int = parts[0].to_int()
	var ship := instance_from_id(id) as CapitalShip if is_instance_id_valid(id) else null
	if ship == null or parts.size() < 3:
		return {}
	return {"ship": ship, "system": parts[1], "order": parts[2].to_int()}
