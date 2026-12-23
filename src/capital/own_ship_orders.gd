class_name OwnShipOrders
extends Node
## The orders the player gives the capital they fly (Q207): the comms menu opens on "Your ship" with what the hull has
## (`CapitalPage`), and the selected station or ally as one more entry. Main's child; the turrets' orders are `TurretOrders`'.
## An order ends with another, a change of ship or a respawn, but the mines laid stay as they are. The HUD's top left shows what
## the ship is doing (`CapitalStatus`), and a line confirms each order.
##
## Console: command `shipcmd`, provider `own_ship`.

const PROVIDER: StringName = &"own_ship"
const SYSTEMS: Array[StringName] = [&"turrets", &"mines", &"status"]
const TURRET_WORDS: Dictionary[String, TurretOrders.Order] = {"target": TurretOrders.Order.MY_TARGET,
		"cease": TurretOrders.Order.CEASE_FIRE, "will": TurretOrders.Order.AT_WILL}
const MINE_WORDS: Dictionary[String, bool] = {"safe": true, "live": false}
const NOTHING: String = "nothing to order on this ship"
const NOTICE_S: float = 3.0
## The HUD's rows are read again this often, and at once after an order: a turret changes its target no faster.
const STATUS_EVERY_S: float = 0.2

var services: GameServices = null
var turrets: TurretOrders = TurretOrders.new()

## Times the rows were read from the weapons (tests).
var status_reads: int = 0

var _notice: String = ""
var _notice_left_s: float = 0.0
var _status: Array[Dictionary] = []
var _status_of: int = 0
var _status_at_s: float = -INF


func _ready() -> void:
	name = "OwnShipOrders"
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	_notice_left_s = maxf(_notice_left_s - delta, 0.0)
	turrets.step(target())


## The capital the player flies, null in any other ship.
func flown() -> CapitalShip:
	var seat: FlownCapital = services.ship as FlownCapital if services != null and is_instance_valid(services.ship) else null
	return seat.capital if seat != null and is_instance_valid(seat.capital) else null


## The hostile the player has selected, as `CapitalOrders.player_target` gives it; {} for none, or for a drifting hulk.
func target() -> Dictionary:
	if services == null or services.capital_orders == null:
		return {}
	var found: Dictionary = services.capital_orders.player_target()
	var body := instance_from_id(int(found["body"])) as CapitalShip if not found.is_empty() else null
	return {} if body != null and body.is_hulk() else found


## The first ring for the capital flown, `{title, entries}`: its own systems, then `selected`, the selected station's or ally's
## page ({} for none). A hull with nothing of its own to order opens that page itself, or gives {} with none selected.
func page(selected: Dictionary) -> Dictionary:
	var ship: CapitalShip = flown()
	var entries: Array[Dictionary] = CapitalPage.systems(ship, turrets.order_of(ship), _target_name(), MineLayers.standing(ship))
	if entries.is_empty():
		return selected
	if not selected.is_empty():
		entries.append(CapitalPage.guest(selected))
	return {"title": "YOUR SHIP   %s" % (services.ship as FlownCapital).ship_name, "entries": entries}


## The HUD's rows for the capital flown (`CapitalStatus.rows`), none in any other ship.
func hud_rows() -> Array[Dictionary]:
	var ship: CapitalShip = flown()
	if ship == null:
		return []
	var now_s: float = SimClock.now()
	if ship.get_instance_id() != _status_of or absf(now_s - _status_at_s) >= STATUS_EVERY_S:
		_status = CapitalStatus.rows(CapitalStatus.counts(ship), turrets.order_of(ship), not target().is_empty(), MineLayers.standing(ship))
		_status_of = ship.get_instance_id()
		_status_at_s = now_s
		status_reads += 1
	return _status


## Says on the HUD for a moment that this hull has nothing to order.
func say_nothing_to_order() -> void:
	_say(NOTHING)


## What the HUD says for a moment after an order, "" for nothing.
func notice_text() -> String:
	return _notice if _notice_left_s > 0.0 else ""


## Carries out an entry's payload (`CapitalPage`).
func run_payload(payload: String) -> void:
	var order: Dictionary = CapitalPage.read(payload)
	match str(order.get("system", "")):
		CapitalPage.TURRETS:
			_order_turrets(order["ship"], order["order"])
		CapitalPage.MINES:
			_order_mines(order["ship"], int(order["order"]) == CapitalPage.MINES_SAFE)


## A respawn: the ship is as new, its orders gone; the mines it laid stay as they are.
func forget() -> void:
	_status_at_s = -INF
	if flown() != null:
		turrets.forget(flown())
		MineLayers.forget_safe(flown())


