class_name CapitalConsole
extends RefCounted
## The `capital` provider and command (M10-T07): the capital ships in play, one in focus (the newest by default), and ways to
## spawn one, set its helm, open its own jump point, list its sections and hurt a section or a mount (M10-T08), so the capital
## path can be driven from a live build; disable or scuttle one and list the hulks (M10-T10).

const PROVIDER: StringName = &"capital"
const ACTIONS: Array[StringName] = [&"info", &"list", &"spawn", &"helm", &"jump", &"focus", &"sections", &"damage",
		&"disable", &"scuttle", &"hulks", &"doors", &"lights", &"far", &"fade", &"parts", &"gather"]
## How far ahead of the player `capital spawn` places a ship, m, unless told.
const SPAWN_AHEAD_M: float = 2000.0

var flight: CapitalFlight = null
## The ship the provider describes and the commands act on; null takes the newest.
var focus: CapitalShip = null
var _points: JumpPointPool = null
var _spawned: int = 0
var _named: Dictionary = {}  # type -> how many of its names `spawn` has given


func _init(p_flight: CapitalFlight) -> void:
	flight = p_flight


func register() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"count": {"get": func() -> int: return _ships().size(), "type": TYPE_INT, "doc": "Capital ships in play"},
		&"names": {"get": func() -> String: return ", ".join(_names()), "doc": "Their names, in the order they came"},
		&"focus": {"get": func() -> String: return _focus_name(), "doc": "The one the other fields describe (capital focus <name>)"},
		&"type": {"get": func() -> String: return String(_focused().type_id) if _focused() != null else "",
				"doc": "Its catalogue type and class"},
		&"propulsion": {"get": _propulsion_text, "doc": "Reaction or gravitic (Q51), with retros or flipping to brake"},
		&"plumes": {"get": _plumes_text, "doc": "Its engines' light: how many burn, and how brightly (off: the hull draws none)"},
		&"retros": {"get": _retros_text, "doc": "Its own braking engines: how many burn, and how brightly (off: it brakes on stand-ins)"},
		&"jets": {"get": _jets_text, "doc": "Its maneuvering jets: how many burn, and how brightly (off: the hull has none)"},
		&"complement": {"get": _complement_text, "doc": "Its cradles' own fighters: clamped, out, launched so far (empty: it has none)"},
		&"speed_mps": {"get": func() -> float: return _focused().linear_velocity.length() if _focused() != null else 0.0,
				"type": TYPE_FLOAT, "doc": "Its speed in the World frame, m/s"},
		&"helm": {"get": _helm_text, "doc": "The helm: heading, the velocity it holds, flipping"},
		&"hull": {"get": func() -> float: return _focused().damageable.hull.fraction() if _focused() != null else 0.0,
				"type": TYPE_FLOAT, "doc": "Hull points left, 0 to 1"},
		&"last_section": {"get": func() -> String: return _focused().last_section if _focused() != null else "",
				"doc": "The section the last hit or ram landed on"},
		&"state": {"get": _state_text, "doc": "fighting, disabled or destroyed (and the section that blew), M10-T08"},
		&"sections": {"get": func() -> String: return "; ".join(_focused().damage.describe()) if _focused() != null else "",
				"doc": "Each section: kind, state (intact, damaged, disabled, destroyed), points left; and the hull's total"},
		&"power": {"get": func() -> float: return _focused().damage.power() if _focused() != null else 0.0, "type": TYPE_FLOAT,
				"doc": "Its reactors' power, 0 to 1 (a stage down below half a reactor's points; 0 for a hulk)"},
		&"thrust": {"get": func() -> float: return _focused().damage.thrust_fraction() if _focused() != null else 0.0,
				"type": TYPE_FLOAT, "doc": "The thrust it can give, 0 to 1: the live engines' share at the power left"},
		&"fire_rate": {"get": func() -> float: return _focused().damage.fire_rate() if _focused() != null else 0.0,
				"type": TYPE_FLOAT, "doc": "Its weapons' rate of fire: 1 while it has power, 0 for a hulk"},
		&"mounts": {"get": func() -> String: return _live_text(_focused().damage.live_mounts().size(), _focused().damage.mounts.size()) if _focused() != null else "",
				"doc": "Weapon mounts that work, of all"},
		&"bays": {"get": func() -> String: return _live_text(_focused().damage.live_bays().size(), _focused().damage.bay_sections.size()) if _focused() != null else "",
				"doc": "Launch bays that work, of all"},
		&"hulk": {"get": _hulk_text, "doc": "A disabled hull's wind-down (M10-T10): its stage (live, power lost, control lost, cold), its lights and drive left"},
		&"lights": {"get": func() -> bool: return _focused() != null and _focused().lights.on, "type": TYPE_BOOL,
				"doc": "Its outside lights are switched on (capital lights on|off); off, a disabled ship's stay out all the same"},
		&"gather": {"get": _gather_text, "doc": "The beams between its prongs, which carry its shield: how many stand, and what the shield has stopped (empty: it has none)"},
		&"parts": {"get": _parts_text, "doc": "Its parts with two poses: open, closed or on the way, and what holds them closed (empty: it has none)"},
		&"free_against": {"get": _free_text, "doc": "A station's: the sides its guns are free against (empty: nobody attacked it, or it is a ship)"},
		&"hulks": {"get": func() -> String: return "%d" % _live_hulks(),
				"doc": "Disabled hulks in play (no cap, M10-T10)"},
		&"collision": {"get": _collision_text, "doc": "Hull shapes, rotors, sections, and whether the core holds the surfaces"},
		&"broadcast_km": {"get": func() -> float: return _focused().targetable.broadcast_range_m / 1000.0 if _focused() != null else 0.0,
				"type": TYPE_FLOAT, "doc": "How far it is heard, km (by class)"},
		&"jump": {"get": _jump_text, "doc": "Whether it opens its own points, its drive, and its held point"},
		&"tier": {"get": func() -> bool: return _focused() != null and _focused().is_tier_parked(), "type": TYPE_BOOL,
				"doc": "It is a low-attention tier row now"},
		&"flight_us": {"get": func() -> int: return flight.last_us, "type": TYPE_INT,
				"doc": "Wall-clock cost of the last tick's capital flight, us (a readout)"},
		&"fade": {"get": _fade_text, "doc": "A Shadow ship on its way out or in: the stage, how far it is here (1 to 0), and whether nothing can hit it"},
		&"far_mesh": {"get": _far_text, "doc": "Far meshes (M10-T89): the mode (auto, full, far), how much farther the lens moves the swaps out, the live ones, and the focused hull's (triangles, swap distance)"},
	}), flight)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"Capital ships (M10-T07): info, list, spawn <type[:faction]> [ahead_m], helm <speed_mps> [yaw_deg], jump, focus <name>, sections, damage <section|mount|engine|bay> <amount>, disable, scuttle, hulks, doors <open|close>[:<bay>], lights [on|off], far [auto|full|far], fade <out|in>, parts [open|close|free]",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info"), ConsoleArg.string_optional(&"a"),
					ConsoleArg.float_optional(&"b", null)]), _cmd, flight)


