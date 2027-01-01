class_name HangarConsole
extends RefCounted
## The `hangars` provider and the `hangar` command (M10-T17): the capital carriers' hangars, on the `capital` command's focus.
## `hangar` shows its stock, wings, bays, doors and lifts; `stock` fills it from its loadout (and the pool with it), `launch
## [type] [n]` sends craft out (carriers spawn full; `empty` empties one) (no type: its next wing), `recall` calls them home, `jump` calls them home and leaves after its
## wait, `auto on|off` lets it launch on its own or not, `door <bay> open|shut` drives a door by hand, `fold <ship name>`
## folds or spreads a shuttle's wings. `order <wing|all> <order> [target]` gives its fighters' wings an order (`CarrierWings`).

const PROVIDER: StringName = &"hangars"
const COMMAND: StringName = &"hangar"
const ACTIONS: Array[StringName] = [&"info", &"list", &"stock", &"empty", &"launch", &"recall", &"jump", &"auto", &"door", &"fold", &"order"]
const NO_ORDER: String = "hangar order <wing number|callsign|all> <attack|form|will|defend|recall|launch> [target]"

var brains: CapitalBrains = null


func _init(p_brains: CapitalBrains) -> void:
	brains = p_brains


func register() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"carriers": {"get": func() -> int: return _hangars().size(), "type": TYPE_INT, "doc": "Capital ships with a hangar"},
		&"aboard": {"get": func() -> int: return _sum(func(h: CapitalHangar) -> int: return _aboard(h)), "type": TYPE_INT,
				"doc": "Craft aboard every hangar"},
		&"out": {"get": func() -> int: return _sum(func(h: CapitalHangar) -> int: return h.out_count()), "type": TYPE_INT,
				"doc": "Craft out of their hangars"},
		&"wings": {"get": func() -> int: return _sum(func(h: CapitalHangar) -> int: return h.wings_sent), "type": TYPE_INT,
				"doc": "Wings launched so far"},
		&"sent": {"get": func() -> int: return _sum(func(h: CapitalHangar) -> int: return h.sent), "type": TYPE_INT,
				"doc": "Craft launched so far"},
		&"recovered": {"get": func() -> int: return _sum(func(h: CapitalHangar) -> int: return h.recoveries), "type": TYPE_INT,
				"doc": "Craft recovered into a bay so far"},
		&"left_behind": {"get": func() -> int: return brains.craft_left + _sum(func(h: CapitalHangar) -> int: return h.left_behind), "type": TYPE_INT,
				"doc": "Craft left behind when their carrier jumped"},
		&"followed": {"get": func() -> int: return brains.craft_followed, "type": TYPE_INT,
				"doc": "Craft that went out of a fight after their carrier, by its point or gate"},
		&"leaving": {"get": _leaving_text, "doc": "The focused carrier leaving: its fighters docking or forming up, how many are close enough, how long it has to live"},
		&"growing_s": {"get": func() -> float: return _focused().growth.next_in_s() if _focused() != null else -1.0, "unit": "s",
				"doc": "Seconds until the focused carrier has grown its next lost fighter (a battlecrab); -1: none on its way"},
		&"refused": {"get": func() -> int: return _sum(func(h: CapitalHangar) -> int: return h.refused), "type": TYPE_INT,
				"doc": "Launches refused (no power, a lost bay, no pooled ship)"},
		&"tick_us": {"get": func() -> float: return _mean_tick_us(), "unit": "us",
				"doc": "A hangar's own cost a tick, the mean over every carrier so far (the dock's rows and the hangar's decisions)"},
		&"focus": {"get": func() -> String: return "; ".join(_describe(_focused())), "doc": "The focused carrier's hangar"},
		&"orders": {"get": func() -> String: return "; ".join(_wing_lines(_focused())),
				"doc": "The focused carrier's wings: fighters left, out and launching, and the order each flies under"},
		&"farthest_m": {"get": func() -> float: return _focused().wings.farthest_m() if _focused() != null else 0.0, "unit": "m",
				"doc": "The focused carrier's farthest fighter out, from its hull"},
		&"racks": {"get": func() -> String: return RackConsole.describe(_focused_racks()) if _focused_racks() != null else "",
				"doc": "The focused carrier's warships on racks: how many hang, are out, drop, come home, went, came back and were lost"},
		&"formed_up": {"get": _formed_text, "doc": "The focused carrier's fighters in their places beside it, of those out"},
	}), brains)
	DebugConsole.registry.register_command(ConsoleCommand.new(COMMAND,
			"Carrier hangars (M10-T17): info, list, stock, empty, launch [type|wing] [n], recall, jump, auto on|off, door <bay> open|shut, fold <ship name>, order <wing|all> attack|form|will|defend|recall|launch [target] (on the capital command's focus)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info"), ConsoleArg.string_optional(&"what"),
			ConsoleArg.string_optional(&"how"), ConsoleArg.string_optional(&"target")]), _cmd, brains)


