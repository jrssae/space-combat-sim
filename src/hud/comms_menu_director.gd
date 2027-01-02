class_name CommsMenuDirector
extends RadialMenuDirector
## Runs the comms menu in flight (architecture §18.22, M5-T46): a thin node around the pure `CommsMenu` and a `RadialMenuView`,
## the same ring, side and focus pull as the target menu. D-pad Right opens it and pauses the game; the pad then belongs to
## the menu (`InputAdapter.sample_radial`) until an order is sent (the stick and A, or the D-pad or a numbered key by the entry's
## place, M8-T24), B backs out of the first ring, the comms key (F) again closes it, or Start hands over to the pause menu. The order is given once the game runs again, through the call keys 1-4 make. Closed,
## it does nothing per tick: `Main` only calls `step` while it is open.
##
## Console: provider `comms_menu`, command `commsmenu open|pick <entry>|highlight <entry>|back|close`.

## The refusal to a player who leads no wing (another hull, or a fighter in none) and has nothing else to order.
const NO_WING: String = "no wing to order: only a Starfury or a Thunderbolt in a wing leads one"
## The first ring's title while Babylon 5 is the target (M8-T34); an allied capital's is its name (M10-T77).
const STATION_TITLE: String = "BABYLON 5"
## The first ring's title when there is a wing to ask for and none to order.
const CALL_TITLE: String = "CALL"

var menu: CommsMenu = CommsMenu.new()


func _ready() -> void:
	menu.set_root_page("WING ORDERS", CommsMenu.wing_orders())
	_start("comms menu", "to give orders from", menu)
	_register_console({
		&"page": {"get": menu.page_title, "doc": "The title of the ring showing"},
		&"highlight": {"get": func() -> String: return str(menu.radial.highlighted().get("label", "none")),
				"doc": "The entry the stick points at"},
		&"picks": {"get": menu.picks, "doc": "Entries selected so far"},
		&"last_pick": {"get": func() -> String: return last_pick if not last_pick.is_empty() else "none", "doc": "The last order sent"},
	}, "attack, form on me, engage, cover me, dock, form up, hold position; with Babylon 5 targeted its commands, M8-T34: "
			+ "launch wing, recall, defense grid, fire support, shelter, sitrep; with an allied capital targeted its orders, M10-T77: attack, "
			+ "launch wing, recall, escort, hold position, jump out, sitrep; in a capital you fly Your ship: turrets, then on my target, "
			+ "cease fire, at will, wings, then all wings or one by its name and number, then its order, jump point (open it; open, then go through or close it), mines, and the selected station or ally by its name")


## Opens the menu and pauses the game. Returns "" or why it did not open.
func open() -> String:
	var why: String = why_not()
	if why.is_empty():
		why = _set_root()
		if not why.is_empty() and services.own_ship != null and services.own_ship.has_orders():
			services.own_ship.say_nothing_to_order()
	if not why.is_empty():
		return why
	menu.open()
	if not menu.is_open():
		return "the comms menu has no entries"
	_take_over()
	return ""


## The names of the entries on the way to the one that carries `payload`, as the menu would open now; empty while it is on none of its rings.
func path_to(payload: Variant) -> PackedStringArray:
	return menu.path_to(payload) if not menu.is_open() and _set_root().is_empty() else PackedStringArray()


# Fills the first ring for the pilot as they are now. Returns "" or why there is nothing to order.
func _set_root() -> String:
	# A flown capital's ring is its own ship's (Q207), the selected station or ally one entry of it. In any other ship that
	# station's or ally's page comes first; otherwise the wing orders, DOCK only while a wingman has its home dock in range (M8-T06).
	# In free flight Babylon 5 is an entry of every ring but a selected ship's.
	var first: Dictionary = _selected_page()
	var on_call: bool = services.station_commands != null and services.station_commands.on_call()
	if services.own_ship != null and services.own_ship.has_orders():
		first = services.own_ship.page(first if not first.is_empty() or not on_call else _station_page())
		if first.is_empty():
			return NO_WING
	if not first.is_empty():
		var entries: Array[Dictionary] = []
		entries.assign(first["entries"])
		menu.set_root_page(str(first["title"]), entries)
	else:
		var wing: Wing = services.wings.player_wing() if services.wings != null else null
		if wing == null and services.wings != null and not on_call:
			return NO_WING
		if on_call and (wing == null or not wing.members().any(WingDirector.is_in_play)):
			_offer_a_wing()
		else:
			var orders: Array[Dictionary] = CommsMenu.wing_orders(services.docking != null and services.docking.order_available(),
					services.ship.targeting.selected_id() != 0)
			if on_call:
				var more: Dictionary = services.station_commands.launch_entry()
				var fits: bool = orders.size() < CommsMenu.MAX_SLOTS - 1  # with DOCK it does not: it comes first of the station's
				if not more.is_empty() and fits:
					orders.append(more)
				orders.append(_station_entry({} if fits else more))
			menu.set_root_page("WING ORDERS", orders)
	return ""


