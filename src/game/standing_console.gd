class_name StandingConsole
extends RefCounted
## The console of `PlayerStanding`: provider and command `standing`.

const PROVIDER: StringName = &"standing"
const COMMANDS: Array[StringName] = [&"info", &"on", &"off", &"warn", &"hostile", &"clear"]

var _of: PlayerStanding = null


func _init(of: PlayerStanding) -> void:
	_of = of


func register() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"on": {"get": func() -> bool: return _of.is_on(), "doc": "Hits on ships that are not his enemies count"},
		&"side": {"get": func() -> String: return String(_of.own_side()), "doc": "The side he flies for"},
		&"warned": {"get": func() -> String: return _names_of(&"warned"), "doc": "Factions that warned him for an attack"},
		&"hostile": {"get": func() -> String: return _names_of(&""), "doc": "Factions that turned on him"},
		&"renegade": {"get": func() -> bool: return _of.is_renegade(), "doc": "The Earth Alliance is among them"},
		&"kin": {"get": func() -> String: return String(_of.kin()) if not _of.kin().is_empty() else "none",
				"doc": "The people of his ship, who ask him into their fights"},
		&"ally": {"get": func() -> String: return String(_of.ally) if not _of.ally.is_empty() else "none",
				"doc": "The people he fights beside in a ship of theirs, until that fight is over"},
		&"attacks": {"get": func() -> int: return _of.attacks, "doc": "Hits on the ship he had selected"},
		&"accidents": {"get": func() -> int: return _of.accidents, "doc": "Accidents counted"},
		&"fights": {"get": func() -> String: return ", ".join(_of.fights.going()) if not _of.fights.going().is_empty() else "none",
				"doc": "Fights going on that are not his, or that his kin are in"},
		&"last_line": {"get": func() -> String: return _of.last_line if not _of.last_line.is_empty() else "none", "doc": "The last call"},
	}), _of)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"How the factions stand to the player: info, on, off, clear, warn <faction>, hostile <faction>",
			[ConsoleArg.enum_optional(&"action", COMMANDS, &"info"), ConsoleArg.string_optional(&"faction", "")]), _cmd, _of)


# The factions that stand to him as `standing`, or ("") those that turned on him.
func _names_of(standing: StringName) -> String:
	var out := PackedStringArray()
	for faction: StringName in (_of.foes() if standing.is_empty() else Factions.table().ids()):
		if standing.is_empty() or _of.standing_of(faction) == standing:
			out.append(String(faction))
	return ", ".join(out) if not out.is_empty() else "none"


func _cmd(args: Dictionary) -> ConsoleResult:
	var faction := StringName(String(args[&"faction"]).strip_edges())
	match StringName(args[&"action"]):
		&"on", &"off":
			_of.on = StringName(args[&"action"]) == &"on"
		&"clear":
			_of.clear()
		&"warn":
			if not Factions.is_known(faction):
				return ConsoleResult.failure("standing warn <faction>")
			_of.rule.warn(faction, SimClock.now())
		&"hostile":
			var why: String = _of.turn(faction)
			if not why.is_empty():
				return ConsoleResult.failure(why)
	return ConsoleResult.line("standing %s, side %s; warned: %s; hostile: %s; ally: %s%s" % ["on" if _of.is_on() else "off", _of.own_side(),
			_names_of(&"warned"), _names_of(&""), String(_of.ally) if not _of.ally.is_empty() else "none", "; renegade" if _of.is_renegade() else ""])
