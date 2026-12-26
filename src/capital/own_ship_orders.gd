class_name OwnShipOrders
extends Node
## The orders the player gives the capital they fly (Q207): the comms menu opens on "Your ship" with what the hull has
## (`CapitalPage`), and the selected station or ally as one more entry. Main's child; the turrets' orders are `TurretOrders`'.
## The wings' orders go to the hangar's (`CarrierWings`), from the menu or the wing keys, the jump point's to `OwnJumpPoint`. An order ends with another, a change of
## ship or a respawn, but the mines laid stay as they are. The HUD's top left shows what
## the ship is doing (`CapitalStatus`), and a line confirms each order.
##
## Console: command `shipcmd`, provider `own_ship`.

const PROVIDER: StringName = &"own_ship"
const SYSTEMS: Array[StringName] = [&"turrets", &"wings", &"mines", &"jump", &"status"]
const TURRET_WORDS: Dictionary[String, TurretOrders.Order] = {"target": TurretOrders.Order.MY_TARGET,
		"cease": TurretOrders.Order.CEASE_FIRE, "will": TurretOrders.Order.AT_WILL}
const MINE_WORDS: Dictionary[String, bool] = {"safe": true, "live": false}
const JUMP_WORDS: Dictionary[String, int] = {"open": CapitalPage.JUMP_OPEN, "go": CapitalPage.JUMP_GO, "close": CapitalPage.JUMP_CLOSE}
const CALLED_LINE: String = "called, it opens when those that follow are close"
const JUMP_LINES: Dictionary[int, String] = {CapitalPage.JUMP_OPEN: "opening, going in", CapitalPage.JUMP_GO: "going through",
		CapitalPage.JUMP_CLOSE: "closing"}
const LAUNCH_WORD: String = "launch"
const NOTHING: String = "nothing to order on this ship"
const NOTICE_S: float = 3.0
## The HUD's rows are read again this often, and at once after an order: a turret changes its target no faster.
const STATUS_EVERY_S: float = 0.2

var services: GameServices = null
var turrets: TurretOrders = TurretOrders.new()
## The ship's own jump point.
var jump: OwnJumpPoint = OwnJumpPoint.new()

## Times the rows were read from the weapons (tests).
var status_reads: int = 0

var _notice: String = ""
var _notice_left_s: float = 0.0
var _status: Array[Dictionary] = []
var _status_of: int = 0
var _status_at_s: float = -INF


func _ready() -> void:
	name = "OwnShipOrders"
	jump.services = services
	jump.said.connect(_say)
	add_child(jump)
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
	var entries: Array[Dictionary] = CapitalPage.systems(ship, turrets.order_of(ship), _target_name(), MineLayers.standing(ship),
			WingPage.states(ship), _wing_target(), jump.state())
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
	var gun: MainGun = MainGun.of(ship)
	var fills: bool = gun != null and gun.hold > 0.0  # over sooner than the rows are read again
	if fills or ship.get_instance_id() != _status_of or absf(now_s - _status_at_s) >= STATUS_EVERY_S:
		var hostile: Dictionary = target()
		var marker: Targetable = hostile.get("marker")
		var locked: bool = marker == null or TargetMenuFacts.is_locked(ship.get_instance_id(), marker.get_instance_id())
		_status = CapitalStatus.rows(CapitalStatus.counts(ship), turrets.order_of(ship), not hostile.is_empty(), MineLayers.standing(ship),
				WingPage.states(ship), jump.state(), locked, _main_gun_state(ship), _collapser_state(ship),
				TurretOrders.one_weapon(ship))
		_status_of = ship.get_instance_id()
		_status_at_s = now_s
		status_reads += 1
	return _status


func _main_gun_state(ship: CapitalShip) -> Dictionary:
	var gun: MainGun = MainGun.of(ship)
	return gun.state() if gun != null else {}


func _collapser_state(ship: CapitalShip) -> Dictionary:
	var collapser: JumpCollapser = JumpCollapser.of(services.world)
	if collapser != null and ship.pilot != null and ship.pilot.weapons.mode == FlownWeapons.Mode.COLLAPSER:
		return CollapserAim.look(collapser, ship, ship.pilot.selected_body())
	return collapser.recharge_state(ship) if collapser != null else {}


