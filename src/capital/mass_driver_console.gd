class_name MassDriverConsole
extends RefCounted
## The `mass_driver` provider and the `driver` command: every ship's mass driver (`MassDrivers`). `driver fire` lets the player's ship, else
## the nearest with one, begin a shot at once; `driver load` puts a rock into its cradle; `driver hit` sets a rock's fire on the planet or moon
## ahead of the camera without a shot, to look at it.

const PROVIDER: StringName = &"mass_driver"
const COMMAND: StringName = &"driver"
const ACTIONS: Array[StringName] = [&"info", &"fire", &"load", &"hit"]

var drivers: MassDrivers = null


func _init(p_drivers: MassDrivers) -> void:
	drivers = p_drivers


func register() -> void:
	var now: Callable = SimClock.now
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"ships": {"get": func() -> int: return drivers.ships().size(), "type": TYPE_INT, "doc": "Ships with a mass driver in play"},
		&"state": {"get": _read.bind(func(d: MassDriver) -> String: return d.wait_text(now.call()), "none"),
				"doc": "What the player's driver (else the nearest) does, or why it does not fire"},
		&"loaded": {"get": _read.bind(func(d: MassDriver) -> bool: return d.loaded, false), "doc": "Whether a rock lies in its cradle"},
		&"rock_way": {"get": _read.bind(func(d: MassDriver) -> float: return d.rock_way(now.call()), -1.0),
				"doc": "How far along the rails its rock is, 0 to 1 (1: in the cradle, -1: none)"},
		&"in_field": {"get": _read.bind(func(d: MassDriver) -> bool: return d.in_field, false), "doc": "Whether its ship is in an asteroid field, where it can load"},
		&"lamps_lit": {"get": _read.bind(func(d: MassDriver) -> int: return d.lamps_lit(now.call()), 0), "doc": "Lamps of its sixteen that burn"},
		&"ready_s": {"get": _read.bind(func(d: MassDriver) -> float: return _finite(d.ready_in(now.call())), -1.0), "unit": "s",
				"doc": "Seconds until it may fire again (-1: no rock to come)"},
		&"ahead": {"get": _read.bind(func(d: MassDriver) -> String: return String(d.ahead) if d.ahead != &"" else "none", "none"),
				"doc": "The planet or moon its bow points at"},
		&"ahead_km": {"get": _read.bind(func(d: MassDriver) -> float: return d.ahead_m / 1000.0, 0.0), "unit": "km", "doc": "How far off that one's ground is along the bow"},
		&"flying": {"get": func() -> int: return drivers.rocks().size(), "type": TYPE_INT, "doc": "Rocks under way, every ship's"},
		&"lands_in_s": {"get": func() -> float: return _next_landing(), "unit": "s", "doc": "Seconds until the next of them lands (-1: none under way)"},
		&"landed": {"get": func() -> int: return drivers.landed_count, "type": TYPE_INT, "doc": "Rocks that struck a planet or moon"},
		&"last_off_km": {"get": func() -> float: return drivers.last_off_m / 1000.0 if drivers.last_off_m >= 0.0 else -1.0, "unit": "km",
				"doc": "How far the last one struck from the point aimed at, over the ground (-1: none yet)"},
		&"struck": {"get": func() -> int: return drivers.ships_struck, "type": TYPE_INT, "doc": "Ships that rocks met on their way"},
	}), drivers)
	DebugConsole.registry.register_command(ConsoleCommand.new(COMMAND,
			"The Primus's mass driver: info, fire (the player's ship, else the nearest), load (a rock into its cradle), hit (a rock's fire on the planet ahead)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"info")]), _cmd, drivers)


## The driver the console means: the player's own, else the nearest to the camera.
func meant() -> MassDriver:
	var best: MassDriver = null
	var best_m: float = INF
	var camera: Camera3D = drivers.get_viewport().get_camera_3d() if drivers.is_inside_tree() else null
	for ship: CapitalShip in drivers.ships():
		if ship.pilot != null:
			return drivers.driver_of(ship)
		var away: float = MassDrivers.pose_of(ship).origin.distance_to(camera.global_position) if camera != null else 0.0
		if away < best_m:
			best_m = away
			best = drivers.driver_of(ship)
	return best


func _read(what: Callable, none: Variant) -> Variant:
	var driver: MassDriver = meant()
	return what.call(driver) if driver != null else none


static func _finite(seconds: float) -> float:
	return seconds if is_finite(seconds) else -1.0


func _next_landing() -> float:
	var soonest: float = INF
	for rock: MassDriverRock in drivers.rocks():
		soonest = minf(soonest, rock.fired_at + rock.flight_s - SimClock.now())
	return _finite(soonest)


func _cmd(args: Dictionary) -> ConsoleResult:
	var action: StringName = StringName(args[&"action"])
	if action == &"hit":
		return _hit()
	var driver: MassDriver = meant()
	if driver == null:
		return ConsoleResult.failure("no ship with a mass driver (capital spawn centauri_primus_driver)")
	match action:
		&"fire":
			drivers.trigger(driver.ship)
			return ConsoleResult.line("%s: %s" % [driver.ship.name, driver.wait_text(SimClock.now())])
		&"load":
			driver.fill()
			return ConsoleResult.line("%s: a rock in the cradle" % driver.ship.name)
	return _info()


func _info() -> ConsoleResult:
	var lines := PackedStringArray()
	var now: float = SimClock.now()
	for ship: CapitalShip in drivers.ships():
		var driver: MassDriver = drivers.driver_of(ship)
		lines.append("%s: %s; %d lamps lit; %s; %d shots" % [ship.name, driver.wait_text(now), driver.lamps_lit(now),
				"%s ahead, %.0f km" % [driver.ahead, driver.ahead_m / 1000.0] if driver.ahead != &"" else "nothing ahead", driver.shots])
	for rock: MassDriverRock in drivers.rocks():
		lines.append("%s's rock %d: lands on %s in %.1f s, %.0f km from the point aimed at" % [rock.thrower, rock.shot + 1, rock.target,
				rock.fired_at + rock.flight_s - now, rock.off_m / 1000.0])
	lines.append("%d landed, %d ships struck" % [drivers.landed_count, drivers.ships_struck])
	return ConsoleResult.success(lines)


func _hit() -> ConsoleResult:
	var camera: Camera3D = drivers.get_viewport().get_camera_3d()
	if camera == null:
		return ConsoleResult.failure("no camera")
	var seen: Dictionary = drivers.ahead_of(camera.global_position, -camera.global_basis.z)
	if seen.is_empty():
		return ConsoleResult.failure("no planet or moon ahead of the camera")
	var from: PackedFloat64Array = seen["from"]
	var way: Vector3 = -camera.global_basis.z * float(seen["away_m"])
	drivers.hits.strike(seen["body"], Vector3(from[0] + way.x, from[1] + way.y, from[2] + way.z), SimClock.now())
	return ConsoleResult.line("struck %s" % seen["body"])