func _order_turrets(ship: CapitalShip, order: TurretOrders.Order) -> void:
	turrets.give(ship, order, target())
	_status_at_s = -INF
	match order:
		TurretOrders.Order.CEASE_FIRE:
			_say("turrets: holding fire")
		TurretOrders.Order.MY_TARGET when not target().is_empty():
			_say("turrets: on %s" % _target_name())
		TurretOrders.Order.MY_TARGET:
			_say("turrets: no hostile selected, firing at will")
		_:
			_say("turrets: firing at will")


func _order_mines(ship: CapitalShip, safe: bool) -> void:
	MineLayers.make_safe(ship, safe)
	_status_at_s = -INF
	var laid: int = CapitalStatus.mines_laid(MineLayers.standing(ship))
	var word: String = "safe" if safe else "live"
	_say("mines: %d made %s" % [laid, word] if laid > 0 else "mines: those you lay will be %s" % word)


func _say(text: String) -> void:
	_notice = text.to_upper()
	_notice_left_s = NOTICE_S


func _target_name() -> String:
	var found: Dictionary = target()
	return services.capital_orders.name_of(found) if not found.is_empty() else ""


# --- console -----------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"ship": {"get": func() -> String: return (services.ship as FlownCapital).ship_name if flown() != null else "none",
				"doc": "The capital the player flies"},
		&"turrets": {"get": func() -> String: return TurretOrders.NAMES[turrets.order_of(flown())] if flown() != null else "none",
				"doc": "The order its turrets are under: at will, on my target or cease fire"},
		&"turret_weapons": {"get": func() -> int: return TurretOrders.weapons_of(flown()) if flown() != null else 0,
				"doc": "Guns and beams that take it: all that fire by themselves but the interceptors"},
		&"mines": {"get": _mines_line, "doc": "The mines it laid: live, not live yet, made safe; and whether it lays them safe or live"},
		&"target": {"get": func() -> String: return _target_name() if not _target_name().is_empty() else "none",
				"doc": "The hostile selected, and the part picked on it, that on my target goes for; with none they fire at will"},
		&"status": {"get": func() -> String: return "; ".join(_status_lines()) if not hud_rows().is_empty() else "none",
				"doc": "The HUD's rows: what share of the turrets and interceptors works, the turrets' order "
				+ "and how many hold a target, the mines laid"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"shipcmd",
			"Orders for the capital you fly, as the comms menu's Your ship gives them: turrets target (the hostile you select), "
			+ "turrets cease (they track but hold their fire; interceptors stay on), turrets will (each picks its own); "
			+ "mines safe (all it laid and lays: no trigger, no homing, no fuse), mines live; status (the HUD's rows)",
			[ConsoleArg.enum_required(&"system", SYSTEMS), ConsoleArg.string_optional(&"order", "").with_suggestions(
					func() -> PackedStringArray: return PackedStringArray(TURRET_WORDS.keys() + MINE_WORDS.keys()))]),
			_cmd, self)


func _status_lines() -> PackedStringArray:
	return PackedStringArray(hud_rows().map(CapitalStatus.line))


func _mines_line() -> String:
	if not MineLayers.lays(flown()):
		return "none"
	var of_ship: PackedInt64Array = MineLayers.standing(flown())
	return "%d live, %d arming, %d safe; lays them %s" % [of_ship[MineLayers.Standing.LIVE], of_ship[MineLayers.Standing.ARMING],
			of_ship[MineLayers.Standing.SAFE], "safe" if of_ship[MineLayers.Standing.LAYS_SAFE] == 1 else "live"]


func _cmd(args: Dictionary) -> ConsoleResult:
	if StringName(args[&"system"]) == &"status":
		if hud_rows().is_empty():
			return ConsoleResult.failure("no capital with turrets or interceptors is flown")
		return ConsoleResult.line("\n".join(_status_lines()))
	var word: String = String(args[&"order"]).strip_edges().to_lower()
	if StringName(args[&"system"]) == &"mines":
		return _cmd_mines(word)
	if not TURRET_WORDS.has(word):
		return ConsoleResult.failure("shipcmd turrets <%s>" % "|".join(PackedStringArray(TURRET_WORDS.keys())))
	if flown() == null:
		return ConsoleResult.failure("you are not flying a capital")
	if TurretOrders.weapons_of(flown()) == 0:
		return ConsoleResult.failure("this ship has no turrets")
	_order_turrets(flown(), TURRET_WORDS[word])
	return ConsoleResult.line("turrets: %s" % TurretOrders.NAMES[turrets.order_of(flown())])


func _cmd_mines(word: String) -> ConsoleResult:
	if not MINE_WORDS.has(word):
		return ConsoleResult.failure("shipcmd mines <%s>" % "|".join(PackedStringArray(MINE_WORDS.keys())))
	if flown() == null:
		return ConsoleResult.failure("you are not flying a capital")
	if not MineLayers.lays(flown()):
		return ConsoleResult.failure("this ship lays no mines")
	_order_mines(flown(), MINE_WORDS[word])
	return ConsoleResult.line("mines: %s" % _mines_line())