## The line that stands over all others in a capital with a gun that takes all its power: how long until the power is back, that the gun is
## set off, and while it is chosen how to and what its shot costs. "" for none of them.
func power_text() -> String:
	var ship: CapitalShip = flown()
	var gun: MainGun = MainGun.of(ship)
	if gun == null:
		return ""
	var left_s: float = gun.left_s()
	if left_s > 0.0:
		return "NO POWER: %.0f S" % ceilf(left_s)
	if gun.charge > 0.0:
		return "BIG GUN SET OFF: IT CANNOT BE STOPPED"
	if ship.pilot != null and ship.pilot.weapons.mode == FlownWeapons.Mode.MAIN_GUN:
		return "BIG GUN: HOLD TO FIRE, THEN %.0f S WITHOUT POWER" % gun.spec.blackout_s
	return ""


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
		CapitalPage.WINGS:
			order_wings(order["ship"], int(order["order"]), int(order["wing"]))
		CapitalPage.MINES:
			_order_mines(order["ship"], int(order["order"]) == CapitalPage.MINES_SAFE)
		CapitalPage.JUMP:
			order_jump(int(order["order"]))


## The wing keys in a capital, for all its wings that are out: attack, form up, at will, defend the ship and recall. False in any other
## ship, whose keys are its own wing's.
func wing_keys(ui: UiCommand) -> bool:
	var ship: CapitalShip = flown()
	if ship == null:
		return false
	var pressed: Dictionary[CarrierWing.Order, bool] = {CarrierWing.Order.ATTACK: ui.wing_attack, CarrierWing.Order.FORM_UP: ui.wing_form,
			CarrierWing.Order.AT_WILL: ui.wing_engage, CarrierWing.Order.DEFEND: ui.wing_cover, CarrierWing.Order.RECALL: ui.wing_dock}
	for order: CarrierWing.Order in pressed:
		if not pressed[order] or not services.player_alive or WingPage.states(ship).is_empty():
			continue
		if WingPage.states(ship).any(WingPage.is_out):
			order_wings(ship, order, WingPage.ALL)
		else:
			_say("wings: none is out")
	return true


## Gives `ship`'s wing `index` `order` (`WingPage.LAUNCH`: those aboard launch, to defend the ship). `WingPage.ALL` means all that are
## out, or all there are when none is. Returns whether any took it; the HUD says what they answer.
func order_wings(ship: CapitalShip, order: int, index: int) -> bool:
	var states: Array[Dictionary] = WingPage.states(ship)
	var chosen: Array[Dictionary] = states.filter(func(w: Dictionary) -> bool: return not WingPage.is_lost(w) and index in [WingPage.ALL, w["index"]])
	if index == WingPage.ALL and chosen.any(WingPage.is_out):
		chosen = chosen.filter(func(w: Dictionary) -> bool: return int(w["ready"]) > 0 if order == WingPage.LAUNCH else WingPage.is_out(w))
	_status_at_s = -INF
	# Once those aboard launch, every wing is out.
	var all: String = "all wings" if order == WingPage.LAUNCH else WingPage.all_name(states.filter(func(w: Dictionary) -> bool: return not WingPage.is_lost(w)))
	var took: int = 0
	var said: String = "none aboard" if order == WingPage.LAUNCH else "none left"
	for w: Dictionary in chosen:
		var answer: Dictionary = _launch_wing(ship, w["index"]) if order == WingPage.LAUNCH \
				else ship.hangar.wings.give(w["index"], order as CarrierWing.Order)
		if bool(answer["ok"]) or took == 0:
			said = str(answer["line"]).get_slice(": ", 1)
		took += 1 if bool(answer["ok"]) else 0
		jump.wings_ordered(w["index"])
	_say("%s: %s" % [chosen[0]["callsign"] if not chosen.is_empty() and (index != WingPage.ALL or states.size() == 1) else all, said])
	return took > 0


func _launch_wing(ship: CapitalShip, index: int) -> Dictionary:
	var n: int = ship.hangar.wings.launch(index)
	return {"ok": n > 0, "line": "launching" if n > 0 else "cannot launch"}


## Opens the jump point, goes through it or closes it (`CapitalPage`'s JUMP orders). Returns whether it was done; the HUD says so, or why not.
func order_jump(order: int) -> bool:
	var why: String = "no such order"
	match order:
		CapitalPage.JUMP_OPEN:
			why = jump.open()
		CapitalPage.JUMP_GO:
			why = jump.go()
		CapitalPage.JUMP_CLOSE:
			why = jump.close()
	_status_at_s = -INF
	var done: String = CALLED_LINE if jump.stage == OwnJumpPoint.Stage.CALLED else JUMP_LINES.get(order, "")
	_say("jump point: %s" % (done if why.is_empty() else why))
	return why.is_empty()


## A respawn: the ship is as new, its orders and its jump point gone; the mines it laid stay as they are.
func forget() -> void:
	_status_at_s = -INF
	jump.cancel()
	if flown() != null:
		turrets.forget(flown())
		MineLayers.forget_safe(flown())
		if JumpCollapser.of(services.world) != null:
			JumpCollapser.of(services.world).recharge_now(flown())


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


