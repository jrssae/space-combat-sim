class_name TrafficConsole
extends RefCounted
## The station traffic's console (architecture §6.4): command and provider `traffic`, registered by the `StationTraffic` that
## owns them.

const ACTIONS: Array[StringName] = [&"status", &"dock", &"undock", &"freighter", &"liner", &"raid", &"scramble", &"auto", &"clear"]


static func register(traffic: StationTraffic) -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	var liners: LinerTraffic = traffic.liners
	registry.register_provider(StationTraffic.PROVIDER, ConsoleVars.new({
		&"auto": {"get": func() -> bool: return traffic.auto, "doc": "Whether the run between the gate and the station keeps itself going (free-flight encounters on, or traffic auto on)"},
		&"lane_ships": {"get": func() -> int: return traffic.lane_ships, "doc": "Civilians the run keeps on their way between the gate and the station at once"},
		&"sheltering": {"get": func() -> String: return "on, %d standing off" % traffic.sheltered_count() if traffic.sheltering else "off",
				"doc": "Control's shelter (M8-T34): no new traffic, civilians inside stay, the rest stand off behind the station"},
		&"lane_spacing_s": {"get": func() -> float: return traffic.lane_spacing_s, "unit": "s", "doc": "Least time between two of the run's own starts"},
		&"flow": {"get": traffic.flow_count, "doc": "The run's own civilians on their way now (with those still to come out of the gate)"},
		&"alive": {"get": traffic.alive_count, "doc": "Traffic ships in play"},
		&"docking": {"get": func() -> int: return traffic.alive_of(&"dock"), "doc": "Of them, flying into the main docking bay"},
		&"undocking": {"get": func() -> int: return traffic.alive_of(&"undock"), "doc": "Of them, leaving the main docking bay"},
		&"inside": {"get": traffic.inside_count, "doc": "Of them, inside the station: in the docking bay's black void, off the radar and out of every target list and shot (M7-T62)"},
		&"freighters": {"get": func() -> int: return traffic.alive_of(&"freighter"), "doc": "Of them, freighters at the cargo bay"},
		&"raiders": {"get": func() -> int: return traffic.alive_of(&"raid"), "doc": "Of them, raiders sent at the station"},
		&"docked": {"get": func() -> int: return traffic.docked_count, "doc": "Ships that docked: flew into the void behind the inner doors, which shut behind them"},
		&"yielded": {"get": func() -> int: return traffic.yielded_count, "type": TYPE_INT,
				"doc": "Times a docking civilian stood aside for a fighter cleared to dock (fighters first at the bay)"},
		&"gave_way": {"get": func() -> int: return traffic.gave_way_count, "type": TYPE_INT,
				"doc": "Times a freighter still positioning at the cargo bay gave way to the player's cargo visit (Q138)"},
		&"undocked": {"get": func() -> int: return traffic.undocked_count, "doc": "Ships that came out of the bay and left"},
		&"freighters_done": {"get": func() -> int: return traffic.freighters_done, "doc": "Freighter cycles finished"},
		&"pods_in": {"get": func() -> int: return traffic.pods_in, "doc": "Freighters' cargo blocks the cargo pods carried into the cargo bay"},
		&"pods_out": {"get": func() -> int: return traffic.pods_out, "doc": "Freighters' cargo blocks the cargo pods carried onto freighters"},
		&"cargo": {"get": traffic.cargo_bay_ships, "doc": "Each freighter at the cargo bay: its hull, unloading or loading, and pods carried"},
		&"raids": {"get": func() -> int: return traffic.raids, "doc": "Raids sent at the station"},
		&"reserved_ms": {"get": func() -> float: return traffic.reserved_ms, "doc": "Milliseconds the load spent building the raids' and wings' ships"},
		&"liners": {"get": liners.text, "doc": "Each Asimov liner calling at the station (M10-T53): its name, phase (gate, inbound, holding with the seconds of its stay left, outbound) and each shuttle's leg (aboard, launching, to_station, inside, from_station, home, berthing, done, lost) and trip"},
		&"liner_next_s": {"get": liners.next_in_s, "unit": "s", "doc": "Seconds of the run's clock until the next scheduled liner (-1: none is timed, as while one is at the station or the run is off)"},
		&"liners_left": {"get": func() -> int: return liners.liners_left, "doc": "Liners that left through the gate"},
		&"liner_trips": {"get": func() -> int: return liners.trips_flown, "doc": "Shuttle trips flown from a liner into the docking bay and home"},
		&"liner_us": {"get": func() -> int: return liners.last_us, "unit": "us", "doc": "What the liners and their shuttles cost on the last tick here (their own ships fly in the native core as any other)"},
		&"liner_mean_us": {"get": liners.mean_us, "unit": "us", "doc": "Its mean over the ticks with a liner in play"},
		&"last_event": {"get": func() -> String: return traffic.last_event, "doc": "The last thing the traffic started"},
	}), traffic)
	registry.register_command(ConsoleCommand.new(&"traffic",
			"Station traffic: status, dock [type] [near|show] (a civilian into the main docking bay; type names its hull, the Centauri shuttle and the Minbari Flyer too; near starts it on the lane, show also puts you beside the mouth to watch), undock [type] (one out of it), freighter [type] [near|hold|show] [load] (a Saturn's cargo cycle: the station's cargo pods carry its cargo blocks or tanks into the cargo bay, or with load onto it; near starts it on the lane, hold already at the bay, show backing in its last 300 m with the cargo pods on their way and you beside the lane to watch; type is one of %s, default each in turn), liner [near|show] [stay_s] (an Asimov liner through the gate to its standoff spot off the docking sphere, its two shuttles into the docking bay and back twice, then out through the gate; near starts it at its spot, show also puts you beside it to watch; never more than two), raid [n] (raiders at the station; a scrambled wing still out takes it, else the next wing launches), scramble <wing>, auto <on|off>, clear" % ", ".join(DockingPlan.freighter_types()),
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"), _rest_arg()] as Array[ConsoleArg]),
			func(args: Dictionary) -> ConsoleResult: return _run(traffic, args), traffic)


static func _run(traffic: StationTraffic, args: Dictionary) -> ConsoleResult:
	var arg: String = str(args.get(&"arg", "")).to_lower()
	var why: String = ""
	var liners: LinerTraffic = traffic.liners
	match StringName(args[&"action"]):
		&"dock":
			var dock_words: PackedStringArray = arg.split(" ", false)
			why = traffic.dock(_named_hull(dock_words), dock_words.has("near") or dock_words.has("show"))
			if why.is_empty() and dock_words.has("show"):
				why = traffic.view_docking_bay()
			return _answer(why, "a civilian is on its way into the main docking bay%s" % _gate_wait_note(traffic))
		&"undock":
			why = traffic.undock(_named_hull(arg.split(" ", false)))
			return _answer(why, "a civilian is coming out of the main docking bay")
		&"freighter":
			var words: PackedStringArray = arg.split(" ", false)
			var type: StringName = &""
			var start: StringName = &""
			for word: String in words:
				if ["near", "hold", "show"].has(word):
					start = StringName(word)
				elif word != "load":
					type = StringName(word)
			var loading: bool = words.has("load")
			why = traffic.freighter(type, loading, start)
			var c: Combatant = traffic.last_ship()
			var ships: ShipPool = traffic.services.ships
			var hull: String = String(ships.type_of(c)) if c != null and why.is_empty() and ships.type_of(c) != &"" else "a Saturn"
			return _answer(why, "%s is on its way to the cargo bay to %s" % [hull, "load" if loading else "unload"])
		&"liner":
			var words: PackedStringArray = arg.split(" ", false)
			var near: bool = words.has("near") or words.has("show")
			var stay: float = -1.0
			for word: String in words:
				stay = float(word) if word.is_valid_float() else stay
			why = liners.start(stay, near)
			if why.is_empty() and words.has("show"):
				why = liners.view()
			return _answer(why, "a liner %s; its shuttles fly into the docking bay and back twice, then it leaves through the gate" % (
					"holds off the docking sphere" if near else "is coming through the gate to its spot off the docking sphere"))
		&"raid":
			var n: int = int(arg) if arg.is_valid_int() else StationRaids.DEFAULT_RAID
			var during: String = FreeFlightEvents.note(traffic.services)
			why = traffic.raid(n)
			return _answer(why, "%d raiders sent at the station%s%s" % [clampi(n, 1, StationRaids.MAX_RAID), during,
					"" if traffic.scramble_wings.is_empty() else "; defenders: %s" % ", ".join(traffic.scramble_wings)])
		&"scramble":
			why = traffic.scramble(arg) if not arg.is_empty() else "traffic scramble <%s>" % "|".join(LaunchDirector.WINGS)
			return _answer(why, "wing %s is launching" % arg)
		&"auto":
			if arg != "on" and arg != "off":
				return ConsoleResult.failure("traffic auto <on|off>")
			traffic.auto_forced = true
			traffic.auto = arg == "on"
			return ConsoleResult.line("traffic by itself %s (%d civilians on the run between the gate and the station)" % [arg,
					traffic.lane_ships])
		&"clear":
			return ConsoleResult.line("returned %d traffic ship(s) to their pools" % traffic.clear())
	var waiting: int = traffic.waiting_for_gate()
	return ConsoleResult.line("traffic: %d in play%s (%d docking, %d undocking, %d inside, %d freighters, %d raiders); docked %d, undocked %d, freighter cycles %d, pods in %d, pods out %d, raids %d; auto %s; cargo: %s; liners: %s; last: %s" % [
			traffic.alive_count(), "" if waiting == 0 else " + %d waiting for the gate to open" % waiting, traffic.alive_of(&"dock"),
			traffic.alive_of(&"undock"), traffic.inside_count(), traffic.alive_of(&"freighter"), traffic.alive_of(&"raid"),
			traffic.docked_count, traffic.undocked_count, traffic.freighters_done, traffic.pods_in, traffic.pods_out, traffic.raids,
			"on" if traffic.auto else "off", traffic.cargo_bay_ships(), liners.text(), traffic.last_event])


# The hull a `dock` or `undock` line names ("" for none: each in turn).
static func _named_hull(words: PackedStringArray) -> StringName:
	for word: String in words:
		if word != "near" and word != "show":
			return StringName(word)
	return &""


# Tells that a start is held until the gate's vortex is open, which takes a few seconds.
static func _gate_wait_note(traffic: StationTraffic) -> String:
	return "" if traffic.waiting_for_gate() == 0 else " (it comes out of the gate once the vortex has opened, a few seconds; `traffic status` counts it then)"


static func _rest_arg() -> ConsoleArg:
	var arg := ConsoleArg.string_optional(&"arg", "")
	arg.rest = true
	return arg


static func _answer(why: String, done: String) -> ConsoleResult:
	return ConsoleResult.failure("traffic: %s" % why) if not why.is_empty() else ConsoleResult.line(done)