func _cmd(args: Dictionary) -> ConsoleResult:
	var a: String = str(args[&"a"]) if args[&"a"] != null else ""
	match StringName(args[&"action"]):
		&"list":
			return ConsoleResult.line(", ".join(_names()) if not _ships().is_empty() else "no capital ships")
		&"spawn":
			return _spawn(StringName(a), float(args[&"b"]) if args[&"b"] != null else SPAWN_AHEAD_M)
		&"focus":
			for ship: CapitalShip in _ships():
				if ship.targetable.display_name == a or String(ship.name) == a:
					focus = ship
					return ConsoleResult.line("focus %s" % a)
			return ConsoleResult.failure("capital focus <%s>" % "|".join(_names()))
		&"helm":
			return _helm(a, args[&"b"])
		&"jump":
			return _jump()
		&"sections":
			return _sections()
		&"damage":
			return _damage(a, args[&"b"])
		&"disable":
			return _disable()
		&"scuttle":
			return _scuttle()
		&"hulks":
			return _hulks()
		&"fade":
			return _fade(a)
		&"doors":
			return _doors(a)
		&"lights":
			return _lights(a)
		&"far":
			return _far(a)
		&"parts":
			return _parts(a)
		&"gather":
			return _gather(a)
	var ship: CapitalShip = _focused()
	if ship == null:
		return ConsoleResult.line("no capital ships")
	return ConsoleResult.line("%s (%s): %s; %s; %s; hull %.2f; %s; %s" % [ship.targetable.display_name, ship.type_id,
			_state_text(), _propulsion_text(), _helm_text(), ship.damageable.hull.fraction(), _collision_text(), _jump_text()])


