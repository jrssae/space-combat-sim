class_name StealthConsole
extends RefCounted
## The `stealth` provider and command: which ships are stealthy, who has the lock on them, and whether the player's own is seen.
## `stealth set <none|big|small> [target|player]` gives any ship a Minbari one's stealth, or takes it away, to try the rule.

const PROVIDER: StringName = &"stealth"
const ACTIONS: Array[StringName] = [&"info", &"set"]
const LEVELS: Array[StringName] = [&"none", &"big", &"small"]
const WHO: Array[StringName] = [&"target", &"player"]
const SPOTTED: Array[String] = ["none", "hidden", "spotted"]


static func register(sim: SimCore) -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"ships": {"get": func() -> int: return int(sim.core.stealthy_count()), "type": TYPE_INT, "doc": "Stealthy ships known, parked ones too"},
		&"locks": {"get": func() -> PackedStringArray: return _locks(sim), "doc": "The locks sides share: ship, the side that has it, the ship it comes from"},
		&"target": {"get": func() -> String: return _target_lock(sim), "type": TYPE_STRING,
				"doc": "The player's lock on its selection: not needed, own, from a friend by name, held (no one has it any more), or none"},
		&"giving": {"get": func() -> bool: return _state(sim)[Stealth.Lock.I_GIVE] != 0, "type": TYPE_BOOL, "doc": "A friend near the player's selection has the lock only through the player"},
		&"own": {"get": func() -> String: return SPOTTED[Stealth.spotted(_body_id(_player(sim)))], "type": TYPE_STRING,
				"doc": "The player's own stealth: none, hidden, or spotted (an enemy has the lock)"},
		&"step_us": {"get": func() -> int: return Stealth.step_us, "type": TYPE_INT, "unit": "us",
				"doc": "Wall-clock cost of the last tick's locks (a readout)"},
	}), sim)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"Stealth: info, or set none, big (6 km for a warship, 3 km for a fighter, shared) or small (3 and 1.2 km) on the target or the player",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info"), ConsoleArg.enum_optional(&"level", LEVELS, &"none"),
			ConsoleArg.enum_optional(&"who", WHO, &"target")]),
			func(args: Dictionary) -> ConsoleResult: return _cmd(sim, args), sim)


static func _cmd(sim: SimCore, args: Dictionary) -> ConsoleResult:
	var player: Targetable = _player(sim)
	if StringName(args[&"action"]) == &"set":
		var ship: Targetable = player if StringName(args[&"who"]) == &"player" else _marker(_selected(player))
		if ship == null:
			return ConsoleResult.failure("stealth: no %s" % args[&"who"])
		ship.set_stealth(LEVELS.find(StringName(args[&"level"])) as Stealth.Level)
		return ConsoleResult.line("%s: stealth %s from the next tick" % [ship.display_name, args[&"level"]])
	return ConsoleResult.line("lock on the target: %s; own stealth: %s; shared locks: %s" % [_target_lock(sim),
			SPOTTED[Stealth.spotted(_body_id(player))], ", ".join(_locks(sim))])


static func _locks(sim: SimCore) -> PackedStringArray:
	var out := PackedStringArray()
	var flat: PackedInt64Array = sim.core.shared_locks()
	var sides: Array = sim.core.factions()
	for k: int in range(0, flat.size(), 3):
		out.append("%s: %s from %s" % [_name_of(flat[k]), sides[flat[k + 1]], _name_of(flat[k + 2])])
	return out


static func _target_lock(sim: SimCore) -> String:
	var state: PackedInt64Array = _state(sim)
	if state[Stealth.Lock.NEEDED] == 0:
		return "not needed"
	if state[Stealth.Lock.LOCKED] == 0:
		return "none"
	var giver: int = state[Stealth.Lock.GIVER]
	if giver == _body_id(_player(sim)):
		return "own"
	return "from %s" % _name_of(giver) if giver != 0 else "held"


static func _state(sim: SimCore) -> PackedInt64Array:
	var player: Targetable = _player(sim)
	return Stealth.lock_state(_body_id(player), _selected(player))


# The player's ship, a flown capital's hull among them.
static func _player(sim: SimCore) -> Targetable:
	for node: Node in sim.get_tree().get_nodes_in_group(Damageable.GROUP):
		var hull := node as Damageable
		if hull != null and hull.respects_god_mode and Targetable.of(hull.body()) != null:
			return Targetable.of(hull.body())
	return null


static func _selected(player: Targetable) -> int:
	var body: Node = player.get_parent() if player != null else null
	var ship: Ship = (body as CapitalShip).pilot if body is CapitalShip else body as Ship
	return ship.targeting.selected_id() if ship != null else 0


static func _marker(target_id: int) -> Targetable:
	return instance_from_id(target_id) as Targetable if target_id != 0 and is_instance_id_valid(target_id) else null


static func _body_id(marker: Targetable) -> int:
	return marker.get_parent().get_instance_id() if marker != null else 0


static func _name_of(body_id: int) -> String:
	var marker: Targetable = Targetable.of(instance_from_id(body_id) as Node) if body_id != 0 and is_instance_id_valid(body_id) else null
	return marker.display_name if marker != null else "no one now"
