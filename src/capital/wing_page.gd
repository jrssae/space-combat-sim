class_name WingPage
extends RefCounted
## The comms menu's rings for the wings of a carrier whose systems the player commands (Q207), pure but for `states`, which reads
## the ship: every wing at once or one of them, then the order. A wing aboard gets the orders that launch it. An entry's payload
## is `CapitalPage`'s, with the wing's index after the order.

const Order = CarrierWing.Order
## The index that means every wing, and the order that launches those aboard.
const ALL: int = -1
const LAUNCH: int = -1
const NAMES: Dictionary[Order, String] = {Order.ATTACK: "ATTACK", Order.FORM_UP: "FORM UP", Order.AT_WILL: "AT WILL",
		Order.DEFEND: "DEFEND SHIP", Order.RECALL: "RECALL"}
## A wing out, in ring order: the first four are places 1 to 4, as on the wing keys. A wing aboard: the safe order first.
const OUT_RING: Array[Order] = [Order.ATTACK, Order.FORM_UP, Order.AT_WILL, Order.DEFEND, Order.RECALL]
const LAUNCH_RING: Array[Order] = [Order.DEFEND, Order.ATTACK, Order.AT_WILL]
const DETAILS: Dictionary[Order, String] = {
	Order.ATTACK: "Follows the target you select; with none it defends the ship",
	Order.FORM_UP: "Breaks off and flies in formation beside the ship",
	Order.AT_WILL: "Attacks any hostile it sees",
	Order.DEFEND: "Attacks hostiles near the ship and comes back",
	Order.RECALL: "Comes home and docks",
}
## The words for a ship's own pieces (`JoinedPieces`), which leave its hull and join it again rather than launch and dock.
const PART: String = "SEPARATE"
const PIECES: String = "LOWER SHIPS"
const JOIN: String = "JOIN AGAIN"


## How `ship`'s wings stand, one for each that has or had fighters: `CarrierWings.state` with its `index`, the `full` strength and,
## under FORM UP, how many have `formed` up. Empty for a ship with no wings to order.
static func states(ship: CapitalShip) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var racks: WarshipRacks = WarshipRacks.of(ship)
	if racks != null:
		return racks.states()
	if ship == null or ship.hangar == null:
		return out
	var wings: CarrierWings = ship.hangar.wings
	for w: CarrierWing in wings.list:
		var state: Dictionary = wings.state(w.index)
		# A wing just docked is neither out nor counted aboard until the hangar's next decision: its recall still reads to the end.
		if int(state["left"]) + int(state["lost"]) == 0 and (state["recalled"] as Vector2i).y == 0:
			continue
		state["index"] = w.index
		state["full"] = int(ship.hangar.options["wings"][w.index])
		if w.order == Order.FORM_UP:
			state["formed"] = wings.formed_of(w)
		out.append(state)
	return out


## Gives `ship`'s wing `index` `order`: `{ok, line}`.
static func give(ship: CapitalShip, index: int, order: Order) -> Dictionary:
	var racks: WarshipRacks = WarshipRacks.of(ship)
	return racks.give(order, 0, index) if racks != null else ship.hangar.wings.give(index, order)


## Launches what `ship`'s wing `index` has ready aboard. Returns how many.
static func launch(ship: CapitalShip, index: int) -> int:
	var racks: WarshipRacks = WarshipRacks.of(ship)
	return racks.launch(-1, index) if racks != null else ship.hangar.wings.launch(index)


## Whether these are the pieces of a ship that comes apart.
static func is_pieces(of: Array[Dictionary]) -> bool:
	return of.size() == 1 and bool(of[0].get("joined", false))


## Whether a wing has fighters out or on their way out.
static func is_out(state: Dictionary) -> bool:
	return int(state["out"]) + int(state["launching"]) > 0


static func is_lost(state: Dictionary) -> bool:
	return int(state["left"]) == 0


## The order a wing out is under, `null` for one aboard.
static func order_of(state: Dictionary) -> Variant:
	return CarrierWing.order_from(str(state["order"])) as Order if is_out(state) else null


## The WINGS entry of `ship`'s first ring, {} with no wing left. A hull with one wing opens that wing's orders at once.
static func entry(ship: CapitalShip, wings: Array[Dictionary], target: String) -> Dictionary:
	var left: Array[Dictionary] = wings.filter(func(w: Dictionary) -> bool: return not is_lost(w))
	if left.is_empty():
		return {}
	if is_pieces(left):
		return {"label": PIECES if is_out(left[0]) else PART, "sub": _doing(left[0]), "detail": "The ship comes apart, and joins again",
				"page": orders(ship, left[0]["index"], left, target)}
	if wings.size() == 1:
		return {"label": "WINGS", "sub": _doing(left[0]), "detail": "Orders for your fighters", "page": orders(ship, left[0]["index"], left, target)}
	return {"label": "WINGS", "sub": _out_line(left), "detail": "Orders for your fighters",
			"page": {"title": "WINGS", "entries": ring(ship, left, target)}}