# How every far mesh is used, the capitals' and the freighters': by distance, never, always the last level, or always level 1, 2 and on;
# no argument says how it is now.
func _far(mode_text: String) -> ConsoleResult:
	if mode_text.is_empty():
		return ConsoleResult.line(_far_text())
	var mode: int = FarMeshRange.mode_named(mode_text)
	var level: int = FarMeshRange.level_named(mode_text)
	if mode < 0 and level < 0:
		return ConsoleResult.failure("capital far [auto|full|far|<level>]")
	if level >= 0:
		FarSwaps.set_mode(FarMeshRange.Mode.FAR, level)
	else:
		FarSwaps.set_mode(mode as FarMeshRange.Mode)
	return ConsoleResult.line(_far_text())


func _far_text() -> String:
	var text: String = "%s x%.2f, %d far meshes" % [FarMeshRange.mode_name(FarMeshRange.mode), FarSwaps.scale, FarSwaps.count()]
	var ship: CapitalShip = _focused()
	if FarMeshRange.mode == FarMeshRange.Mode.FAR and FarMeshRange.level != FarMeshRange.LAST_LEVEL:
		text = "level %d, %s" % [FarMeshRange.level + 1, text]
	if ship != null and ship.hull_piece != null and not ship.hull_piece.far_levels.is_empty():
		var levels: Array = ship.hull_piece.far_levels.map(func(lod: Dictionary) -> String:
			return "%d triangles from %.1f km" % [int(lod.get("triangles", 0)), FarMeshRange.begin_m(lod, FarMeshRange.Mode.AUTO, FarSwaps.scale) / 1000.0])
		text += "; %s hull %s" % [ship.targetable.display_name, ", ".join(PackedStringArray(levels))]
	return text


# The focused ship's sections, one a line, and what still works.
func _sections() -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ConsoleResult.failure("capital sections: no capital ship")
	var lines: PackedStringArray = ship.damage.describe()
	lines.append("%s; power %.2f, thrust %.2f, fire rate %.2f; mounts %s, bays %s" % [_state_text(), ship.damage.power(),
			ship.damage.thrust_fraction(), ship.damage.fire_rate(), _live_text(ship.damage.live_mounts().size(), ship.damage.mounts.size()),
			_live_text(ship.damage.live_bays().size(), ship.damage.bay_sections.size())])
	return ConsoleResult.success(lines)