# The hostile selected, by its name alone: a wing attacks the whole of it.
func _wing_target() -> String:
	var found: Dictionary = target()
	return (found["marker"] as Targetable).display_name if not found.is_empty() else ""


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
		&"wings": {"get": _wings_line, "doc": "Its wings: the fighters each has left, and its order and what it is doing"},
		&"target": {"get": func() -> String: return _target_name() if not _target_name().is_empty() else "none",
				"doc": "The hostile selected, and the part picked on it, that on my target goes for; with none they fire at will"},
		&"status": {"get": func() -> String: return "; ".join(_status_lines()) if not hud_rows().is_empty() else "none",
				"doc": "The HUD's rows: what share of the turrets and interceptors works, the turrets' order "
				+ "and how many hold a target, each wing's fighters left and its order, the mines laid, the jump point"},
		&"jump": {"get": _jump_line, "doc": "Its own jump point: open, how long it waits and who follows; the jump under way; or the drive's charge"},
		&"jumps": {"get": func() -> int: return jump.jumps, "doc": "Jumps through its own point so far"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"shipcmd",
			"Orders for the capital you fly, as the comms menu's Your ship gives them: turrets target (the hostile you select), "
			+ "turrets cease (they track but hold their fire; interceptors stay on), turrets will (each picks its own); "
			+ "wings attack (the hostile you select), form (up beside the ship), will, defend (the ship), recall or launch, for all that are "
			+ "out or the one named (its callsign or number); "
			+ "mines safe (all it laid and lays: no trigger, no homing, no fuse), mines live; "
			+ "jump open (calls the wings and allies, then its own point ahead of the bow, for 20 to 30 s, and in; again: at once; hold X or `autopilot abort` to stay), jump go (through it after all), jump close; status (the HUD's rows)",
			[ConsoleArg.enum_required(&"system", SYSTEMS), ConsoleArg.string_optional(&"order", "").with_suggestions(
					func() -> PackedStringArray: return PackedStringArray(TURRET_WORDS.keys() + MINE_WORDS.keys() + JUMP_WORDS.keys()
							+ CarrierWing.WORDS + [LAUNCH_WORD])),
					ConsoleArg.string_optional(&"wing", "all")]),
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
	if StringName(args[&"system"]) == &"jump":
		return _cmd_jump(word)
	if StringName(args[&"system"]) == &"wings":
		return _cmd_wings(word, String(args[&"wing"]).strip_edges().to_lower())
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


func _jump_line() -> String:
	var now: Dictionary = jump.state()
	if now.is_empty():
		return "none"
	if jump.stage == OwnJumpPoint.Stage.SHUT:
		return "shut, drive %s" % ("ready" if float(now["drive_s"]) <= 0.0 else "%.0f s" % float(now["drive_s"]))
	if jump.stage == OwnJumpPoint.Stage.CALLED:
		return "called, %s" % CapitalPage.crew_text(now)
	return "%s, %.0f s left, %s" % [OwnJumpPoint.STAGE_NAMES[jump.stage], now["open_s"], CapitalPage.crew_text(now)]


func _cmd_jump(word: String) -> ConsoleResult:
	if not JUMP_WORDS.has(word):
		return ConsoleResult.failure("shipcmd jump <%s>" % "|".join(PackedStringArray(JUMP_WORDS.keys())))
	if flown() == null:
		return ConsoleResult.failure("you are not flying a capital")
	var done: bool = order_jump(JUMP_WORDS[word])
	return ConsoleResult.line(notice_text().to_lower()) if done else ConsoleResult.failure(notice_text().to_lower())


func _wings_line() -> String:
	var lines := PackedStringArray()
	for row: Dictionary in CapitalStatus.wing_rows(WingPage.states(flown())):
		lines.append("%s: %s" % [row["label"], row["state"]])
	return "; ".join(lines) if not lines.is_empty() else "none"


func _cmd_wings(word: String, which: String) -> ConsoleResult:
	var order: int = WingPage.LAUNCH if word == LAUNCH_WORD else CarrierWing.order_from(word)
	if order < 0 and word != LAUNCH_WORD:
		return ConsoleResult.failure("shipcmd wings <%s|%s> [wing number|callsign|all]" % ["|".join(PackedStringArray(CarrierWing.WORDS)), LAUNCH_WORD])
	if flown() == null:
		return ConsoleResult.failure("you are not flying a capital")
	var states: Array[Dictionary] = WingPage.states(flown())
	if states.is_empty():
		return ConsoleResult.failure("this ship has no wings")
	var index: int = WingPage.ALL
	for w: Dictionary in states:
		if which == str(int(w["index"]) + 1) or which == str(w["callsign"]).to_lower():
			index = w["index"]
	if index == WingPage.ALL and which != "all":
		return ConsoleResult.failure("no wing '%s'" % which)
	var took: bool = order_wings(flown(), order, index)
	return ConsoleResult.line(notice_text().to_lower()) if took else ConsoleResult.failure(notice_text().to_lower())
