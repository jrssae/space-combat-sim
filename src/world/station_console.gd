class_name StationConsole
extends RefCounted
## The station's console (architecture §6.4): command and provider `station`, registered by the `Station` that owns them.


static func register(station: Station) -> void:
	DebugConsole.registry.register_provider(Station.PROVIDER, ConsoleVars.new({
		&"place": {"get": func() -> String: return str(station.universe_position()),
				"doc": "Where the station stands: its centre in the universe frame (the system data's point, M6)"},
		&"model": {"get": func() -> String: return String(StationModel.model_of(station.asset_id)),
				"doc": "Which model it is built from (settings.station_model): procgen, procgen_scaled or reference"},
		&"length_m": {"get": func() -> float: return station.length_m, "type": TYPE_FLOAT, "unit": "m",
				"doc": "The station's length, bow to reactor"},
		&"drum_deg": {"get": func() -> float: return rad_to_deg(station.drum_angle), "type": TYPE_FLOAT,
				"doc": "The drum's turn now, degrees (from the system's clock at the manifest's spin)"},
		&"spinning": {"get": func() -> bool: return station.spinning, "type": TYPE_BOOL, "doc": "The drum turns (station spin on|off)"},
		&"sections": {"get": func() -> String: return station.sections.describe() if station.sections != null else "",
				"doc": "Each damage section's health (Q5); a lost one says LOST"},
		&"state": {"get": func() -> String: return station.damage.describe() if station.damage != null else "",
				"doc": "fighting, hulk or destroyed (M10-T65, Q72), and the hull's points"},
		&"hull": {"get": func() -> float: return station.hull.fraction() if station.hull != null else 1.0, "type": TYPE_FLOAT,
				"doc": "Hull points left, 0 to 1 (below 0.1 a hulk, at 0 destroyed)"},
		&"powered": {"get": station.has_power, "type": TYPE_BOOL,
				"doc": "It has power: its lights, grid, launches and docking work (a hulk or a wreck has none)"},
		&"broadcast_km": {"get": func() -> float: return Station.BROADCAST_RANGE_M / 1000.0, "type": TYPE_FLOAT,
				"doc": "How far the station's beacon is heard, km"},
		&"collision": {"get": func() -> String: return _collision_text(station),
				"doc": "Jolt shapes and hit volumes per piece, and whether the core holds the surfaces"},
	}), station)
	DebugConsole.registry.register_command(ConsoleCommand.new(Station.PROVIDER,
			"The station (M7-T06): info, section <name> damage <n>, heal, spin on|off, goto <tour point>, model [procgen|procgen_scaled|reference] (reloads the scenario)",
			[ConsoleArg.enum_optional(&"action", Station.ACTIONS, &"info"), ConsoleArg.string_optional(&"a"),
					ConsoleArg.string_optional(&"b"), ConsoleArg.float_optional(&"amount", null, 0.0)]),
			func(args: Dictionary) -> ConsoleResult: return _run(station, args), station)


static func _collision_text(station: Station) -> String:
	var held: bool = station.surfaces.holds(station.get_instance_id())
	return "frame %d shapes %d volumes, drum %d shapes %d volumes, surfaces %s" % [station.frame_shapes,
			station.frame_hull.shapes.size() if station.frame_hull != null else 0, station.drum_shapes,
			station.drum_hull.shapes.size() if station.drum_hull != null else 0, "in the core" if held else "not in a core"]


static func _run(station: Station, args: Dictionary) -> ConsoleResult:
	var a: String = str(args[&"a"]) if args[&"a"] != null else ""
	var b: String = str(args[&"b"]) if args[&"b"] != null else ""
	var sections: StationSections = station.sections
	match StringName(args[&"action"]):
		&"section":
			var index: int = sections.index_of(a)
			if index < 0 or b != "damage" or args[&"amount"] == null:
				return ConsoleResult.failure("station section <name> damage <n>; sections: %s" % _section_names(sections))
			var lost: bool = station.damage_section(index, float(args[&"amount"]))
			return ConsoleResult.line("%s %.0f/%.0f%s; %s" % [a, sections.health[index], sections.max_health[index],
					" (lost)" if lost else "", station.damage.describe()])
		&"heal":
			station.heal()
			return ConsoleResult.line("station sections, hull and power whole")
		&"spin":
			if a != "on" and a != "off":
				return ConsoleResult.failure("station spin on|off")
			station.set_spinning(a == "on")
			return ConsoleResult.line("drum %s at %.1f deg" % ["turning" if station.spinning else "held", rad_to_deg(station.drum_angle)])
		&"model":
			return StationModel.command(station, a)
		&"goto":
			return station.goto_tour_point(a)
	return ConsoleResult.line("%s: %s; drum %.1f deg%s; %s; %s; %s" % [Station.DISPLAY_NAME, station.universe_position(),
			rad_to_deg(station.drum_angle), "" if station.spinning else " (held)", station.damage.describe(), sections.describe(),
			_collision_text(station)])


static func _section_names(sections: StationSections) -> String:
	var names := PackedStringArray()
	for entry: Dictionary in sections.sections:
		names.append(String(entry["name"]))
	return ", ".join(names)
