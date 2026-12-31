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
const JUMP: String = "jump"
const FADE: String = "fade"
const HOLD: String = "hold"
## A MINES payload's orders.
const MINES_LIVE: int = 0
const MINES_SAFE: int = 1
## A JUMP payload's orders.
const JUMP_OPEN: int = 0
const JUMP_GO: int = 1
const JUMP_CLOSE: int = 2
## A FADE payload's orders.
const FADE_OUT: int = 0
const FADE_STAY: int = 1
## A HOLD payload's orders.
const HOLD_CLOSE: int = 0
const HOLD_OPEN: int = 1
## The turret orders in ring order: on my target first, so A at once gives it.
const TURRET_RING: Array[TurretOrders.Order] = [TurretOrders.Order.MY_TARGET, TurretOrders.Order.CEASE_FIRE, TurretOrders.Order.AT_WILL]
const TURRET_DETAILS: Dictionary[TurretOrders.Order, String] = {
	TurretOrders.Order.MY_TARGET: "Follows the target you select; guns that cannot bear pick their own",
	TurretOrders.Order.CEASE_FIRE: "The turrets track but hold their fire; interceptors stay on",
	TurretOrders.Order.AT_WILL: "Each gun picks its own target",
}


## `ship`'s first ring: what its hull has. `turrets` is the order its turrets are under, `target` the name of the hostile the
## player has selected ("" for none), `mines` what `MineLayers.standing` says of its mines, `wings` what `WingPage.states` says of its
## wings, whose target is `wing_target`, `jump` what `OwnJumpPoint.state` says of its jump point, and `fade` what `OwnFade.state` says of its fade.
static func systems(ship: CapitalShip, turrets: TurretOrders.Order, target: String,
		mines: PackedInt64Array = MineLayers.NONE_LAID, wings: Array[Dictionary] = [], wing_target: String = "",
		jump: Dictionary = {}, fade: Dictionary = {}) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if TurretOrders.weapons_of(ship) > 0:
		var one: String = TurretOrders.one_weapon(ship)
		var label: String = one if not one.is_empty() else "TURRETS"
		var what: String = "the gun that fires by itself" if not one.is_empty() else "the guns that fire by themselves"
		out.append({"label": label, "sub": TurretOrders.NAMES[turrets], "detail": "Orders for %s" % what,
				"page": {"title": label, "entries": turret_ring(ship, turrets, target)}})
	var fighters: Dictionary = WingPage.entry(ship, wings, wing_target)
	if not fighters.is_empty():
		out.append(fighters)
	if ship.can_open_jump_point():
		out.append(jump_entry(ship, jump))
	elif CapitalData.fades(ship.type_id):
		out.append(fade_entry(ship, fade))
	if MineLayers.lays(ship):
		out.append(mines_entry(ship, mines))
	if ship.poses != null and ship.poses.opens_by_order():
		out.append(hold_entry(ship))
	return out


## The entry that fades `ship` out; called, the page that has it go now or stay; on its way, the order to stay.
static func fade_entry(ship: CapitalShip, fade: Dictionary) -> Dictionary:
	var out: Dictionary = {"label": "FADE TO HYPERSPACE", "sub": "and come back", "detail": ("Calls your fighters, gets" if LeaveAtOnce.waits(ship) else "Gets") + " away from enemy warships, then fades to hyperspace",
			"payload": payload(ship, FADE, FADE_OUT)}
	match int(fade.get("stage", OwnFade.Stage.HERE)):
		OwnFade.Stage.CALLED:
			out.erase("payload")
			out.merge({"sub": "called", "detail": "It goes once its fighters are close", "page": {"title": "FADE TO HYPERSPACE", "entries": [
				{"label": "GO NOW", "sub": crew_text(fade), "detail": "Those near the ship as it fades come along", "payload": payload(ship, FADE, FADE_OUT)},
				{"label": "CALL IT OFF", "sub": "", "detail": "The ship stays; the wings get their orders back", "payload": payload(ship, FADE, FADE_STAY)},
			] as Array[Dictionary]}}, true)
		OwnFade.Stage.LEAVING:
			out.merge({"sub": "call it off", "detail": "It fades once it moves away from the nearest enemy warship",
					"payload": payload(ship, FADE, FADE_STAY)}, true)
	return out