# A hit of `amount` with no shooter on the focused ship's section, mount, engine or bay `target`, through its Damageable (god
# mode aside), landing at the section's centre or on the part (Q72: the part in full, the hull half).
func _damage(target: String, amount: Variant) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	var usage: String = "capital damage <section|mount|engine|bay> <amount>"
	if ship == null or amount == null or float(amount) <= 0.0:
		return ConsoleResult.failure(usage)
	var rest: Vector3
	var section: String = target
	var part: Object = null
	for kind: String in ["mount", "engine", "bay"]:
		part = ship.damage.part_of("%s:%s" % [kind, target]) if part == null else part
	if part != null:
		rest = part.get(&"position")
		section = str(part.get(&"section"))
	elif ship.damage.sections.has(target):
		rest = ship.damage.sections[target].box.get_center()
	else:
		return ConsoleResult.failure("%s; sections %s" % [usage, ", ".join(PackedStringArray(ship.damage.sections.keys()))])
	var info := HitInfo.new(ship.get_instance_id(), 0, &"", float(amount), ship.global_transform * rest, Vector3.ZERO, 0.0,
			HitInfo.CAUSE_CONSOLE)
	info.set_meta(CapitalShip.SECTION_META, section)
	info.set_meta(CapitalShip.REST_POINT_META, rest)
	ship.damageable.apply_hit(info)
	var s: CapitalSection = ship.damage.sections.get(section)
	return ConsoleResult.line("%s: %.0f off the hull from %s, section %s %.0f/%.0f; %s" % [ship.targetable.display_name,
			info.applied, target, CapitalSection.state_name(s.state) if s != null else "-", s.hp if s != null else 0.0,
			s.max_hp if s != null else 0.0, _state_text()])


# Makes the focused ship a hulk as a lost bridge does (Q72): each bridge takes a console hit of its points left (god mode aside).
func _disable() -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ConsoleResult.failure("capital disable: no capital ship")
	if ship.is_hulk():
		return ConsoleResult.line("%s is already disabled (%s)" % [ship.targetable.display_name, _hulk_text()])
	for s: CapitalSection in ship.damage.sections.values():
		if s.kind == CapitalSection.BRIDGE and not s.lost():
			var info := HitInfo.new(ship.get_instance_id(), 0, &"", s.hp, ship.global_transform * s.box.get_center(), Vector3.ZERO,
					0.0, HitInfo.CAUSE_CONSOLE)
			info.set_meta(CapitalShip.SECTION_META, s.name)
			info.set_meta(CapitalShip.REST_POINT_META, s.box.get_center())
			ship.damageable.apply_hit(info)
	if not ship.is_hulk() and not ship.damage.is_destroyed:
		ship.scuttle()  # no bridge to take out: the crew's own way to a hulk
	if not ship.is_hulk():
		return ConsoleResult.failure("capital disable: %s did not become a hulk (%s)" % [ship.targetable.display_name, _state_text()])
	return ConsoleResult.line("%s disabled: %s" % [ship.targetable.display_name, _hulk_text()])


# The crew scuttles the focused ship: silent, it winds down into a hulk (a Vorlon or Shadow ship blows instead).
func _scuttle() -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ConsoleResult.failure("capital scuttle: no capital ship")
	var who: String = ship.targetable.display_name
	if not ship.scuttle():
		return ConsoleResult.failure("capital scuttle: %s is already disabled or destroyed" % who)
	return ConsoleResult.line("%s scuttled" % who)


# `doors open|close[:<bay>]`: rolls the focused ship's bay doors (all of them, or one bay's); `doors` alone lists their state.
func _doors(spec: String) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ConsoleResult.failure("capital doors: no capital ship")
	var parts: PackedStringArray = spec.split(":")
	var verb: String = parts[0]
	if verb != "open" and verb != "close":
		var states: PackedStringArray = []
		for bay: String in ship.bay_doors:
			states.append("%s %s" % [bay, "gone" if (ship.bay_doors[bay] as BayDoorNode).gone else "open" if ship.bay_door_open(bay) else "shut"])
		return ConsoleResult.line("; ".join(states) if not states.is_empty() else "no bay doors")
	var bays: Array = [parts[1]] if parts.size() > 1 else ship.bay_doors.keys()
	var moved: int = 0
	for bay: Variant in bays:
		if ship.set_bay_door(str(bay), verb == "open"):
			moved += 1
	return ConsoleResult.line("%d doors %s" % [moved, "opening" if verb == "open" else "closing"]) if moved > 0 else ConsoleResult.failure("capital doors: no such bay")


