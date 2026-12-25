class_name CollapserConsole
extends RefCounted
## The `collapser` provider and command: the big Shadow hulls' shot into a jump point (`JumpCollapser`). `collapser fire` makes the nearest one
## in range fire at the nearest open way out, whoever's it is, to look at it.

const PROVIDER: StringName = &"collapser"
const ACTIONS: Array[StringName] = [&"info", &"fire"]

var collapser: JumpCollapser = null


func _init(p_collapser: JumpCollapser) -> void:
	collapser = p_collapser


func register() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"balls": {"get": func() -> int: return collapser.shots().size(), "type": TYPE_INT, "doc": "Balls growing, flying or in a funnel now"},
		&"stage": {"get": func() -> String: return collapser.shots()[0].describe() if not collapser.shots().is_empty() else "none",
				"doc": "The oldest of them: whose, what it does, seconds left of that"},
		&"recharges": {"get": func() -> String: return ", ".join(_recharges()) if not _recharges().is_empty() else "none",
				"doc": "Each ship with this weapon: ready, or the seconds until it can fire again"},
		&"fired": {"get": func() -> int: return collapser.fired_count, "type": TYPE_INT, "doc": "Balls fired so far"},
		&"hits": {"get": func() -> int: return collapser.hits, "type": TYPE_INT, "doc": "Jump points and gate vortices hit"},
		&"collapses": {"get": func() -> int: return collapser.collapses, "type": TYPE_INT, "doc": "Of those, collapsed by it"},
		&"kills": {"get": func() -> int: return collapser.kills, "type": TYPE_INT, "doc": "Ships destroyed by the collapses"},
		&"broke_off": {"get": func() -> int: return collapser.broke_off, "type": TYPE_INT, "doc": "Computer ships that broke off in time at a ship's point"},
		&"fizzled": {"get": func() -> int: return collapser.fizzled, "type": TYPE_INT, "doc": "Balls that went out with nothing hit"},
		&"gate_out_s": {"get": _gate_out_s, "type": TYPE_FLOAT, "unit": "s", "doc": "How much longer a gate is out of action (0: none is)"},
	}), collapser)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"The Shadows' shot into a jump point: info, fire (the nearest battlecrab in range, at the nearest open way out)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info")]), _cmd, collapser)


func _cmd(args: Dictionary) -> ConsoleResult:
	if StringName(args[&"action"]) == &"fire":
		return _fire()
	var lines := PackedStringArray()
	for shot: CollapseShot in collapser.shots():
		lines.append(shot.describe())
	lines.append_array(_recharges())
	lines.append("%d fired, %d hits, %d collapses, %d ships destroyed, %d broke off, %d went out" % [collapser.fired_count, collapser.hits,
			collapser.collapses, collapser.kills, collapser.broke_off, collapser.fizzled])
	return ConsoleResult.success(lines)


# Every ship with the weapon and its seconds left.
func _recharges() -> PackedStringArray:
	var out := PackedStringArray()
	var brains: CapitalBrains = CapitalBrains.of(collapser.get_parent())
	for ship: CapitalShip in brains.ships() if brains != null else ([] as Array[CapitalShip]):
		if is_instance_valid(ship) and JumpCollapser.muzzle_of(ship) != Vector3.ZERO:
			var left_s: float = collapser.recharge_left_s(ship)
			out.append("%s: %s" % [ship.targetable.display_name, "recharges, %.0f s" % ceilf(left_s) if left_s > 0.0 else "ready"])
	return out


func _fire() -> ConsoleResult:
	var brains: CapitalBrains = CapitalBrains.of(collapser.get_parent())
	var why: String = "no ship with this weapon (capital spawn shadow_battlecrab)"
	var best_m: float = INF
	var by: CapitalShip = null
	var at: JumpVortex = null
	for ship: CapitalShip in brains.ships() if brains != null else ([] as Array[CapitalShip]):
		if JumpCollapser.muzzle_of(ship) == Vector3.ZERO:
			continue
		why = "no open way out in range"
		for node: Node in collapser.get_tree().get_nodes_in_group(JumpVortex.GROUP):
			var vortex := node as JumpVortex
			var away_m: float = ship.global_position.distance_to(vortex.true_frame().origin)
			if vortex.is_active() and vortex.direction == JumpVortex.Direction.DEPARTURE and away_m < best_m:
				best_m = away_m
				by = ship
				at = vortex
	if by != null:
		why = collapser.fire_at(by, at)
	return ConsoleResult.line("%s fires" % by.targetable.display_name) if why.is_empty() else ConsoleResult.failure("collapser fire: " + why)


func _gate_out_s() -> float:
	var most: float = 0.0
	for node: Node in collapser.get_tree().get_nodes_in_group(Jumpgate.GROUP):
		most = maxf(most, (node as Jumpgate).out_left_s())
	return most
