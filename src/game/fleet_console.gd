class_name FleetConsole
extends RefCounted
## The `fleet` command and the `fleets` provider: which fleets there are and which are in the scene, one brought in ahead of the
## player by any arrival, and one sent away.

const COMMAND: StringName = &"fleet"
const PROVIDER: StringName = &"fleets"
const ACTIONS: Array[StringName] = [&"info", &"list", &"spawn", &"leave"]
## How far ahead of the player a fleet gathers unless told, m.
const AHEAD_M: float = 8000.0

var spawner: FleetSpawner = null


func _init(p_spawner: FleetSpawner) -> void:
	spawner = p_spawner


func register() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"count": {"get": func() -> int: return spawner.groups.size(), "type": TYPE_INT, "doc": "Fleets brought into this scene so far"},
		&"fleets": {"get": func() -> String: return "; ".join(_lines()), "doc": "Each one: its file, side, state (waiting, arriving, spreading, here), warships and loose craft left"},
		&"points": {"get": func() -> int: return spawner.groups.reduce(func(n: int, g: FleetGroup) -> int: return n + g.points_opened, 0),
				"type": TYPE_INT, "doc": "Jump points they came out of: one a fleet"},
		&"files": {"get": func() -> String: return ", ".join(PackedStringArray(FleetData.ids())), "doc": "The fleets of data/fleets"},
	}), spawner)
	DebugConsole.registry.register_command(ConsoleCommand.new(COMMAND,
			"Fleets: info, list, spawn <id[:faction]> [placed|jump|gate] [ahead_m], leave [id]",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info"), ConsoleArg.string_optional(&"id"),
					ConsoleArg.enum_optional(&"arrive", FleetData.ARRIVALS, FleetData.PLACED),
					ConsoleArg.float_optional(&"ahead_m", AHEAD_M)]), _cmd, spawner)


func _cmd(args: Dictionary) -> ConsoleResult:
	var id: String = str(args[&"id"]) if args[&"id"] != null else ""
	match StringName(args[&"action"]):
		&"list":
			var lines := PackedStringArray()
			for each: StringName in FleetData.ids():
				var fleet: Variant = FleetData.load_fleet(each)
				lines.append("%s: %s" % [each, FleetData.roster(fleet) if fleet is Dictionary else str(fleet)])
			return ConsoleResult.success(lines)
		&"spawn":
			return _spawn(id, StringName(args[&"arrive"]), float(args[&"ahead_m"]))
		&"leave":
			var group: FleetGroup = spawner.find(id)
			if group == null:
				return ConsoleResult.failure("fleet leave: no fleet '%s' in the scene" % id)
			var why: String = spawner.leave(group)
			return ConsoleResult.line("%s leaves" % group.label) if why.is_empty() else ConsoleResult.failure("fleet leave: %s" % why)
	return ConsoleResult.success(_lines()) if not spawner.groups.is_empty() else ConsoleResult.line("no fleets")


# A fleet ahead of the player, across its bow's way and facing it.
func _spawn(id_text: String, arrive: StringName, ahead_m: float) -> ConsoleResult:
	var parts: PackedStringArray = id_text.split(":", false, 1)
	var fleet: Variant = FleetData.load_fleet(StringName(parts[0]) if not parts.is_empty() else &"")
	if fleet is String:
		return ConsoleResult.failure("fleet spawn: %s" % fleet)
	var faction: StringName = StringName(parts[1]) if parts.size() > 1 else (fleet as Dictionary)["faction"]
	if not Factions.is_known(faction):
		return ConsoleResult.failure("fleet spawn: no side '%s'" % faction)
	var player: Ship = spawner.services.ship
	if player == null:
		return ConsoleResult.failure("fleet spawn: no player to place it by")
	var ahead: Vector3 = -player.global_basis.z
	var group: FleetGroup = spawner.add({"fleet": fleet, "faction": faction, "arrive": arrive, "forward": -ahead,
			"at": spawner.services.world.to_universe(player.global_position + ahead * maxf(ahead_m, 0.0))})
	return ConsoleResult.line("%s: %s, by %s" % [group.label, FleetData.roster(fleet), group.arrive])


func _lines() -> PackedStringArray:
	var out := PackedStringArray()
	for group: FleetGroup in spawner.groups:
		out.append(group.describe())
	return out