## The entry that opens `ship`'s hold in one press, or shuts it when it is ordered open.
static func hold_entry(ship: CapitalShip) -> Dictionary:
	var open: bool = ship.poses.is_ordered_open()
	return {"label": "HOLD", "sub": "close it" if open else "open it",
			"detail": "The ship can fly and jump again once it is shut" if open else "Opens once the ship lies still; open, it cannot fly or jump",
			"payload": payload(ship, HOLD, HOLD_CLOSE if open else HOLD_OPEN)}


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


## The entry that opens `ship`'s jump point or, with it open, the page that goes through it or closes it.
static func jump_entry(ship: CapitalShip, jump: Dictionary) -> Dictionary:
	var out: Dictionary = {"label": "JUMP POINT", "sub": "open it", "detail": "Calls your wings and allies, opens ahead of the bow for 20 to 30 s and flies in",
			"payload": payload(ship, JUMP, JUMP_OPEN)}
	if bool(jump.get("called", false)):
		out.erase("payload")
		out.merge({"sub": "called", "detail": "It opens once those that follow are close",
				"page": {"title": "JUMP POINT", "entries": called_ring(ship, jump)}}, true)
	elif float(jump.get("open_s", -1.0)) >= 0.0:
		out.erase("payload")
		out.merge({"sub": "open %.0f s" % ceilf(jump["open_s"]), "detail": "Go through it, or close it",
				"page": {"title": "JUMP POINT", "entries": jump_ring(ship, jump)}}, true)
	elif float(jump.get("drive_s", 0.0)) > 0.0:
		out.merge({"sub": "drive %.0f s" % ceilf(jump["drive_s"]), "detail": "The jump drive is charging"}, true)
	return out


## The page while the ship waits for those that follow it.
static func called_ring(ship: CapitalShip, jump: Dictionary) -> Array[Dictionary]:
	return [{"label": "OPEN NOW", "sub": crew_text(jump), "detail": "Opens it and flies in; those close enough follow", "payload": payload(ship, JUMP, JUMP_OPEN)},
			{"label": "CALL IT OFF", "sub": "", "detail": "The wings get their orders back; the drive keeps its charge", "payload": payload(ship, JUMP, JUMP_CLOSE)}]


## The open point's page. You may also fly in by hand.
static func jump_ring(ship: CapitalShip, jump: Dictionary) -> Array[Dictionary]:
	return [{"label": "GO THROUGH", "sub": crew_text(jump), "detail": "Flies in now; the fighters close enough follow", "payload": payload(ship, JUMP, JUMP_GO)},
			{"label": "CLOSE IT", "sub": "", "detail": "The wings get their orders back; the drive needs %.0f s again" % float(jump["recharge_s"]),
			"payload": payload(ship, JUMP, JUMP_CLOSE)}]


## How the fighters stand for the jump, in a few words: those out, close enough or on their way home.
static func crew_text(jump: Dictionary) -> String:
	var crew: Vector2i = jump["crew"]
	var allies: int = jump.get("allies", 0)
	var with_us: String = ", %d allies" % allies if allies > 1 else ", 1 ally" if allies == 1 else ""
	if crew.y == 0:
		return "all aboard" + with_us
	return ("%d coming home" % crew.y if bool(jump["docking"]) else "%d of %d formed up" % [crew.x, crew.y]) + with_us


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
	return {"label": str(page["title"]), "sub": str(page.get("sub", "your target")), "color": Factions.FRIENDLY_COLOR, "page": page}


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
