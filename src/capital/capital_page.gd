class_name CapitalPage
extends RefCounted
## The comms menu's rings of orders for a capital whose systems the player commands one by one (Q207), pure but for reading the
## ship: one entry per system the hull has, in a fixed order. A ring is built for the ship it is given and its entries carry that
## ship, so an ally's or a fleet's can use the same ones. The wings' rings are `WingPage`'s.

## What an entry's payload starts with; the rest is `<ship's instance id>:<system>:<order>`, and `:<wing>` for WINGS.
const PAYLOAD_PREFIX: String = "ship:"
const TURRETS: String = "turrets"
const WINGS: String = "wings"
const MINES: String = "mines"
## A MINES payload's orders.
const MINES_LIVE: int = 0
const MINES_SAFE: int = 1
## The turret orders in ring order: on my target first, so A at once gives it.
const TURRET_RING: Array[TurretOrders.Order] = [TurretOrders.Order.MY_TARGET, TurretOrders.Order.CEASE_FIRE, TurretOrders.Order.AT_WILL]
const TURRET_DETAILS: Dictionary[TurretOrders.Order, String] = {
	TurretOrders.Order.MY_TARGET: "Follows the target you select; guns that cannot bear pick their own",
	TurretOrders.Order.CEASE_FIRE: "The turrets track but hold their fire; interceptors stay on",
	TurretOrders.Order.AT_WILL: "Each gun picks its own target",
}


## `ship`'s first ring: what its hull has. `turrets` is the order its turrets are under, `target` the name of the hostile the
## player has selected ("" for none), `mines` what `MineLayers.standing` says of its mines, `wings` what `WingPage.states` says of its
## wings, whose target is `wing_target`.
static func systems(ship: CapitalShip, turrets: TurretOrders.Order, target: String,
		mines: PackedInt64Array = MineLayers.NONE_LAID, wings: Array[Dictionary] = [], wing_target: String = "") -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if TurretOrders.weapons_of(ship) > 0:
		out.append({"label": "TURRETS", "sub": TurretOrders.NAMES[turrets], "detail": "Orders for the guns that fire by themselves",
				"page": {"title": "TURRETS", "entries": turret_ring(ship, turrets, target)}})
	var fighters: Dictionary = WingPage.entry(ship, wings, wing_target)
	if not fighters.is_empty():
		out.append(fighters)
	if MineLayers.lays(ship):
		out.append(mines_entry(ship, mines))
	return out


## The entry that makes all of `ship`'s mines safe in one press, or live when they are all safe; with none laid, those to come.
static func mines_entry(ship: CapitalShip, mines: PackedInt64Array) -> Dictionary:
	var made_safe: int = mines[MineLayers.Standing.SAFE]
	var laid: int = mines[MineLayers.Standing.LIVE] + mines[MineLayers.Standing.ARMING] + made_safe
	var to_live: bool = made_safe == laid if laid > 0 else mines[MineLayers.Standing.LAYS_SAFE] == 1
	var detail: String = "One press: every mine this ship laid is live again" if to_live \
			else "One press: every mine this ship laid is safe until you make them live"
	if laid == 0:
		detail = "One press: the mines you lay will be %s" % ("live" if to_live else "safe")
	return {"label": "MINES", "sub": "make %d %s" % [laid, "live" if to_live else "safe"] if laid > 0 else "none laid", "detail": detail,
			"payload": payload(ship, MINES, MINES_LIVE if to_live else MINES_SAFE)}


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
				"payload": payload(ship, TURRETS, order)})
	return out


## The selected station's or ally's own ring as one entry of another's.
static func guest(page: Dictionary) -> Dictionary:
	return {"label": str(page["title"]), "sub": "your target", "color": Factions.FRIENDLY_COLOR, "page": page}


## What an entry that gives `ship`'s `system` its `order` carries; `wing` is the index for WINGS (-1: all of them).
static func payload(ship: CapitalShip, system: String, order: int, wing: Variant = null) -> String:
	var base: String = "%s%d:%s:%d" % [PAYLOAD_PREFIX, ship.get_instance_id(), system, order]
	return base if wing == null else "%s:%d" % [base, wing]


static func is_payload(value: Variant) -> bool:
	return value is String and (value as String).begins_with(PAYLOAD_PREFIX)


## `{ship, system, order}` of an entry's payload, with `wing` for WINGS; {} when its ship is gone.
static func read(value: String) -> Dictionary:
	var parts: PackedStringArray = value.trim_prefix(PAYLOAD_PREFIX).split(":")
	var id: int = parts[0].to_int()
	var ship := instance_from_id(id) as CapitalShip if is_instance_id_valid(id) else null
	if ship == null or parts.size() < 3:
		return {}
	var out: Dictionary = {"ship": ship, "system": parts[1], "order": parts[2].to_int()}
	if parts.size() > 3:
		out["wing"] = parts[3].to_int()
	return out
