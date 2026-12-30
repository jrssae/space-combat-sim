class_name MainConsole
extends RefCounted
## The flight scene's own console commands and providers: the mines, the belts, the debug holds (`throttle`, `stick`, `fire`),
## `respawn`, `window`, `pause`, `pausemenu`, `scenario`, and the `route` provider when a ship leads a route. Registered with
## Main as the owner, so Main's exit unregisters them.

const SCENARIO_CHOICES: Array[StringName] = [&"combat_sandbox", &"free_flight", &"instructor_route", &"dogfight",
		&"ship_showcase", &"belt_showcase", &"station_launch", &"station_showcase", &"station_season_1", &"liner_dock",
		&"mass_driver_showcase"]

var _services: GameServices
var _cast: ScenarioCast
var _belts: Array[AsteroidBelt]
var _respawn: Callable


func _init(services: GameServices, cast: ScenarioCast, belts: Array[AsteroidBelt], respawn: Callable) -> void:
	_services = services
	_cast = cast
	_belts = belts
	_respawn = respawn


## Registers every command and provider under `owner`, in the console's listing order.
func register(owner: Node) -> void:
	var registry: ConsoleRegistry = DebugConsole.registry
	var asteroid_belts: Array[AsteroidBelt] = _belts
	MineConsole.new().register(owner)  # the `mines` provider and command
	registry.register_provider(&"belts", ConsoleVars.new({
		&"count": {"get": func() -> int: return asteroid_belts.size(), "doc": "Asteroid belts in the scenario (M5-T29)"},
		&"rocks": {"get": func() -> int: return asteroid_belts.reduce(func(n: int, b: AsteroidBelt) -> int: return n + b.rock_count, 0),
				"doc": "Rocks in every belt"},
		&"spheres": {"get": func() -> int: return asteroid_belts.reduce(func(n: int, b: AsteroidBelt) -> int: return n + b.sphere_count, 0),
				"doc": "Collision spheres (static rows) the rocks stand on"},
		&"draw_groups": {"get": func() -> int: return asteroid_belts.reduce(func(n: int, b: AsteroidBelt) -> int: return n + b.draw_groups, 0),
				"doc": "Multimeshes drawing the rocks (one per shape)"},
	}), owner)
	registry.register_command(ConsoleCommand.new(&"respawn", "Reset the ship to the scenario start",
			[] as Array[ConsoleArg]), _cmd_respawn, owner)
	registry.register_command(ConsoleCommand.new(&"window", "Resize the game window (width and height in pixels), or `window max` / `window normal` to maximize or restore it",
			[ConsoleArg.string_required(&"width_or_mode"), ConsoleArg.int_optional(&"height", null, 200, 4320)]), _cmd_window, owner)
	registry.register_command(ConsoleCommand.new(&"throttle",
			"Hold both main pods at this level, 0..1, or both retro pods at a negative one (debug; on top of the pilot's input)",
			[ConsoleArg.float_required(&"level", -1.0, 1.0)]), _cmd_throttle, owner)
	registry.register_command(ConsoleCommand.new(&"stick",
			"Hold the stick at pitch, yaw and roll and the strafe at sway and heave, each -1..1, in place of the pilot's (debug; all 0 lets go)",
			[ConsoleArg.float_required(&"pitch", -1.0, 1.0), ConsoleArg.float_required(&"yaw", -1.0, 1.0),
			ConsoleArg.float_required(&"roll", -1.0, 1.0), ConsoleArg.float_optional(&"sway", 0.0, -1.0, 1.0),
			ConsoleArg.float_optional(&"heave", 0.0, -1.0, 1.0)]), _cmd_stick, owner)
	registry.register_command(ConsoleCommand.new(&"fire", "Hold the guns firing, or let go (debug; on top of the pilot's input)",
			[ConsoleArg.bool_required(&"on")]), _cmd_fire, owner)
	registry.register_command(ConsoleCommand.new(&"pause", "Pause or resume the game (toggles with no argument)",
			[ConsoleArg.bool_optional(&"state")] as Array[ConsoleArg]), _cmd_pause, owner)
	registry.register_command(ConsoleCommand.new(&"pausemenu", "Open or close the pause menu (toggles with no argument)",
			[ConsoleArg.bool_optional(&"state")] as Array[ConsoleArg]), _cmd_pausemenu, owner)
	registry.register_command(ConsoleCommand.new(&"scenario",
			"Load a scenario (%s): sets settings.scenario for this session and reloads the scene" % ", ".join(PackedStringArray(SCENARIO_CHOICES)),
			[ConsoleArg.enum_optional(&"name", SCENARIO_CHOICES, null)] as Array[ConsoleArg]), _cmd_scenario, owner)
	if _cast.instructor_path != null:
		_register_route_provider(owner)


