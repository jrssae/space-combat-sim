class_name DockingConsole
extends RefCounted
## The docking's console (architecture §6.4): command and provider `dock`, registered by the `DockingDirector` that owns them.


static func register(director: DockingDirector) -> void:
	DebugConsole.registry.register_provider(DockingDirector.PROVIDER, ConsoleVars.new({
		&"active": {"get": func() -> int: return director.passage.entries.size(), "type": TYPE_INT, "doc": "Ships docking, inside or relaunching (M8-T06)"},
		&"player": {"get": func() -> String: return director.player_visit().state_name() if director.player_visit() != null else "none",
				"doc": "The player's visit: approach, lane, inside, repair, relaunch, launching, or none"},
		&"visits": {"get": director.describe, "doc": "Every visit: the ship and its state"},
		&"roll_matched_at_m": {"get": func() -> float: return director.roll_matched_at_m, "unit": "m",
				"doc": "How far short of the mouth the player's last visit turned with the drum before going in (M8-T31; -1: not yet)"},
		&"shots": {"get": func() -> String: return " ".join(director.shots.sequence()) if not director.shots.played.is_empty() else "none",
				"doc": "The player's docking shots in order, stage/id, each under 3 s (a feature under 5 s; M8-T31)"},
		&"repair_left_s": {"get": func() -> float: return director.player_visit().repair_left_s if director.player_visit() != null else 0.0,
				"unit": "s", "doc": "Seconds of the player's repair left"},
		&"docked": {"get": func() -> int: return director.docked_count, "type": TYPE_INT, "doc": "Ships taken into the bay so far"},
		&"relaunched": {"get": func() -> int: return director.relaunched_count, "type": TYPE_INT, "doc": "Ships launched again after a repair"},
		&"range_km": {"get": func() -> float: return director.dock_range_m / 1000.0, "unit": "km",
				"doc": "A fighter docks only with its home dock's bay within this range (data/station/docking.json)"},
		&"order": {"get": func() -> String: return "available" if director.order_available() else "no home dock in range",
				"doc": "Whether the wing's DOCK order can be given: a wingman has its home dock in range"},
		&"homes": {"get": func() -> String: return _homes_text(director),
				"doc": "The player's and each wingman's home dock, and why it cannot dock now if it cannot"},
		&"hull_threshold": {"get": func() -> float: return director.wingman_hull_below,
				"doc": "A wingman below this hull share docks by itself (data/station/docking.json)"},
		&"bay": {"get": func() -> String: return "taken" if director.holds_bay() or (director.services != null \
				and director.services.traffic != null and director.services.traffic.bay_busy()) else "free",
				"doc": "Whether a ship has the tunnel (a fighter or the station's traffic)"},
		&"last": {"get": func() -> String: return director.last_visit.describe() + (": " + director.last_visit.cancel_reason \
				if not director.last_visit.cancel_reason.is_empty() else "") if director.last_visit != null else "none",
				"doc": "The latest visit that ended, and why if it was called off"},
		&"notice": {"get": func() -> String: return director.last_notice, "doc": "The latest docking line on the HUD"},
		&"launch_by_hull": {"get": func() -> String: return DockingBayFit.launch_name(director.services.player_type()) \
				if director.services != null else "none",
				"doc": "How the player's hull launches (M10-T100, Q122): cobra_bay, docking_bay, or outside (too big for the bay)"},
	}), director)
	var rest := ConsoleArg.string_optional(&"name", "")
	rest.rest = true
	DebugConsole.registry.register_command(ConsoleCommand.new(DockingDirector.PROVIDER,
			"Docking for repair in the main docking bay (M8-T06): status, player (dock the player from where it is), wing (the wing order: every damaged wingman docks), wing <name> (that wingman), cancel [name] (call off a ship still outside the inner doors; default the player), skip (as the cinematic's skip: to the bay, then to the end of the repair), launch (free flight's start for the player's hull: a Cobra bay for a Starfury or Thunderbolt, out of the docking bay, or off the docking sphere when too big; M10-T100), fit [type] (whether a hull fits the bay and how it launches; default the player's)",
			[ConsoleArg.enum_optional(&"action", DockingDirector.ACTIONS, &"status"), rest] as Array[ConsoleArg]),
			func(args: Dictionary) -> ConsoleResult: return _run(director, args), director)


static func _run(director: DockingDirector, args: Dictionary) -> ConsoleResult:
	var who: String = str(args[&"name"]).strip_edges()
	var services: GameServices = director.services
	match StringName(args[&"action"]):
		&"player":
			var why: String = director.start_player(DockVisit.WHY_CONSOLE)
			return ConsoleResult.failure("dock: %s" % why) if not why.is_empty() else ConsoleResult.line("docking: the autopilot has the ship")
		&"wing":
			if who.is_empty():
				var result: Dictionary = director.order_wing()
				return ConsoleResult.line(result["line"]) if bool(result["ok"]) else ConsoleResult.failure(result["line"])
			var member: Combatant = _wingman_named(services, who)
			var refused: String = director.start_wingman(member, DockVisit.WHY_CONSOLE) if member != null else "no wingman '%s'" % who
			return ConsoleResult.failure("dock: %s" % refused) if not refused.is_empty() \
					else ConsoleResult.line("%s is docking" % member.display_name)
		&"cancel":
			var stopped: String = director.cancel(who, "cancelled from the console")
			return ConsoleResult.failure("dock: %s" % stopped) if not stopped.is_empty() else ConsoleResult.line("docking cancelled")
		&"launch":
			var placed: String = services.start_with_hull_launch()
			return ConsoleResult.failure("dock launch: %s" % placed) if not placed.is_empty() \
					else ConsoleResult.line("launching by hull: %s" % DockingBayFit.launch_name(services.player_type()))
		&"fit":
			var type := StringName(who) if not who.is_empty() else services.player_type()
			if not ShipCatalog.has_type(type):
				return ConsoleResult.failure("dock fit: no ship type '%s'" % type)
			return ConsoleResult.line("%s: %s, launches %s" % [type, "fits the docking bay" if DockingBayFit.fits(type)
					else "too big for the docking bay", DockingBayFit.launch_name(type)])
		&"skip":
			if director.player_visit() == null:
				return ConsoleResult.failure("dock skip: the player is not docking")
			director.skip()
			return ConsoleResult.line("skipped: %s" % director.player_visit().describe())
	return ConsoleResult.line(director.describe())


static func _homes_text(director: DockingDirector) -> String:
	var services: GameServices = director.services
	var parts := PackedStringArray()
	var ships: Array[Combatant] = [services.combatant] if services != null and services.combatant != null else ([] as Array[Combatant])
	var wing: Wing = services.wings.player_wing() if services != null and services.wings != null else null
	if wing != null:
		ships.append_array(wing.members())
	for c: Combatant in ships:
		var why: String = director.dock_refusal(c)
		parts.append("%s %s%s" % [c.display_name, c.home if c.home != &"" else &"none", "" if why.is_empty() else " (%s)" % why])
	return ", ".join(parts)


static func _wingman_named(services: GameServices, ship_name: String) -> Combatant:
	if services == null or services.wings == null:
		return null
	for wing: Wing in services.wings.wings:
		for member: Combatant in wing.members():
			if member.display_name.to_lower() == ship_name.to_lower():
				return member
	return null
