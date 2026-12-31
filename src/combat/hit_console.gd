class_name HitConsole
extends RefCounted
## The hit resolver's console (architecture §6.4), registered by the `HitResolver` that owns it: provider `combat`
## (`projectiles`, `hits`, `mines_struck`, `last_hit`, `pairs_tested`, `pairs_visited`, `hit_path`, `resolve_us`) and commands
## `damage <amount> [player|target] [bearing_deg]`, `heal [player|target|all]` and `transponder`. `resolve_us` is wall clock, a profiling
## readout. It also registers the faction entries (`FactionConsole`), because `Factions` is static and has no node of its own.

const TARGET_CHOICES: Array[StringName] = [&"player", &"target"]
const HEAL_CHOICES: Array[StringName] = [&"player", &"target", &"all"]
const TRANSPONDER_ACTIONS: Array[StringName] = [&"reveal", &"hide"]


static func register(resolver: HitResolver) -> void:
	DebugConsole.registry.register_provider(&"combat", ConsoleVars.new({
		&"projectiles": {"get": func() -> int: return resolver.projectiles_last_tick, "doc": "Bolts in flight at the last tick's resolve"},
		&"hits": {"get": func() -> int: return resolver.hits_total, "doc": "Hits resolved this session"},
		&"mines_struck": {"get": func() -> int: return resolver.mines_struck, "doc": "Mines a shot set off this session (M7-T64)"},
		&"last_hit": {"get": func() -> String: return resolver.last_hit, "doc": "The last hit: shooter -> target, damage"},
		&"pairs_tested": {"get": func() -> int: return resolver.pairs_tested,
				"doc": "Bolt and ship pairs swept on the last tick (past the distance cull)"},
		&"pairs_visited": {"get": func() -> int: return resolver.pairs_visited,
				"doc": "Bolt and ship pairs the broad phase put to the distance cull on the last tick (the work)"},
		&"hit_path": {"get": func() -> String: return String(resolver.broad_phase.path()),
				"doc": "Which code finds the pairs worth sweeping: native, or none without the library"},
		&"source": {"get": func() -> String: return String(resolver.source()),
				"doc": "Where the last tick's hulls and bolts came from: core (the native core's rows, M4-T15), or none with no core in the tree"},
		&"gather_us": {"get": func() -> int: return resolver.gather_us, "unit": "us",
				"doc": "Cost of the last tick's gather of hulls and bolts (profiling only, wall clock)"},
		&"resolve_us": {"get": func() -> int: return resolver.resolve_us, "unit": "us",
				"doc": "Cost of the last tick's resolve (profiling only, wall clock)"},
	}), resolver)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"damage",
			"Hit the player or the selected target with no shooter (god mode applies to the player)",
			[ConsoleArg.float_required(&"amount", 0.0), ConsoleArg.enum_optional(&"who", TARGET_CHOICES, &"player"),
			ConsoleArg.float_optional(&"bearing_deg", NAN)]),
			func(args: Dictionary) -> ConsoleResult: return _damage(resolver, args), resolver)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"heal", "Restore the player's, the target's or every hull",
			[ConsoleArg.enum_optional(&"who", HEAL_CHOICES, &"player")]),
			func(args: Dictionary) -> ConsoleResult: return _heal(resolver, args), resolver)
	DebugConsole.registry.register_provider(&"factions", FactionConsole.provider(), resolver)
	DebugConsole.registry.register_command(FactionConsole.command(), FactionConsole.run, resolver)
	DebugConsole.registry.register_command(ConsoleCommand.new(&"transponder",
			"Reveal or hide (M10-T02) the transponder of a ship whose faction broadcasts another's: the selected target, the player or all",
			[ConsoleArg.enum_required(&"action", TRANSPONDER_ACTIONS), ConsoleArg.enum_optional(&"who", HEAL_CHOICES, &"target")]),
			func(args: Dictionary) -> ConsoleResult: return _transponder(resolver, args), resolver)


# The player's hull (the one that respects god mode).
static func _player_damageable(tree: SceneTree) -> Damageable:
	for node: Node in tree.get_nodes_in_group(Damageable.GROUP):
		var damageable := node as Damageable
		if damageable != null and damageable.respects_god_mode:
			return damageable
	return null


# The hull of the ship the player has selected, or null.
static func _target_damageable(tree: SceneTree) -> Damageable:
	var player: Damageable = _player_damageable(tree)
	var ship := player.body() as Ship if player != null else null
	if ship == null or not ship.targeting.system.has_selection():
		return null
	var selected_id: int = ship.targeting.selected_id()
	if not is_instance_id_valid(selected_id):
		return null
	var targetable := instance_from_id(selected_id) as Targetable
	return Damageable.of(targetable.get_parent()) if targetable != null else null


static func _damage(resolver: HitResolver, args: Dictionary) -> ConsoleResult:
	var who: StringName = StringName(args[&"who"])
	var tree: SceneTree = resolver.get_tree()
	var damageable: Damageable = _player_damageable(tree) if who == &"player" else _target_damageable(tree)
	if damageable == null:
		return ConsoleResult.failure("no %s hull to damage" % who)
	var body: Node3D = damageable.body()
	# Clockwise from the bow, as seen from above; without one, no side.
	var bearing: float = deg_to_rad(float(args[&"bearing_deg"]))
	var from: Vector3 = Vector3.ZERO if is_nan(bearing) else body.global_basis * Vector3(sin(bearing), 0.0, -cos(bearing))
	var info := HitInfo.new(body.get_instance_id(), 0, &"", float(args[&"amount"]), body.global_position + from, Vector3.ZERO, 0.0,
			HitInfo.CAUSE_CONSOLE)
	resolver.apply_console_hit(damageable, info)
	return ConsoleResult.line("%s: %.1f applied of %.1f, hull %.1f / %.1f%s" % [who, info.applied, info.damage,
			damageable.hull.hp, damageable.hull.max_hp, " (destroyed)" if damageable.hull.destroyed else ""])


static func _transponder(resolver: HitResolver, args: Dictionary) -> ConsoleResult:
	var who: StringName = StringName(args[&"who"])
	var tree: SceneTree = resolver.get_tree()
	var ships: Array[Targetable] = []
	match who:
		&"all":
			for node: Node in tree.get_nodes_in_group(Targetable.GROUP):
				if node is Targetable:
					ships.append(node as Targetable)
		&"player":
			var hull: Damageable = _player_damageable(tree)
			if hull != null:
				ships.append(Targetable.of(hull.body()))
		_:
			var damageable: Damageable = _target_damageable(tree)
			if damageable != null:
				ships.append(Targetable.of(damageable.body()))
	return TransponderConsole.apply(StringName(args[&"action"]), ships)


static func _heal(resolver: HitResolver, args: Dictionary) -> ConsoleResult:
	var who: StringName = StringName(args[&"who"])
	var tree: SceneTree = resolver.get_tree()
	var healed: Array[Damageable] = []
	match who:
		&"all":
			for node: Node in tree.get_nodes_in_group(Damageable.GROUP):
				if node is Damageable:
					healed.append(node as Damageable)
		&"target":
			var target: Damageable = _target_damageable(tree)
			if target != null:
				healed.append(target)
		_:
			var player: Damageable = _player_damageable(tree)
			if player != null:
				healed.append(player)
	if healed.is_empty():
		return ConsoleResult.failure("no %s hull to heal" % who)
	for damageable: Damageable in healed:
		damageable.restore()
	return ConsoleResult.line("restored %d hull(s)" % healed.size())