func _cmd(args: Dictionary) -> ConsoleResult:
	var action: StringName = StringName(args[&"action"])
	var what: String = str(args[&"what"]) if args[&"what"] != null else ""
	var how: String = str(args[&"how"]) if args[&"how"] != null else ""
	if action == &"list":
		var lines := PackedStringArray()
		for h: CapitalHangar in _hangars():
			lines.append(_describe(h)[0])
		for ship: CapitalShip in brains.ships():
			if is_instance_valid(ship) and WarshipRacks.of(ship) != null:
				lines.append("%s: %s" % [ship.targetable.display_name, WarshipRacks.of(ship).describe()])
		return ConsoleResult.success(lines)
	if action == &"fold":
		var craft := BeamConsole.target_named(brains.get_parent(), what) as Ship
		var fold: WingFoldNode = WingFoldNode.attach(craft)
		if fold == null:
			return ConsoleResult.failure("hangar fold <ship name>: no such shuttle, or its wings do not fold")
		fold.set_folded(fold.is_spread())
		return ConsoleResult.line("%s: wings %s" % [BeamConsole.name_of(craft), "folding" if fold.is_spread() else "spreading"])
	var racks: WarshipRacks = _focused_racks()
	if racks != null:
		var named: String = str(args[&"target"]) if args[&"target"] != null else ""
		return RackConsole.run(racks, action, what, how.to_lower(), Targetable.of(BeamConsole.target_named(brains.get_parent(), named)) if not named.is_empty() else null)
	var h: CapitalHangar = _focused()
	if h == null:
		return ConsoleResult.failure("hangar: no carrier (capital spawn ea_nova)")
	var label: String = h.ship.targetable.display_name
	match action:
		&"stock":
			var n: int = h.stock_from_loadout()
			return ConsoleResult.line("%s: %d craft aboard (%d built into the pool)" % [label, n, h.prepare_pool()])
		&"empty":
			h.empty()
			return ConsoleResult.line("%s: hangar emptied" % label)
		&"launch":
			if what.is_empty() or what == "wing":
				return ConsoleResult.line("%s launches a wing of %d" % [label, h.launch_wing()])
			var count: int = int(how) if how.is_valid_int() else 1
			return ConsoleResult.line("%s launches %d %s" % [label, h.launch(StringName(what), count), what])
		&"order":
			return _order(h, what, how.to_lower(), str(args[&"target"]) if args[&"target"] != null else "")
		&"recall":
			return ConsoleResult.line("%s calls its craft home (%d on their way)" % [label, h.recall_all()])
		&"jump":
			return ConsoleResult.line("%s: %s" % [label, "ready to jump" if h.ready_to_jump() else "waiting for its craft"])
		&"auto":
			h.auto = what != "off"
			return ConsoleResult.line("%s launches on its own: %s" % [label, "on" if h.auto else "off"])
		&"door":
			if not h.bay_names().has(what) or h.door_of(what) == null:
				return ConsoleResult.failure("hangar door <bay> open|shut: bays with doors are %s" % ", ".join(_door_bays(h)))
			var moved: bool = h.ship.set_bay_door(what, how != "shut")
			h.set_physics_process(true)  # an idle hangar shuts a door it did not open once its bay has been idle a while
			return ConsoleResult.line("%s %s: %s" % [label, what, ("opening" if how != "shut" else "shutting") if moved else "no power"])
	return ConsoleResult.success(_describe(h))


# An order for one wing (its number from 1, or its callsign) or all of them. A carrier that follows its pilot's selection takes
# no target's name.
func _order(h: CapitalHangar, which: String, word: String, target: String) -> ConsoleResult:
	var index: int = -1
	if which.to_lower() != "all":
		for w: CarrierWing in h.wings.list:
			if which == str(w.index + 1) or which.to_lower() == w.wing.name.to_lower():
				index = w.index
		if index < 0:
			return ConsoleResult.failure(NO_ORDER)
	var label: String = h.ship.targetable.display_name
	if word == "launch":
		return ConsoleResult.line("%s launches %d fighters" % [label, h.wings.launch(index)])
	var order: int = CarrierWing.order_from(word)
	if order < 0:
		return ConsoleResult.failure(NO_ORDER)
	var marker: Targetable = Targetable.of(BeamConsole.target_named(brains.get_parent(), target)) if not target.is_empty() else null
	if not target.is_empty() and marker == null:
		return ConsoleResult.failure("hangar order: no target called %s" % target)
	var answer: Dictionary = h.wings.give(index, order as CarrierWing.Order, marker.get_instance_id() if marker != null else 0)
	var line: String = "%s: %s" % [label, answer["line"]]
	return ConsoleResult.line(line) if bool(answer["ok"]) else ConsoleResult.failure(line)


