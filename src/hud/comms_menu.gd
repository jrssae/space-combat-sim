class_name CommsMenu
extends RadialMenuPages
## The in-flight comms menu's pages on a `RadialMenu` (architecture §18.22, M5-T46), pure. The first ring is the wing orders; an
## entry that carries a `page` opens that ring over it (a mission's replies, sub-orders), and B goes back down the stack.
## `select` returns the entry a pilot confirmed and closes the menu; the owner acts on it once the game runs again. Each ring has
## one slice per entry (D90, M8-T24).
##
## An entry is `{label, sub?, color?, payload?, empty?, off?, page?: {title, entries}}`; one that is `empty` shows dimmed, one that is `off`
## cannot be selected.

const HEADING: String = "COMMS"
## The most an entry ring holds before the labels get cramped.
const MAX_SLOTS: int = 8
const COLOR: Color = Color(0.45, 0.85, 1.0)

var _root_title: String = ""
var _root_entries: Array[Dictionary] = []


## What the DOCK entry carries (M8-T06): not an `AiContext.Order`, the wing's damaged ships go to the docking bay.
const PAYLOAD_DOCK: StringName = &"dock"

## The wing orders page in the order of their keys (payload an `AiContext.Order`): the four of keys 1-4 first, so the D-pad's
## up, right, down and left give them as keys 1-4 do; then DOCK (key 6, M8-T06) and the hold-fire orders (keys 7 and 8, M8-T19).
## DOCK is left out while no wingman has its home dock in range (`dock` false): the order cannot be given then. ATTACK is empty while the
## pilot has no target.
static func wing_orders(dock: bool = true, target: bool = true) -> Array[Dictionary]:
	var orders: Array[Dictionary] = [
		{"label": "ATTACK", "sub": "my target" if target else "no target", "payload": AiContext.Order.ATTACK_MY_TARGET, "empty": not target},
		{"label": "FORM ON ME", "sub": "", "payload": AiContext.Order.FORM_ON_ME},
		{"label": "ENGAGE", "sub": "at will", "payload": AiContext.Order.ENGAGE_AT_WILL},
		{"label": "COVER ME", "sub": "", "payload": AiContext.Order.COVER_ME},
	]
	if dock:
		orders.append({"label": "DOCK", "sub": "for repair", "payload": PAYLOAD_DOCK})
	orders.append({"label": "FORM UP", "sub": "hold fire", "payload": AiContext.Order.FORM_HOLD_FIRE})
	orders.append({"label": "HOLD POSITION", "sub": "hold fire", "payload": AiContext.Order.HOLD_POSITION})
	return orders


## What the entry of wing order `order` is called.
static func order_name(order: AiContext.Order) -> String:
	for entry: Dictionary in wing_orders():
		if entry["payload"] is int and int(entry["payload"]) == order:
			return entry["label"]
	return ""


## The names of the entries to pick, from the first ring on, to reach the one that carries `payload` (a wing order, a station's command);
## empty when none does.
func path_to(payload: Variant) -> PackedStringArray:
	return path_in(_root_entries, payload)


## `path_to` among `entries`.
static func path_in(entries: Array, payload: Variant) -> PackedStringArray:
	for entry: Dictionary in entries:
		if typeof(entry.get("payload")) == typeof(payload) and entry["payload"] == payload:
			return PackedStringArray([entry["label"]])
		var page: Variant = entry.get("page")
		if page is Dictionary:
			var rest: PackedStringArray = path_in((page as Dictionary).get("entries", []) as Array, payload)
			if not rest.is_empty():
				return PackedStringArray([entry["label"]]) + rest
	return PackedStringArray()


## Sets the first ring's title and entries (shown by the next `open`).
func set_root_page(title: String, entries: Array[Dictionary]) -> void:
	_root_title = title
	_root_entries = entries


## Opens on the first ring.
func open() -> void:
	if _root_entries.is_empty():
		return
	radial.open(_root_title, _slots(_root_title, _root_entries), COLOR)


## Puts a ring over the current one while the menu is open.
func push_page(title: String, entries: Array[Dictionary]) -> void:
	radial.push(title, _slots(title, entries), COLOR)


## A: opens the highlighted entry's page and returns {}, or closes the menu and returns the entry (empty when none is lit).
func select() -> Dictionary:
	if bool(radial.highlighted().get("off", false)):
		return {}
	var entry: Dictionary = radial.select()
	if entry.is_empty():
		return entry
	var page: Variant = entry.get("page")
	if page is Dictionary:
		push_page(str((page as Dictionary).get("title", "")), _entries_of(page as Dictionary))
		return {}
	radial.close(&"pick")
	return entry


## How many rings are stacked (0 closed).
func page_count() -> int:
	return radial.depth()


func page_title() -> String:
	return radial.title()


func picks() -> int:
	return radial.picks


func closed_by() -> StringName:
	return radial.closed_by


func _entries_of(page: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	out.assign(page.get("entries", []))
	return out


func _slots(title: String, entries: Array[Dictionary]) -> Array[Dictionary]:
	var present: Array[Dictionary] = RadialMenu.fitted(entries)
	if present.size() > MAX_SLOTS:
		push_warning("CommsMenu: page '%s' has %d entries; only the first %d show" % [title, present.size(), MAX_SLOTS])
	return present.slice(0, MAX_SLOTS)
