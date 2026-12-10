class_name ShipConsole
extends RefCounted
## The player's ship's console (architecture §6.4, §15.1 D27): provider `ship` and commands `assist [on|off]`,
## `running_lights [on|off]` and `refuel [kg]`, registered by the `Ship` whose `console_owner` is set. Other ships stay out of
## the console, because the registry replaces entries by name and would overwrite the player's. The ship stays the owner, so
## its `_exit_tree` takes them out again.


static func register(ship: Ship) -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	registry.register_command(ConsoleCommand.new(&"assist", "Toggle or set flight assist",
			[ConsoleArg.bool_optional(&"state")]), func(args: Dictionary) -> ConsoleResult: return _cmd_assist(args), ship)
	registry.register_command(ConsoleCommand.new(&"running_lights", "Toggle or set the running lights (the wing follows)",
			[ConsoleArg.bool_optional(&"state")]),
			func(args: Dictionary) -> ConsoleResult: return _cmd_running_lights(args), ship)
	registry.register_command(ConsoleCommand.new(&"refuel", "Refill the reaction-mass tank, or add kg",
			[ConsoleArg.float_optional(&"kg", null, 0.0)]), func(args: Dictionary) -> String: return _cmd_refuel(ship, args), ship)
	registry.register_provider(&"ship", ConsoleVars.new({
		&"position": {"get": func() -> Vector3: return ship.position, "unit": "m", "doc": "World-local position"},
		&"universe_position": {"get": func() -> Variant: return _universe_position(ship), "unit": "m", "doc": "Universe position (64-bit)"},
		&"velocity": {"get": func() -> Vector3: return ship.linear_velocity,
				"set": func(value: Variant) -> void: ship.linear_velocity = value as Vector3,
				"type": TYPE_VECTOR3, "unit": "m/s", "doc": "World-frame velocity (settable: a debug shove, the only console write to it)"},
		&"speed": {"get": ship.speed_against_rest, "type": TYPE_FLOAT, "unit": "m/s",
				"doc": "Speed against the reference (the HUD's REF; the World's anchor when there is none), M6-T08"},
		&"rest_velocity": {"get": ship.rest_velocity, "unit": "m/s",
				"doc": "The velocity the speed is read against, World frame: the reference's (a place, or near a body the circular orbit's at the ship), M6-T08"},
		&"body_velocity": {"get": ship.body_velocity, "unit": "m/s",
				"doc": "Velocity in body axes (+x right, +y up, -z forward)"},
		&"angular_rate_dps": {"get": func() -> Vector3: return _angular_rate_dps(ship), "unit": "deg/s",
				"doc": "Angular rate in body axes (+x pitch up, +y yaw left, +z roll left)"},
		&"assist_on": {"get": ship.get_assist, "set": ship.set_assist, "type": TYPE_BOOL, "doc": "Flight assist"},
		&"running_lights": {"get": func() -> bool: return ship.running_lights, "set": ship.set_running_lights, "type": TYPE_BOOL,
				"doc": "Port, starboard and top lights and the hull's painted lamps (the cabin glow stays on)"},
		&"trim": {"get": func() -> float: return ship.model_output().trim,
				"doc": "0..1: how far the flight computer cut the trimmed pod side (POD TRIM)"},
		&"pod_yaw": {"get": func() -> float: return _pod_yaw_dps(ship), "unit": "deg/s",
				"doc": "Assist pod-yaw command, pilot terms (+ = yaw right); 0 with assist off"},
		&"main_levels": {"get": func() -> Dictionary: return _levels_by_pod(ship, ship.model_output().main_levels),
				"doc": "Main nozzle level per pod after trim, 0..1"},
		&"retro_levels": {"get": func() -> Dictionary: return _levels_by_pod(ship, ship.model_output().retro_levels),
				"doc": "Retro nozzle level per pod after trim, 0..1"},
		&"mass_flow": {"get": func() -> float: return ship.model_output().mass_flow_kg_s, "unit": "kg/s",
				"doc": "Reaction mass flow (drawn from the tank unless settings.fuel_unlimited)"},
		&"fuel_kg": {"get": func() -> float: return ship.get_fuel_tank().mass_kg(),
				"set": func(value: float) -> String: return _set_fuel_kg(ship, value),
				"type": TYPE_FLOAT, "unit": "kg", "min": 0.0,
				"doc": "Reaction mass in the tank (reads full while settings.fuel_unlimited)"},
		&"fuel_fraction": {"get": func() -> float: return ship.get_fuel_tank().fraction(),
				"doc": "Tank level 0..1; 1 while settings.fuel_unlimited. The HUD's fuel gauge"},
	}), ship)


static func _cmd_assist(args: Dictionary) -> ConsoleResult:
	return DebugConsole.registry.toggle("ship.assist_on", args[&"state"])


static func _cmd_running_lights(args: Dictionary) -> ConsoleResult:
	return DebugConsole.registry.toggle("ship.running_lights", args[&"state"])


static func _cmd_refuel(ship: Ship, args: Dictionary) -> String:
	var amount: Variant = args.get(&"kg")
	var tank: FuelTank = ship.get_fuel_tank()
	var added: float = tank.refuel(INF if amount == null else float(amount))
	var line: String = "added %.0f kg, tank %.0f / %.0f kg" % [added, tank.mass_kg(), tank.capacity_kg]
	if tank.unlimited:
		line += " (settings.fuel_unlimited is on: never drawn down)"
	return line


# Writable `ship.fuel_kg`: "" on success, else the reason.
static func _set_fuel_kg(ship: Ship, value: float) -> String:
	var tank: FuelTank = ship.get_fuel_tank()
	if value > tank.capacity_kg:
		return "ship.fuel_kg must be in 0..%s, got %s" % [tank.capacity_kg, value]
	tank.set_kg(value)
	return ""


static func _universe_position(ship: Ship) -> Variant:
	if ship.world == null or not is_instance_valid(ship.world):
		return null
	var u: UniversePos = ship.world.to_universe(ship.position)
	return PackedFloat64Array([u.x, u.y, u.z])


static func _angular_rate_dps(ship: Ship) -> Vector3:
	var w: Vector3 = ship.body_angular_velocity()
	return Vector3(rad_to_deg(w.x), rad_to_deg(w.y), rad_to_deg(w.z))


static func _pod_yaw_dps(ship: Ship) -> float:
	return ship.model_output().pod_yaw_cmd * ship.spec.rate_max.y if ship.spec != null else 0.0


static func _levels_by_pod(ship: Ship, levels: PackedFloat64Array) -> Dictionary:
	var out: Dictionary = {}
	var layout: ThrusterLayout = ship.get_layout()
	for pod: int in mini(levels.size(), layout.pod_names.size()):
		out[layout.pod_names[pod]] = levels[pod]
	return out