# The ring of a pilot in free flight with nobody to order: their own wing to launch, and Babylon 5; with no wing of their own, its commands.
func _offer_a_wing() -> void:
	var launch: Dictionary = services.station_commands.launch_entry()
	if launch.is_empty():
		menu.set_root_page(STATION_TITLE, services.station_commands.current_page())
	else:
		menu.set_root_page(CALL_TITLE, [launch, _station_entry()] as Array[Dictionary])


func _station_entry(first: Dictionary = {}) -> Dictionary:
	return {"label": STATION_TITLE, "sub": "commands", "page": _station_page(first)}


# Babylon 5's commands, after the entry `first` if there is one.
func _station_page(first: Dictionary = {}) -> Dictionary:
	var entries: Array[Dictionary] = services.station_commands.current_page()
	if not first.is_empty():
		entries.push_front(first)
	return {"title": STATION_TITLE, "sub": "commands", "entries": entries}


# The orders page of the selected target, `{title, entries}`: Babylon 5's commands (M8-T34) or an allied capital's (M10-T77);
# {} for any other.
func _selected_page() -> Dictionary:
	if services.station_commands != null and services.station_commands.targeted():
		return {"title": STATION_TITLE, "entries": services.station_commands.current_page()}
	if services.capital_orders != null and services.capital_orders.targeted():
		return {"title": services.capital_orders.title(), "entries": services.capital_orders.current_page()}
	return {}


func _step_page(ui: UiCommand, delta: float) -> void:
	if not services.player_alive or services.controls_locked() or services.camera_rig.is_playing_shot():
		close()  # a script took the controls (D55) or the pilot is gone
	elif ui.comms_open:
		close()  # the key that opened it closes it
	else:
		super(ui, delta)


func _show_page() -> void:
	view.pointer = Vector2.ZERO
	super()


func _hint() -> String:
	return _hint_line("OPEN" if menu.radial.highlighted().get("page") is Dictionary else "SEND", "CLOSE" if menu.page_count() <= 1 else "BACK")


# An order goes to the wing as keys 1-4 give it; other payloads are a mission's to read from `last_pick`.
func _carry_out(picked: Dictionary) -> void:
	last_pick = str(picked.get("label", ""))
	if StationCommands.is_payload(picked.get("payload")) and services.station_commands != null:
		services.station_commands.run_payload(picked["payload"] as String)  # Control answers; any pilot may ask
	elif CapitalOrders.is_payload(picked.get("payload")) and services.capital_orders != null:
		services.capital_orders.run_payload(picked["payload"] as String)  # its captain answers
	elif (CapitalPage.is_payload(picked.get("payload")) or OwnGunPods.is_payload(picked.get("payload"))) and services.own_ship != null and services.player_alive:
		services.own_ship.run_payload(picked["payload"] as String)
	elif picked.get("payload") is int and services.player_alive:
		services.wings.give_order(picked["payload"] as AiContext.Order)
	elif picked.get("payload") is StringName and picked["payload"] == CommsMenu.PAYLOAD_DOCK and services.player_alive:
		services.docking.order_wing()


func _describe() -> ConsoleResult:
	if not menu.is_open():
		return ConsoleResult.line("comms menu closed (%s); last order %s" % [menu.closed_by(), last_pick if not last_pick.is_empty() else "none"])
	return ConsoleResult.line("comms menu: %s: %s" % [menu.page_title(), ", ".join(_console_entries())])