# `lights [on|off]`: the focused ship's outside lights, its own fighters' with them; flown, by its pilot's switch.
func _lights(how: String) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null or not how in ["", "on", "off"]:
		return ConsoleResult.failure("capital lights [on|off]: the focused ship's")
	if how != "" and ship.pilot != null:
		ship.pilot.running_lights = how == "on"
	elif how != "":
		ship.lights.on = how == "on"
	return ConsoleResult.line("%s: lights %s" % [ship.targetable.display_name, "on" if ship.lights.on else "off"])


# `fade out|in`: the focused ship fades out where it is, getting away first, or in.
func _fade(way: String) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null or not CapitalData.fades(ship.type_id) or not (way == "out" or way == "in"):
		return ConsoleResult.failure("capital fade <out|in>: for a ship that fades (the Shadows')")
	var transit: PhaseTransit = PhaseTransit.attach(flight.get_parent())
	if way == "out":
		transit.leave(ship, func(gone: CapitalShip) -> void: gone.leave_play())
	else:
		transit.arrive(ship)
	return ConsoleResult.line("%s: %s" % [ship.targetable.display_name, _fade_text()])


func _fade_text() -> String:
	var ship: CapitalShip = _focused()
	var transit: PhaseTransit = PhaseTransit.of(flight.get_parent())
	return transit.describe(ship) if transit != null and ship != null else "here"


# Lists the hulks, oldest first.
func _hulks() -> ConsoleResult:
	var lines := PackedStringArray()
	for key: int in flight.hulks.keys():
		var ship: CapitalShip = CapitalShip.of_body(key)
		if ship != null and ship.is_hulk():
			lines.append("%s: %s%s" % [ship.targetable.display_name, ship.hulk_stages.stage_name(), ", in the tier" if ship.is_tier_parked() else ""])
	lines.append("%d hulks" % _live_hulks())
	return ConsoleResult.success(lines)


# The capitals in play: those that fly, in join order, then the stations of this World.
func _ships() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = flight.ships().duplicate()
	for node: Node in flight.get_tree().get_nodes_in_group(Mooring.GROUP):
		var ship: CapitalShip = (node as Mooring).ship
		if WorldFrame.of(ship) == flight.get_parent():
			out.append(ship)
	return out


func _free_text() -> String:
	var ship: CapitalShip = _focused()
	return "" if ship == null or ship.mooring == null else ", ".join(ship.mooring.free_sides())


func _live_hulks() -> int:
	var count: int = 0
	for key: int in flight.hulks.keys():
		var ship: CapitalShip = CapitalShip.of_body(key)
		if ship != null and ship.is_hulk():
			count += 1
	return count


func _hulk_text() -> String:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ""
	return "%s, lights %.2f, drive %.2f" % [ship.hulk_stages.stage_name(), ship.hulk_stages.lights_level(), ship.hulk_stages.thrust_level()]


