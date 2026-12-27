class_name PlatformConsole
extends RefCounted
## The `platform` provider and command (`info.md`): the hulls that hold a post (`CapitalPost`) and a way to lay a group of them ahead of the
## player (`PlatformMesh`). `CapitalFlight` registers it.

const PROVIDER: StringName = &"platform"
const COMMAND: StringName = &"platform"
const ACTIONS: Array[StringName] = [&"list", &"lay", &"push", &"clear"]
## How far ahead of the player the middle of a group lies, m, unless told.
const AHEAD_M: float = 3000.0
const COUNT: int = 4

var flight: CapitalFlight = null


func _init(p_flight: CapitalFlight) -> void:
	flight = p_flight


func register() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"count": {"get": func() -> int: return posts().size(), "type": TYPE_INT, "doc": "Platforms that hold a post, wrecks left out"},
		&"names": {"get": func() -> String: return ", ".join(posts().map(func(p: CapitalPost) -> String: return p.ship.targetable.display_name)),
				"doc": "Their names"},
		&"off_m": {"get": func() -> float: return posts().reduce(func(most: float, p: CapitalPost) -> float: return maxf(most, p.off_m()), 0.0),
				"type": TYPE_FLOAT, "unit": "m", "doc": "How far the one farthest from its place is from it"},
		&"fighting": {"get": func() -> int: return posts().filter(_fights).size(), "type": TYPE_INT, "doc": "How many face a target"},
	}), flight)
	DebugConsole.registry.register_command(ConsoleCommand.new(COMMAND,
			"Platforms: list, lay <type>[:<faction>] [count] [shape: %s] [spacing_m] [ahead_m] (a group ahead of the player), " % "|".join(PlatformMesh.SHAPES)
			+ "push <m/s> (knocks each off its place), clear",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"list"), ConsoleArg.string_optional(&"type"), ConsoleArg.int_optional(&"count", COUNT, 1, PlatformMesh.MOST),
			ConsoleArg.string_optional(&"shape", PlatformMesh.SHAPES[0]), ConsoleArg.float_optional(&"spacing_m", PlatformMesh.SPACING_M, PlatformMesh.LEAST_M),
			ConsoleArg.float_optional(&"ahead_m", AHEAD_M, 0.0)]), _cmd, flight)


## The platforms in play in this World, wrecks left out.
func posts() -> Array[CapitalPost]:
	var out: Array[CapitalPost] = []
	for node: Node in flight.get_tree().get_nodes_in_group(CapitalPost.GROUP):
		var post := node as CapitalPost
		if post.ship.world == flight.get_parent() and FleetGroup.is_in_play(post.ship) and not post.ship.is_hulk():
			out.append(post)
	return out


func _cmd(args: Dictionary) -> ConsoleResult:
	match StringName(args[&"action"]):
		&"lay":
			return _lay(args)
		&"push":
			return _push(String(args[&"type"]))
		&"clear":
			var gone: Array[CapitalPost] = posts()
			for post: CapitalPost in gone:
				post.ship.queue_free()
			return ConsoleResult.line("%d platforms cleared" % gone.size())
	var lines := PackedStringArray()
	for post: CapitalPost in posts():
		lines.append("%s: %.1f m off its place, hull %.0f %%, %s" % [post.ship.targetable.display_name, post.off_m(),
				100.0 * post.ship.damageable.hull.fraction(), "fights" if _fights(post) else "waits"])
	lines.append("%d platforms" % lines.size())
	return ConsoleResult.success(lines)


func _lay(args: Dictionary) -> ConsoleResult:
	var parts: PackedStringArray = String(args[&"type"]).split(":", false, 1)
	var entry: Dictionary = {"type": parts[0] if not parts.is_empty() else "", "count": int(args[&"count"]), "shape": String(args[&"shape"]),
			"spacing_m": float(args[&"spacing_m"])}
	if parts.size() > 1:
		entry["faction"] = parts[1]
	var world: WorldFrame = flight.get_parent() as WorldFrame
	var player: Combatant = AiPilotDriver.player
	if world == null or player == null or not is_instance_valid(player.ship):
		return ConsoleResult.failure("platform lay: no player to place them by")
	var bow: Vector3 = -player.ship.global_basis.z
	entry["forward"] = [-bow.x, -bow.y, -bow.z]
	var wrong: String = PlatformMesh.problem(entry)
	if not wrong.is_empty():
		return ConsoleResult.failure("platform lay: %s" % wrong)
	var laid: Array[CapitalShip] = PlatformMesh.spawn(world, entry, world.to_universe(player.ship.global_position + bow * float(args[&"ahead_m"])))
	if laid.is_empty():
		return ConsoleResult.failure("platform lay: %s is not generated (scripts/gen_assets.sh, then import)" % entry["type"])
	return ConsoleResult.line("%d platforms laid, %.0f m apart, %.0f m ahead" % [laid.size(), entry["spacing_m"], args[&"ahead_m"]])


# Gives each platform `speed` m/s sideways, as a ram would, to watch it come back.
func _push(speed: String) -> ConsoleResult:
	if not speed.is_valid_float():
		return ConsoleResult.failure("platform push <m/s>")
	for post: CapitalPost in posts():
		post.ship.linear_velocity += post.ship.global_basis.x * float(speed)
	return ConsoleResult.line("%d platforms pushed at %s m/s" % [posts().size(), speed])


static func _fights(post: CapitalPost) -> bool:
	var brains: CapitalBrains = CapitalBrains.of(post.ship.get_parent())
	return brains != null and StringName(brains.brain_state(post.ship).get("state", &"")) == &"engage"