# Provider `route` (§16.4), on a scenario with a ship leading a route: the instructor's progress, read live.
func _register_route_provider(owner: Node) -> void:
	var cast: ScenarioCast = _cast
	DebugConsole.registry.register_provider(&"route", ConsoleVars.new({
		&"index": {"get": func() -> int: return cast.instructor_path.nav_number() if cast.instructor_path != null else 0,
				"doc": "The waypoint the instructor leads to (1-based, the HUD's NAV n)"},
		&"count": {"get": func() -> int: return cast.instructor_path.waypoint_count() if cast.instructor_path != null else 0,
				"doc": "Waypoints on the route"},
		&"lag_m": {"get": func() -> float: return cast.instructor_path.lag_m if cast.instructor_path != null and cast.instructor_path.lag_m < INF else -1.0,
				"unit": "m", "doc": "Distance from the instructor to the player (-1 when out of sight)"},
		&"state": {"get": func() -> String: return cast.instructor_path.state_name() if cast.route_active() else "none",
				"doc": "lead, wait (for the player), run_up, demo, hold, done; none when the instructor is not in play"},
		&"demo": {"get": func() -> String: return MainConsole._route_demo(cast.instructor_path),
				"doc": "The demo at the waypoint flown to (none, roll, flip_and_burn, strafe_box, pod_turn, all_stop)"},
	}), owner)


static func _route_demo(instructor_path: BehaviourFollowPath) -> String:
	var demo: String = instructor_path.demo_name() if instructor_path != null else ""
	return demo if not demo.is_empty() else "none"


func _cmd_throttle(args: Dictionary) -> String:
	_services.debug_throttle = float(args[&"level"])
	if _services.debug_throttle < 0.0:
		return "retro pods held at %.2f" % -_services.debug_throttle
	return "main pods held at %.2f" % _services.debug_throttle


func _cmd_stick(args: Dictionary) -> String:
	var rot := Vector3(float(args[&"pitch"]), float(args[&"yaw"]), float(args[&"roll"]))
	var strafe := Vector2(float(args[&"sway"]), float(args[&"heave"]))
	_services.debug_rot = rot
	_services.debug_strafe = strafe
	return "stick held at pitch %.2f, yaw %.2f, roll %.2f, strafe (%.2f, %.2f)" % [rot.x, rot.y, rot.z, strafe.x, strafe.y]


func _cmd_fire(args: Dictionary) -> String:
	_services.debug_fire = bool(args[&"on"])
	return "guns held firing" if _services.debug_fire else "guns let go"


func _cmd_window(args: Dictionary) -> ConsoleResult:
	if DisplayServer.get_name() == "headless":
		return ConsoleResult.failure("window needs a display (this run is --headless)")
	var window: Window = _services.scene_root.get_window()
	var first: String = String(args[&"width_or_mode"])
	if first == "max":
		window.mode = Window.MODE_MAXIMIZED
		return ConsoleResult.line("window maximized")
	if first == "normal":
		window.mode = Window.MODE_WINDOWED
		return ConsoleResult.line("window restored")
	if not first.is_valid_int() or args[&"height"] == null:
		return ConsoleResult.failure("window expects <width> <height>, max or normal")
	var size := Vector2i(int(first), int(args[&"height"]))
	window.size = size
	return ConsoleResult.line("window %dx%d" % [size.x, size.y])


func _cmd_respawn(_args: Dictionary) -> ConsoleResult:
	if _services.mission != null:
		return ConsoleResult.failure("no respawn in a mission (D51)")
	_respawn.call()
	return ConsoleResult.line("ship reset to the scenario start")


func _cmd_scenario(args: Dictionary) -> ConsoleResult:
	var wanted: Variant = args.get(&"name")
	if wanted == null:
		return ConsoleResult.line("scenario = %s" % Settings.get_value(&"scenario"))
	Settings.set_value(&"scenario", StringName(wanted))
	var tree: SceneTree = _services.scene_root.get_tree()
	if tree.current_scene == null:
		return ConsoleResult.line("settings.scenario = %s (no current scene to reload)" % wanted)
	# The console autoload keeps its statement queue across the reload, so a startup script carries on in the new scene.
	tree.reload_current_scene.call_deferred()
	return ConsoleResult.line("loading %s" % wanted)


func _cmd_pause(args: Dictionary) -> ConsoleResult:
	var services: GameServices = _services
	# The pause menu owns the pause while it is open; resuming behind it would leave the ship uncommanded.
	if services.pause_menu != null and services.pause_menu.is_open():
		return ConsoleResult.failure("the pause menu is open: resume from it")
	if services.target_menu != null and services.target_menu.is_open():
		return ConsoleResult.failure("the target menu is open: close it first (targetmenu close)")
	if services.comms != null and services.comms.is_open():
		return ConsoleResult.failure("the comms menu is open: close it first (commsmenu close)")
	var tree: SceneTree = services.scene_root.get_tree()
	var requested: Variant = args.get(&"state")
	tree.paused = not tree.paused if requested == null else bool(requested)
	return ConsoleResult.line("paused" if tree.paused else "running")


func _cmd_pausemenu(args: Dictionary) -> ConsoleResult:
	var pause_menu: PauseMenu = _services.pause_menu
	var requested: Variant = args.get(&"state")
	var want_open: bool = not pause_menu.is_open() if requested == null else bool(requested)
	if want_open:
		pause_menu.open()
	else:
		pause_menu.close()
	return ConsoleResult.line("pause menu open" if pause_menu.is_open() else "pause menu closed")