# A capital of `type` ahead of the player, at the player's velocity, flying on.
func _spawn(type_text: StringName, ahead_m: float) -> ConsoleResult:
	# `<type>:<faction>` spawns it for another side (M10-T12: a renegade Omega for the beams to fight).
	var parts: PackedStringArray = String(type_text).split(":", false, 1)
	var type: StringName = StringName(parts[0]) if not parts.is_empty() else &""
	if not ShipCatalog.is_capital(type):
		return ConsoleResult.failure("capital spawn <%s> [ahead_m]" % "|".join(PackedStringArray(ShipCatalog.data().ids_where("role", "capital") + ShipCatalog.data().ids_where("role", "station") + ShipCatalog.data().ids_where("role", "platform"))))
	var world: WorldFrame = flight.get_parent() as WorldFrame
	var player: Combatant = AiPilotDriver.player
	if world == null or player == null or not is_instance_valid(player.ship):
		return ConsoleResult.failure("capital spawn: no player to place it by")
	_spawned += 1
	var faction: StringName = StringName(parts[1]) if parts.size() > 1 else ShipCatalog.data().faction(type)
	# A class with a name list gives its ships their names (the Omegas' Greek ones); others take a free one from their faction's
	# list (M10-T109); the rest are numbered by type.
	var label: String = ShipNames.pick(type, faction, _named.get(type, 0))
	if not label.is_empty():
		_named[type] = int(_named.get(type, 0)) + 1
	else:
		label = ShipNames.free_name(type, faction, hash(["capital spawn", _spawned]), ShipNames.names_in_play(flight.get_tree()))
	if label.is_empty():
		label = "%s %d" % [String(type).to_upper().replace("_", " "), _spawned]
	var ship: CapitalShip = CapitalShip.create(type, faction, label, player.ship.linear_velocity)  # a station stays where it is put
	if ship == null:
		return ConsoleResult.failure("capital spawn: %s is not generated (scripts/gen_assets.sh, then import)" % type)
	var basis: Basis = player.ship.global_basis
	world.spawn(ship, world.to_universe(player.ship.global_position - basis.z * (ahead_m + player.ship.bow_reach_m())), basis)
	ship.set_course(-basis.z, player.ship.linear_velocity)
	focus = ship
	return ConsoleResult.line("%s spawned %.0f m ahead" % [label, ahead_m])


# The focused ship holds `speed` along a heading turned `yaw_deg` from its bow (none: straight on).
func _helm(speed_text: String, yaw: Variant) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null or not speed_text.is_valid_float():
		return ConsoleResult.failure("capital helm <speed_mps> [yaw_deg]")
	var bow: Vector3 = -ship.global_basis.z
	var heading: Vector3 = bow.rotated(ship.global_basis.y, deg_to_rad(float(yaw))) if yaw != null else bow
	var rest: Vector3 = ship.world.rest_velocity() if ship.world != null else Vector3.ZERO
	ship.set_course(heading, rest + heading * float(speed_text))
	return ConsoleResult.line("%s: %s" % [ship.targetable.display_name, _helm_text()])


# Holds the focused ship's parts closed, lets them go by the ship's own rules again, or orders a ship that flies closed (a mining ship)
# to open; no argument says how they stand.
func _parts(how: String) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null or ship.poses == null:
		return ConsoleResult.failure("capital parts: no ship with parts that open and close")
	if how not in ["", "open", "close", "free"]:
		return ConsoleResult.failure("capital parts [open|close|free]")
	if not how.is_empty():
		ship.poses.hold_closed(PROVIDER, how == "close")
		if not ship.poses.order_open(how == "open") and how == "open":
			return ConsoleResult.failure("capital parts open: %s's stand open by themselves" % ship.targetable.display_name)
	return ConsoleResult.line("%s: %s" % [ship.targetable.display_name, _parts_text()])


# Holds the beams between the focused ship's prongs up or down, or lets them go by the ship's own rule again; no argument says how they stand.
func _gather(how: String) -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null or ship.gather == null:
		return ConsoleResult.failure("capital gather: no ship with beams that meet between its prongs")
	match how:
		"on", "off":
			ship.gather.keep(how == "on")
		"free":
			ship.gather.free_again()
		"":
			pass
		_:
			return ConsoleResult.failure("capital gather [on|off|free]")
	return ConsoleResult.line("%s: %s" % [ship.targetable.display_name, _gather_text()])


func _gather_text() -> String:
	var ship: CapitalShip = _focused()
	return ship.gather.describe() if ship != null and ship.gather != null else ""


func _parts_text() -> String:
	var ship: CapitalShip = _focused()
	return ship.poses.describe() if ship != null and ship.poses != null else ""


# The focused ship opens its own departure point at its anchor and holds it.
func _jump() -> ConsoleResult:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ConsoleResult.failure("capital jump: no capital ship")
	var point: JumpVortex = ship.open_own_point(_pool())
	if point == null:
		return ConsoleResult.failure("capital jump: refused (%s)" % _jump_text())
	return ConsoleResult.line("%s holds its point %.0f m from it" % [ship.targetable.display_name, JumpPointPool.opener_distance_m(point)])