func _hangars() -> Array[CapitalHangar]:
	var out: Array[CapitalHangar] = []
	for ship: CapitalShip in brains.ships():
		if is_instance_valid(ship) and ship.hangar != null:
			out.append(ship.hangar)
	return out


# The racks of the ship the `capital` command looks at, null when that one has none.
func _focused_racks() -> WarshipRacks:
	var flight: CapitalFlight = CapitalFlight.of(brains.get_parent())
	return WarshipRacks.of(flight.focused()) if flight != null else null


func _focused() -> CapitalHangar:
	var flight: CapitalFlight = CapitalFlight.of(brains.get_parent())
	var ship: CapitalShip = flight.focused() if flight != null else null
	if ship != null and ship.hangar != null:
		return ship.hangar
	var all: Array[CapitalHangar] = _hangars()
	return all.back() if not all.is_empty() else null


func _sum(per: Callable) -> int:
	var n: int = 0
	for h: CapitalHangar in _hangars():
		n += int(per.call(h))
	return n


func _mean_tick_us() -> float:
	var us: float = 0.0
	var n: int = 0
	for h: CapitalHangar in _hangars():
		us += h.tick_us
		n += h.ticks
	return us / float(maxi(n, 1))


static func _aboard(h: CapitalHangar) -> int:
	var n: int = 0
	for type: Variant in h.stock:
		n += int(h.stock[type])
	return n


static func _door_bays(h: CapitalHangar) -> PackedStringArray:
	var out := PackedStringArray()
	for bay: String in h.bay_names():
		if h.door_of(bay) != null:
			out.append(bay)
	return out


func _leaving_text() -> String:
	var h: CapitalHangar = _focused()
	var leave: CarrierLeave = brains.leave_of(h.carrier() as CapitalShip) if h != null else null
	return leave.describe() if leave != null else ""


func _formed_text() -> String:
	var h: CapitalHangar = _focused()
	var formed: Vector2i = h.wings.formed_up() if h != null else Vector2i.ZERO
	return "%d of %d" % [formed.x, formed.y]


static func _wing_lines(h: CapitalHangar) -> PackedStringArray:
	var out := PackedStringArray()
	for k: int in h.wings.list.size() if h != null else 0:
		var w: Dictionary = h.wings.state(k)
		var doing: String = "aboard" if StringName(w["order"]) == &"" else String(w["order"])
		if not String(w["target"]).is_empty():
			doing += " " + String(w["target"]) + (" (waiting, out of reach)" if bool(w["waiting"]) else "")
		out.append("%s: %d left, %d out%s, %s%s" % [w["callsign"], w["left"], w["out"],
				", %d launching" % w["launching"] if int(w["launching"]) > 0 else "", doing if int(w["left"]) > 0 else "lost",
				", %d lost" % w["lost"] if int(w["lost"]) > 0 else ""])
	return out


func _describe(h: CapitalHangar) -> PackedStringArray:
	var lines := PackedStringArray()
	if h == null:
		return lines
	lines.append("%s: %d aboard %s, %d out, %d queued, wings %d (%d sent, %d lost), threat %d fighters %d warships%s%s%s" % [
			h.ship.targetable.display_name, _aboard(h), h.stock, h.out_count(), h.queued_count(), h.wings_out, h.wing_fighters,
			h.wing_losses, h.threat_fighters, h.threat_warships, ", launching" if h.is_launching() else "",
			", recalling" if h.recalling else "", ", jumping (%.0f s)" % h.waited_s if h.jumping else ""])
	if h.beam_lane != null:
		lines.append("the lane before its bay is %s its own beams" % ("shut to" if h.beam_lane.is_shut() else "open to"))
	for bay: String in h.bay_names():
		var door: BayDoorNode = h.door_of(bay)
		var lift: BayElevator = h.lift_of(bay)
		lines.append("  %s: %s%s%s%s" % [bay, "lost, " if h.ship.damage.bay_lost(bay) else "", "door %.0f %% open" % (door.amount * 100.0) if door != null else "no door",
				", lift %s" % lift.state_name() if lift != null else "", ", launches wait: its lane is blocked" if h.lookout.blocked.has(bay) else ""])
	for line: String in _wing_lines(h):
		lines.append("  " + line)
	return lines
