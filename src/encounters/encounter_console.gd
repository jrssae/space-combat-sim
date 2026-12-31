class_name EncounterConsole
extends RefCounted
## The encounters' console (architecture §18 D58, §6.4): command `encounters [on|off|status|next|force|clear] [kind] [id]` and
## provider `encounters`, registered by the `EncounterDirector` that owns them.

const ACTIONS: Array[StringName] = [&"status", &"on", &"off", &"next", &"force", &"clear"]
const CAPITAL: StringName = &"capital"
## What a forced raid may go for (`encounters force raid <this>`); left out, the draw says.
const RAID_TARGETS: Array[StringName] = [&"player", &"civilian", &"station"]


static func register(director: EncounterDirector) -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	registry.register_command(ConsoleCommand.new(&"encounters",
			"Free-flight encounters: status, on (builds the pools), off (with a kind: that kind's switch, raid = enemy encounters, patrol = allied patrols, traffic = civilian traffic), next (start the next one now; the one after comes its gap later), force <raid|patrol|traffic>, force capital <id> (a capital encounter now; no id lists them), clear (every encounter ship back to its pool, the capital encounter in play ended)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"),
			ConsoleArg.enum_optional(&"kind", EncounterPlan.KINDS + [CAPITAL], null),
			ConsoleArg.string_optional(&"id", "")] as Array[ConsoleArg]),
			func(args: Dictionary) -> ConsoleResult: return _run(director, args), director)
	registry.register_provider(&"encounters", ConsoleVars.new({
		&"on": {"get": func() -> bool: return director.on, "doc": "Whether encounters are on"},
		&"pools_built": {"get": func() -> bool: return director.pools_built, "doc": "Whether the encounter pools are built"},
		&"seed": {"get": func() -> int: return director.seed_value, "doc": "The session seed the plan draws from"},
		&"interval_s": {"get": func() -> float: return director.plan.interval_s if director.plan != null else -1.0,
				"unit": "s", "doc": "Mean time between encounters (-1 before they first turn on)"},
		&"max_ships": {"get": director.cap, "doc": "Most encounter ships in play at once (settings.encounter_max_ships)"},
		&"alive": {"get": director.alive_count, "doc": "Encounter ships in play"},
		&"raiders": {"get": func() -> int: return director.alive_of(&"raid"), "doc": "Of them, raiders"},
		&"running": {"get": func() -> int: return director.fear.running(), "doc": "Raids on the run from a ship raiders fear"},
		&"turned_back": {"get": func() -> int: return (director.events.get_node(RaidDefense.NODE_NAME) as RaidDefense).turned_back(),
				"doc": "Starfuries of Babylon 5 that chased running raiders too far and are on their way back"},
		&"patrol": {"get": func() -> int: return director.alive_of(&"patrol"), "doc": "Of them, patrolling Starfuries"},
		&"traffic": {"get": func() -> int: return director.alive_of(&"traffic"), "doc": "Of them, civilian traffic"},
		&"next_index": {"get": func() -> int: return director.next_index, "doc": "The next event the plan hands out"},
		&"next_in_s": {"get": director.next_in_s, "unit": "s",
				"doc": "Encounter time to the next event, due its gap after the last one started (0 while one waits, -1 before they first turn on)"},
		&"waiting": {"get": func() -> String: return director.waiting.summary() if director.waiting != null else "none",
				"doc": "An event held by the cap or the pools"},
		&"started": {"get": func() -> int: return director.events_started, "doc": "Events started so far"},
		&"released": {"get": func() -> int: return director.ships.released_count, "doc": "Ships returned to their pools so far"},
		&"last_event": {"get": func() -> String: return director.last_event.summary() if director.last_event != null else "none",
				"doc": "The last event started"},
		&"check_work": {"get": func() -> int: return director.ships.check_work,
				"doc": "Ships the last release check looked at (its own, never every ship in play)"},
		&"build_ms": {"get": func() -> int: return director.build_ms, "unit": "ms", "doc": "Time the pools took to build"},
		&"gate_events": {"get": func() -> int: return director.gate_events,
				"doc": "Events that came out of or left through the jumpgate (M6-T14)"},
		&"gate_in_transit": {"get": func() -> int: return director.ships.in_transit,
				"doc": "Ships waiting for the jumpgate's arrival vortex to open"},
	}), director)