func _pool() -> JumpPointPool:
	if _points == null or not is_instance_valid(_points):
		_points = JumpPointPool.new()
		_points.name = "CapitalJumpPoints"
		_points.world = flight.get_parent() as WorldFrame
		flight.get_parent().add_child(_points)
		_points.prepare(2)
	return _points


## The ship in focus (the newest when none was named), or null: what `beam` acts on too (M10-T12).
func focused() -> CapitalShip:
	return _focused()


func _focused() -> CapitalShip:
	if focus != null and is_instance_valid(focus) and _ships().has(focus):
		return focus
	return _ships().back() if not _ships().is_empty() else null


func _focus_name() -> String:
	return _focused().targetable.display_name if _focused() != null else ""


func _names() -> PackedStringArray:
	var out := PackedStringArray()
	for ship: CapitalShip in _ships():
		out.append(ship.targetable.display_name)
	return out


func _complement_text() -> String:
	var complement: CarrierComplement = CarrierComplement.of(_focused())
	if WarshipRacks.of(_focused()) != null:
		return WarshipRacks.of(_focused()).describe()
	return complement.describe() if complement != null else ""


func _propulsion_text() -> String:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ""
	if CapitalPropulsion.is_gravitic(ship.spec):
		return "gravitic %.0f %%" % (100.0 * ship.spec.gravitic_fraction)
	return "reaction, %s" % ("retros" if CapitalPropulsion.has_retros(ship.flight_spec) else "flips to brake, weak retros" \
			if CapitalPropulsion.has_weak_retros(ship.flight_spec) else "flips to brake")


func _plumes_text() -> String:
	var plumes: CapitalPlumes = CapitalPlumes.of(_focused()) if _focused() != null else null
	return plumes.describe() if plumes != null else ("" if _focused() == null else "off")


func _retros_text() -> String:
	var retros: CapitalRetros = CapitalRetros.retros_of(_focused()) if _focused() != null else null
	return retros.describe() if retros != null else ("" if _focused() == null else "off")


func _jets_text() -> String:
	var jets: CapitalJets = CapitalJets.jets_of(_focused()) if _focused() != null else null
	return jets.describe() if jets != null else ("" if _focused() == null else "off")


func _helm_text() -> String:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ""
	var helm: Dictionary = ship.helm_state()
	var heading: Vector3 = helm.get("heading", Vector3.ZERO)
	return "heading %s, holding %.1f m/s%s%s" % [heading.snappedf(0.01), ship.cruise_velocity.length(),
			", flipping" if bool(helm.get("flipping", false)) else "", ", on a detour" if bool(helm.get("detour", false)) else ""]


func _state_text() -> String:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ""
	if ship.damage.is_destroyed:
		return "destroyed (%s blew)" % ship.damage.blown
	return "disabled" if ship.damage.is_disabled else "fighting"


static func _live_text(live: int, total: int) -> String:
	return "%d/%d" % [live, total]


func _collision_text() -> String:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ""
	return "%d hull shapes, %d rotors, %d sections, surfaces %s" % [ship.hull_shape_count(), ship.rotors.size(),
			ship.sections.pieces.size(), "in the core" if ship.surfaces_held() else "not in a core"]


func _jump_text() -> String:
	var ship: CapitalShip = _focused()
	if ship == null:
		return ""
	var held: String = ""
	if _points != null and is_instance_valid(_points):
		for point: JumpVortex in _points.points():
			if point.held and point.opener == ship:
				held = ", holds a point %.0f m off" % JumpPointPool.opener_distance_m(point)
	return "%s, drive %.0f s%s" % ["opens its own points" if ship.can_open_jump_point() else "uses gates",
			JumpCapability.recharge_left_s(ship, SimClock.now()), held]
