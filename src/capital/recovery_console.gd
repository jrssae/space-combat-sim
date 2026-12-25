class_name RecoveryConsole
extends RefCounted
## The `recovery` provider and command: the healing and the shock (`CapitalRecovery`) of the `capital` command's focused ship.
## `recovery shock [s]` puts it into shock, `recovery heal [s]` runs that much healing at once, and `recovery on|off` makes any
## hull heal as an organic one, or stops it, to try the rule on a ship whose hull does not.

const PROVIDER: StringName = &"recovery"
const ACTIONS: Array[StringName] = [&"info", &"shock", &"heal", &"on", &"off"]
const HEAL_S: float = 10.0
## Whose shock and healing `shock` and `on` give any ship.
const SHOCKED_FACTION: StringName = &"shadows"
const ORGANIC_HULL: StringName = &"shadow_battlecrab"
## The longest `heal` takes, s.
const MOST_S: float = 3600.0

var recovery: CapitalRecovery = null


func _init(p_recovery: CapitalRecovery) -> void:
	recovery = p_recovery


func register() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"healers": {"get": func() -> int: return recovery.healer_count(), "type": TYPE_INT, "doc": "Capital ships that heal"},
		&"rate": {"get": func() -> float: return _healing("rate"), "type": TYPE_FLOAT,
				"doc": "The focused capital's healing, hull points a second (0: it does not heal)"},
		&"healed": {"get": func() -> float: return _healing("healed"), "type": TYPE_FLOAT, "doc": "Points it has healed so far"},
		&"limit": {"get": func() -> float: return _healing("limit"), "type": TYPE_FLOAT,
				"doc": "The hull points it heals up to until it is repaired"},
		&"healable": {"get": func() -> float: return _focused().damage.healable() if _focused() != null else 0.0, "type": TYPE_FLOAT,
				"doc": "Hull points it can still heal"},
		&"quiet": {"get": func() -> int: return int(_healing("quiet")), "type": TYPE_INT, "doc": "Its wounds that are healing now"},
		&"shock_left_s": {"get": func() -> float: return recovery.shock_left_s(_focused()), "type": TYPE_FLOAT,
				"doc": "Seconds it still is in shock (0: it is not)"},
		&"away": {"get": func() -> int: return recovery.comeback.away().size(), "type": TYPE_INT, "doc": "Ships that withdrew and may come back"},
		&"turned_back": {"get": func() -> int: return recovery.comeback.turned_back, "type": TYPE_INT,
				"doc": "Ships that turned back on their way out"},
		&"came_back": {"get": func() -> int: return recovery.comeback.came_back, "type": TYPE_INT,
				"doc": "Ships that came back out of a jump point"},
		&"step_us": {"get": func() -> int: return recovery.last_us, "type": TYPE_INT,
				"doc": "Wall-clock cost of the last tick of healing, us (a readout)"},
	}), recovery)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"A capital's healing and shock: info, shock [s] (8), heal [s] (10, every ship that heals), on (it heals as an organic hull), off",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info"), ConsoleArg.float_optional(&"seconds", null, 0.0, MOST_S)]), _cmd, recovery)


func _cmd(args: Dictionary) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ConsoleResult.failure("recovery: no capital ship (capital spawn ea_omega)")
	var seconds: Variant = args[&"seconds"]
	match StringName(args[&"action"]):
		&"shock":
			recovery.shock(ship, float(seconds) if seconds != null else CapitalData.shock_s(SHOCKED_FACTION))
		&"heal":
			var steps: int = ceili((float(seconds) if seconds != null else HEAL_S) / CapitalRecovery.STEP_S)
			for i: int in steps:
				recovery.heal(CapitalRecovery.STEP_S)
		&"on":
			recovery.join(ship, CapitalData.healing_rule(ORGANIC_HULL))
		&"off":
			recovery.join(ship, {"rate": 0.0})
	return ConsoleResult.line(_describe(ship))


func _describe(ship: CapitalShip) -> String:
	var s: Dictionary = recovery.state(ship)
	var text: String = "%s: does not heal" % ship.targetable.display_name
	if not s.is_empty():
		text = "%s: heals %.1f points a second, %.0f healed so far, up to a hull of %.0f, %d wounds healing%s" % [ship.targetable.display_name,
				float(s["rate"]) * ship.damage.hull_max, s["healed"], s["limit"], s["quiet"], " (paused)" if bool(s["paused"]) else ""]
	var left: float = recovery.shock_left_s(ship)
	return text + (", in shock for %.1f s" % left if left > 0.0 else "")


# Field `key` of the focused ship's healing, 0 without; its rate in points a second.
func _healing(key: String) -> float:
	var ship: CapitalShip = _focused()
	var s: Dictionary = recovery.state(ship) if ship != null else {}
	return float(s.get(key, 0.0)) * (ship.damage.hull_max if key == "rate" and ship != null else 1.0)


func _focused() -> CapitalShip:
	var flight: CapitalFlight = CapitalFlight.of(recovery.get_parent())
	return flight.focused() if flight != null else null