static func _run(director: EncounterDirector, args: Dictionary) -> ConsoleResult:
	var action: StringName = StringName(args[&"action"])
	if args.get(&"kind") != null and StringName(args[&"kind"]) == CAPITAL:
		return _run_capital(director, action, str(args.get(&"id", "")))
	match action:
		&"on", &"off":
			var which: Variant = args.get(&"kind")
			if which != null:
				var key: StringName = EncounterDirector.SWITCHES[StringName(which)]
				Settings.set_value(key, action == &"on")
				director.sync_switches()
				return ConsoleResult.line("%s %s%s" % [key, "on" if action == &"on" else "off",
						"" if director.on else " (encounters themselves are off)"])
			if action == &"on":
				return ConsoleResult.line(director.enable())
			director.disable()
			return ConsoleResult.line("encounters off; %d ship(s) in play fly on until released" % director.alive_count())
		&"clear":
			var ended: bool = director.capital != null and director.capital.clear()
			director.events.clear()
			return ConsoleResult.line("returned %d encounter ship(s) to their pools%s" % [director.release_all(),
					", and the capital encounter is over" if ended else ""])
		&"next", &"force":
			if not director.on:
				return ConsoleResult.failure("encounters are off (encounters on first)")
			var during: String = FreeFlightEvents.note(director.services)
			var kind: Variant = args.get(&"kind")
			if action == &"force" and kind == null:
				return ConsoleResult.failure("encounters force <%s>" % "|".join(PackedStringArray(EncounterPlan.KINDS)))
			if action == &"force" and not director.kind_on(StringName(kind)):
				return ConsoleResult.failure("%s is switched off (encounters on %s)" % [kind, kind])
			director.sync_switches()
			if action == &"next" and director.waiting == null and not director.plan.any_on():
				return ConsoleResult.failure("all three switches are off (empty sky)")
			if action == &"next" and director.waiting != null:
				var held: EncounterEvent = director.waiting
				if not director.start_scheduled(held, true):
					return ConsoleResult.failure("%s still waits (%d of %d ships in play)" % [held.summary(),
							director.alive_count(), director.cap()])
				director.waiting = null
				return ConsoleResult.line("started %s%s" % [director.last_event.summary(), during])
			var e: EncounterEvent = director.take_forced(StringName(kind)) if action == &"force" else director.take_next()
			if e.kind == &"raid" and RAID_TARGETS.has(StringName(str(args.get(&"id", "")))):
				e.at_civilian = args[&"id"] == "civilian"
				e.at_station = args[&"id"] == "station"
			# `next` keeps the schedule's pace from now (another kind may stand in); `force` leaves the schedule alone.
			if not (director.start_scheduled(e, true) if action == &"next" else director.start(e)):
				if action == &"next":
					director.waiting = e  # a scheduled event is not lost: it waits like one that came on time
					return ConsoleResult.line("%s waits: %d of %d ships in play, or its pools are spent" % [e.summary(),
							director.alive_count(), director.cap()])
				if not director.has_prey(e):
					return ConsoleResult.failure("%s: Raiders keep away from %s, and there is nobody else near" % [e.summary(),
							director.fear.flown().targetable.display_name])
				return ConsoleResult.failure("%s does not fit: %d of %d ships in play, or its pools are spent" % [e.summary(),
						director.alive_count(), director.cap()])
			return ConsoleResult.line("started %s%s" % [director.last_event.summary(), during])
	return ConsoleResult.line(_status(director))


static func _run_capital(director: EncounterDirector, action: StringName, id: String) -> ConsoleResult:
	var capital: CapitalEncounters = director.capital
	if capital == null:
		return ConsoleResult.failure("this scenario has no capital encounters")
	if action == &"status" or action == &"force" and id.is_empty():
		return ConsoleResult.line("capital encounters: %s; %s; built: %s; there are: %s" % [
				"in play: %s" % capital.event["id"] if not capital.event.is_empty() else "next in %.0f s" % capital.due_in_s,
				"on" if director.on else "off", ", ".join(capital.built_ids()), ", ".join(capital.ids())])
	if action != &"force":
		return ConsoleResult.failure("encounters force capital <id>, or encounters status capital")
	if not director.on:
		return ConsoleResult.failure("encounters are off (encounters on first)")
	var during: String = FreeFlightEvents.note(director.services)
	var why: String = capital.force(StringName(id))
	return ConsoleResult.line("started %s%s" % [id, during]) if why.is_empty() else ConsoleResult.failure(why)


static func _status(director: EncounterDirector) -> String:
	var parts := PackedStringArray(["encounters %s" % ("on" if director.on else "off")])
	parts.append("%d of %d ships in play (%d raiders, %d patrol, %d traffic)" % [director.alive_count(), director.cap(),
			director.alive_of(&"raid"), director.alive_of(&"patrol"), director.alive_of(&"traffic")])
	parts.append("switches: civilian %s, allied %s, enemy %s" % ["on" if director.kind_on(&"traffic") else "off",
			"on" if director.kind_on(&"patrol") else "off", "on" if director.kind_on(&"raid") else "off"])
	if director.plan != null:
		parts.append("next #%d in %.0f s" % [director.next_index, director.next_in_s()])
	if director.capital != null:
		parts.append("capital: %s" % (str(director.capital.event["id"]) if not director.capital.event.is_empty()
				else "next in %.0f s" % director.capital.due_in_s))
	parts.append("in progress: %s" % (director.events.now().summary() if not director.events.is_free() else "none"))
	if director.waiting != null:
		parts.append("waiting: %s" % director.waiting.summary())
	return "; ".join(parts)
