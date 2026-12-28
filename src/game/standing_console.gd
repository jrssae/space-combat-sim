class_name StandingConsole
extends RefCounted
## The console of the player's standing: provider and command `standing`, registered by the `PlayerStanding` that owns them.

const PROVIDER: StringName = &"standing"
const COMMANDS: Array[StringName] = [&"info", &"on", &"off", &"warn", &"hostile", &"mayday", &"clear"]


static func register(his: PlayerStanding) -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"on": {"get": func() -> bool: return his.is_on(), "doc": "Hits on ships that are not his enemies count"},
		&"side": {"get": func() -> String: return String(his.own_side()), "doc": "The side he flies for"},
		&"warned": {"get": func() -> String: return _warned(his), "doc": "Factions that warned him for an attack"},
		&"hostile": {"get": func() -> String: return _listed(his.foes()), "doc": "Factions that turned on him"},
		&"renegade": {"get": func() -> bool: return his.is_renegade(), "doc": "The Earth Alliance is among them"},
		&"kin": {"get": func() -> String: return _or_none(his.kin()), "doc": "The people of his ship, who ask him into their fights"},
		&"ally": {"get": func() -> String: return _or_none(his.ally),
				"doc": "The people he fights beside in a ship of theirs, until that fight is over"},
		&"attacks": {"get": func() -> int: return his.attacks, "doc": "Hits on the ship he had selected"},
		&"accidents": {"get": func() -> int: return his.accidents, "doc": "Accidents counted"},
		&"fights": {"get": func() -> String: return _or_none(", ".join(his.fights.going())),
				"doc": "Fights going on that are not his, or that his kin are in"},
		&"last_line": {"get": func() -> String: return _or_none(his.last_line), "doc": "The last call"},
	}), his)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"How the factions stand to the player: info, on, off, clear, warn <faction>, hostile <faction>, mayday (the nearest civilian ship calls for help)",
			[ConsoleArg.enum_optional(&"action", COMMANDS, &"info"), ConsoleArg.string_optional(&"faction", "")]),
			func(args: Dictionary) -> ConsoleResult: return _run(his, args), his)


static func _run(his: PlayerStanding, args: Dictionary) -> ConsoleResult:
	var faction := StringName(String(args[&"faction"]).strip_edges())
	match StringName(args[&"action"]):
		&"on", &"off":
			his.on = StringName(args[&"action"]) == &"on"
		&"clear":
			his.clear()
		&"warn":
			if not Factions.is_known(faction):
				return ConsoleResult.failure("standing warn <faction>")
			his.rule.warn(faction, SimClock.now())
		&"mayday":
			var at: Vector3 = his.services.ship.global_position
			var ships: Array[StandingMaydays.Civilian] = his._scene.in_hearing({}, 0.0)
			ships.sort_custom(func(a: StandingMaydays.Civilian, b: StandingMaydays.Civilian) -> bool:
				return TierDirector.flying_position(a.marker.get_parent() as Node3D).distance_to(at) \
						< TierDirector.flying_position(b.marker.get_parent() as Node3D).distance_to(at))
			if ships.is_empty() or not his._call("under_fire", ships[0].marker):
				return ConsoleResult.failure("no civilian ship in hearing, or no room on the radio")
			his.maydays.called(ships[0], SimClock.now())
			return ConsoleResult.line("%s calls for help" % ships[0].marker.display_name)
		&"hostile":
			var why: String = his.turn(faction)
			if not why.is_empty():
				return ConsoleResult.failure(why)
	return ConsoleResult.line("standing %s, side %s; warned: %s; hostile: %s; ally: %s%s" % ["on" if his.is_on() else "off", his.own_side(),
			_warned(his), _listed(his.foes()), _or_none(his.ally), "; renegade" if his.is_renegade() else ""])


static func _warned(his: PlayerStanding) -> String:
	return _listed(Factions.table().ids().filter(func(faction: StringName) -> bool: return his.standing_of(faction) == &"warned"))


static func _listed(factions: Array) -> String:
	return _or_none(", ".join(PackedStringArray(factions)))


static func _or_none(text: String) -> String:
	return text if not text.is_empty() else "none"
