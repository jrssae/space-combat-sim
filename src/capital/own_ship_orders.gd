class_name OwnShipOrders
extends Node
## The orders the player gives the capital they fly (Q207): the comms menu opens on "Your ship" with what the hull has
## (`CapitalPage`), and the selected station or ally as one more entry. Main's child; the turrets' orders are `TurretOrders`'.
## An order ends with another, a change of ship or a respawn.
##
## Console: command `shipcmd`, provider `own_ship`.

const PROVIDER: StringName = &"own_ship"
const SYSTEMS: Array[StringName] = [&"turrets"]
const TURRET_WORDS: Dictionary[String, TurretOrders.Order] = {"target": TurretOrders.Order.MY_TARGET,
		"cease": TurretOrders.Order.CEASE_FIRE, "will": TurretOrders.Order.AT_WILL}
const NOTHING: String = "nothing to order on this ship"
const NOTICE_S: float = 3.0

var services: GameServices = null
var turrets: TurretOrders = TurretOrders.new()

var _notice_left_s: float = 0.0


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
	var entries: Array[Dictionary] = CapitalPage.systems(ship, turrets.order_of(ship), _target_name())
	if entries.is_empty():
		return selected
	if not selected.is_empty():
		entries.append(CapitalPage.guest(selected))
	return {"title": "YOUR SHIP   %s" % (services.ship as FlownCapital).ship_name, "entries": entries}


## Says on the HUD for a moment that this hull has nothing to order.
func say_nothing_to_order() -> void:
	_notice_left_s = NOTICE_S


func notice_text() -> String:
	return NOTHING.to_upper() if _notice_left_s > 0.0 else ""


## Carries out an entry's payload (`CapitalPage`).
func run_payload(payload: String) -> void:
	var order: Dictionary = CapitalPage.read(payload)
	if not order.is_empty() and str(order["system"]) == CapitalPage.TURRETS:
		turrets.give(order["ship"], order["order"], target())


## A respawn: the ship is as new, its orders gone.
func forget() -> void:
	if flown() != null:
		turrets.forget(flown())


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
		&"target": {"get": func() -> String: return _target_name() if not _target_name().is_empty() else "none",
				"doc": "The hostile selected, and the part picked on it, that on my target goes for; with none they fire at will"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"shipcmd",
			"Orders for the capital you fly, as the comms menu's Your ship gives them: turrets target (the hostile you select), "
			+ "turrets cease (they track but hold their fire; interceptors stay on), turrets will (each picks its own)",
			[ConsoleArg.enum_required(&"system", SYSTEMS), ConsoleArg.string_optional(&"order", "").with_suggestions(
					func() -> PackedStringArray: return PackedStringArray(TURRET_WORDS.keys()))]),
			_cmd, self)


func _cmd(args: Dictionary) -> ConsoleResult:
	var word: String = String(args[&"order"]).strip_edges().to_lower()
	if not TURRET_WORDS.has(word):
		return ConsoleResult.failure("shipcmd turrets <%s>" % "|".join(PackedStringArray(TURRET_WORDS.keys())))
	if flown() == null:
		return ConsoleResult.failure("you are not flying a capital")
	if TurretOrders.weapons_of(flown()) == 0:
		return ConsoleResult.failure("this ship has no turrets")
	turrets.give(flown(), TURRET_WORDS[word], target())
	return ConsoleResult.line("turrets: %s" % TurretOrders.NAMES[turrets.order_of(flown())])