## Every wing at once, then each of `left` by its callsign. Those past a full ring stand behind MORE.
static func ring(ship: CapitalShip, left: Array[Dictionary], target: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = [{"label": all_name(left), "sub": _out_line(left), "detail": "One order for all of them",
			"page": orders(ship, ALL, left, target)}]
	for w: Dictionary in left:
		out.append({"label": label_of(w), "sub": _doing(w), "detail": "%d of %d out" % [w["out"], w["left"]],
				"page": orders(ship, w["index"], [w] as Array[Dictionary], target)})
	return folded(out)


## What every wing at once is called while the wings `left` stand as they do: an order goes to those out, or to all with none out.
static func all_name(left: Array[Dictionary]) -> String:
	return "ALL LAUNCHED WINGS" if left.any(is_out) and not left.all(is_out) else "ALL WINGS"


## A wing's name on the ring and the HUD; the pieces of a ship that comes apart are no wing.
static func label_of(state: Dictionary) -> String:
	var callsign: String = str(state["callsign"]).to_upper()
	return callsign if bool(state.get("joined", false)) else "%s WING" % callsign


## The page of orders for wing `index` (ALL: all of them), standing as `of`: `{title, entries}`. With any out the orders go to those, with
## LAUNCH while fighters aboard are ready, a wing's own that docked before the others too; with none out each order launches.
static func orders(ship: CapitalShip, index: int, of: Array[Dictionary], target: String) -> Dictionary:
	var title: String = PIECES if is_pieces(of) else all_name(of) if index == ALL else "%s WING" % str(of[0]["callsign"]).to_upper()
	var out: Array[Dictionary] = of.filter(is_out)
	var entries: Array[Dictionary] = []
	if out.is_empty():
		for order: Order in LAUNCH_RING:
			entries.append(_order_entry(ship, index, order, "part" if is_pieces(of) else "launch", target))
		return {"title": PART if is_pieces(of) else "LAUNCH %s" % title, "entries": entries}
	for order: Order in OUT_RING:
		var now: bool = out.all(func(w: Dictionary) -> bool: return order_of(w) == order)
		entries.append(_order_entry(ship, index, order, "now" if now else "", target))
		if order == Order.RECALL and is_pieces(of):
			entries[-1].merge({"label": JOIN, "detail": "They come back and are part of the ship again"}, true)
	var ready: int = 0
	for w: Dictionary in of:
		ready += int(w["ready"])
	if ready > 0 and is_pieces(of):
		entries.append({"label": PART, "sub": "%d joined" % ready, "detail": "The other one leaves the ship too",
				"payload": CapitalPage.payload(ship, CapitalPage.WINGS, LAUNCH, index)})
	elif ready > 0:
		entries.append({"label": "LAUNCH", "sub": "%d aboard" % ready, "detail": "They launch to join their wing" if index != ALL else "They launch to defend the ship",
				"payload": CapitalPage.payload(ship, CapitalPage.WINGS, LAUNCH, index)})
	return {"title": title, "entries": entries}


static func _order_entry(ship: CapitalShip, index: int, order: Order, sub: String, target: String) -> Dictionary:
	var detail: String = DETAILS[order]
	if order == Order.ATTACK and target.is_empty():
		sub = "now: none selected" if sub == "now" else "none selected"
	elif order == Order.ATTACK:
		detail = "%s; with none selected it defends the ship" % target
	return {"label": NAMES[order], "sub": sub, "detail": detail, "payload": CapitalPage.payload(ship, CapitalPage.WINGS, order, index)}


static func _out_line(left: Array[Dictionary]) -> String:
	if not all_recalled_text(left).is_empty():
		return all_recalled_text(left).to_lower()
	return "%d of %d out" % [left.filter(is_out).size(), left.size()]


## How many of a recalled wing are home, "RECALLED 3 OF 11"; "" for one that is not recalled.
static func recalled_text(state: Dictionary) -> String:
	return RecallCount.text(state.get("recalled", Vector2i.ZERO), bool(state.get("joined", false)))


## The same for several wings together.
static func all_recalled_text(wings: Array[Dictionary]) -> String:
	return RecallCount.text(RecallCount.sum(wings.map(func(w: Dictionary) -> Vector2i: return w.get("recalled", Vector2i.ZERO))))


# What a wing is doing, for the line under its name.
static func _doing(state: Dictionary) -> String:
	var pieces: bool = bool(state.get("joined", false))
	if not recalled_text(state).is_empty():
		return recalled_text(state).to_lower()
	if not is_out(state):
		return "joined" if pieces else "aboard"
	if bool(state.get("blocked", false)):
		return "holding, lane blocked"
	if int(state["launching"]) > 0:
		return "parting" if pieces else "launching"
	return JOIN.to_lower() if pieces and order_of(state) == Order.RECALL else NAMES[order_of(state)].to_lower()


## `entries` on one ring, those past its last place but one on rings of their own behind MORE.
static func folded(entries: Array[Dictionary]) -> Array[Dictionary]:
	if entries.size() <= CommsMenu.MAX_SLOTS:
		return entries
	var out: Array[Dictionary] = entries.slice(0, CommsMenu.MAX_SLOTS - 1)
	var rest: Array[Dictionary] = entries.slice(CommsMenu.MAX_SLOTS - 1)
	out.append({"label": "MORE", "sub": "%d wings" % rest.size(), "detail": "The other wings", "page": {"title": "WINGS", "entries": folded(rest)}})
	return out
