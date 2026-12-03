class_name CargoBayHost
extends Node
## Loading and unloading cargo at Babylon 5's cargo bay (M10-T101, Q122, Q124). A cargo vessel (`StationCall`) never docks: the
## pilot parks it beside the bay, targets the bay and holds X; the hold runs as long as the traffic's own load or unload of that
## hull (`CargoLoadTime`), with the HUD's prompt and bar as for any hold of X (`InteractionHost`). Completed, it flips the ship's
## cargo state (`StationCall.set_loaded`); let go, or out of reach, it stops with nothing changed, since nothing docks. Other
## hulls get no prompt. Main's child, a thin adapter: it fills in the bay's `cargo` interaction and keeps count.
##
## Console: provider and command `cargo`.

const NODE_NAME: String = "CargoBay"
const PROVIDER: StringName = &"cargo"
const ACTIONS: Array[StringName] = [&"status", &"park", &"hold", &"release", &"load", &"unload", &"time"]
## How long `cargo park` keeps trying to target the bay while the sensors catch up, s.
const SELECT_RETRY_S: float = 2.0

signal cargo_changed(ship: Ship, loaded: bool)

## The scene that knows the player.
var main: Main = null
## Seconds a hold takes when above 0, in place of the traffic's time (`cargo time`, for drives and tests).
var time_override_s: float = 0.0
## Completed loads and unloads, and holds given up part way (let go or out of reach), with the last one's reason.
var loads: int = 0
var unloads: int = 0
var aborts: int = 0
var last_abort: String = ""

var _wired: Station = null
var _was_holding: bool = false
var _ran_this_tick: bool = false
var _select_left_s: float = 0.0


## The label the prompt shows: what the hold will do, and how long it takes or has left (`LOAD CARGO (7:20)`).
static func label_text(loaded: bool, seconds_left: float) -> String:
	var total: int = ceili(maxf(seconds_left, 0.0))
	return "%s CARGO (%d:%02d)" % ["UNLOAD" if loaded else "LOAD", total / 60, total % 60]


func _ready() -> void:
	_register_console()


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)


func _physics_process(delta: float) -> void:
	var s: Station = station()
	if s != _wired:
		_wire(s)
	var interaction: TargetInteraction = _interaction()
	if interaction != null and is_vessel():
		var progress: float = progress()
		interaction.hold_s = hold_s()
		interaction.label = label_text(is_loaded(), hold_s() * (1.0 - progress))
	_count_abort()
	_ran_this_tick = false
	if _select_left_s > 0.0:
		_select_left_s -= delta
		if _select_bay():
			_select_left_s = 0.0


func station() -> Station:
	if main == null or main.far_props == null:
		return null
	var s: Station = main.far_props.station
	return s if s != null and is_instance_valid(s) and s.cargo_bay != null else null


## Whether the player flies a cargo vessel now.
func is_vessel() -> bool:
	return main != null and main.player_alive and main.ship != null and StationCall.is_cargo_vessel(main.player_type())


## Whether the player's ship carries cargo.
func is_loaded() -> bool:
	return main != null and StationCall.is_loaded(main.ship)


## Seconds the next hold takes in the player's hull: a load when empty, an unload when loaded.
func hold_s() -> float:
	if time_override_s > 0.0:
		return time_override_s
	return CargoLoadTime.of(main.player_type(), not is_loaded()) if main != null else 0.0


## Whether X is held for the cargo now (the bar is filling).
func holding() -> bool:
	return progress() > 0.0


## How far the hold has run, 0..1; 0 when X is not held for the cargo.
func progress() -> float:
	if main == null or main.interactions == null:
		return 0.0
	var offer: TargetInteraction = main.interactions.offer()
	if offer == null or offer.kind != &"cargo" or offer != _interaction():
		return 0.0
	return main.adapter.last.ui.interact_progress


## Whether the cargo bay offers the player its hold now (the bay targeted, within reach, in a cargo vessel).
func offered() -> bool:
	return main != null and main.interactions != null and main.interactions.offer() != null \
			and main.interactions.offer() == _interaction()


## A completed hold: loads an empty ship, unloads a loaded one. "" (it ran).
func complete() -> String:
	var loaded: bool = not is_loaded()
	StationCall.set_loaded(main.ship, loaded)
	if loaded:
		loads += 1
	else:
		unloads += 1
	_ran_this_tick = true
	_was_holding = false
	cargo_changed.emit(main.ship, loaded)
	return ""


## Puts the player at rest at the cargo bay's hold point, nose away from the bay as the traffic's freighters lie, and targets the
## bay. "" or why not.
func park() -> String:
	var s: Station = station()
	if s == null or not main.player_alive:
		return "no station or no player"
	main.world.return_home()  # the station's rail first (M7-T71)
	var bay: Dictionary = s.hardpoints.cargo_bay
	var hold: Vector3 = bay["cargo_bay_hold"]
	var toward: Vector3 = (bay["cargo_bay_hold_forward"] as Vector3).normalized()
	var at: Vector3 = s.to_global(hold)
	main.ship.reset_to(Transform3D(Basis.looking_at(-(s.global_basis * toward), s.global_basis.y), at))
	main.ship.linear_velocity = main.world.rest_velocity()
	main.ship.angular_velocity = Vector3.ZERO
	_select_left_s = SELECT_RETRY_S
	_select_bay()
	return ""


# The bay's `cargo` interaction does the load (a placeholder until T101), for cargo vessels only: other hulls see no prompt.
func _wire(s: Station) -> void:
	_wired = s
	_was_holding = false
	var interaction: TargetInteraction = _interaction()
	if interaction == null:
		return
	interaction.action = complete
	interaction.offered = is_vessel


func _interaction() -> TargetInteraction:
	if _wired == null or not is_instance_valid(_wired) or _wired.cargo_bay == null or _wired.cargo_bay.targetable == null:
		return null
	return _wired.cargo_bay.targetable.interaction


# A hold that stopped short of the end is an abort: nothing changes, it is only counted.
func _count_abort() -> void:
	var now: bool = holding()
	if _was_holding and not now and not _ran_this_tick:
		aborts += 1
		last_abort = "let go" if offered() else "out of reach"
	_was_holding = now


func _select_bay() -> bool:
	var s: Station = station()
	if s == null or main.ship == null:
		return false
	return main.ship.targeting.selected_id() == s.cargo_bay.targetable.get_instance_id() \
			or main.ship.targeting.select_id(s.cargo_bay.targetable.get_instance_id())


# --- console -----------------------------------------------------------------------------------------------------------


func _register_console() -> void:
	DebugConsole.registry.register_provider(PROVIDER, ConsoleVars.new({
		&"vessel": {"get": is_vessel, "doc": "The player's hull is a cargo vessel (the Saturns, the Bokmai)"},
		&"call": {"get": func() -> String: return StationCall.kind_name(main.player_type()) if main != null else "none",
				"doc": "How the player's hull calls at the station: docking_bay, cargo_bay or standoff"},
		&"loaded": {"get": is_loaded, "doc": "The player's ship carries cargo"},
		&"offered": {"get": offered, "doc": "A hold of X loads or unloads now (the bay targeted, within reach)"},
		&"hold_s": {"get": func() -> float: return hold_s() if is_vessel() else 0.0, "unit": "s",
				"doc": "How long the next load or unload takes (the traffic's own time for the hull)"},
		&"progress": {"get": progress, "doc": "How far the hold has run, 0..1"},
		&"holding": {"get": holding, "doc": "X is held for the cargo now"},
		&"loads": {"get": func() -> int: return loads, "doc": "Loads completed"},
		&"unloads": {"get": func() -> int: return unloads, "doc": "Unloads completed"},
		&"aborts": {"get": func() -> int: return aborts, "doc": "Holds given up part way (nothing changed)"},
		&"last_abort": {"get": func() -> String: return last_abort if aborts > 0 else "none",
				"doc": "Why the last hold stopped short: let go, or out of reach"},
		&"standoff_m": {"get": _standoff_m, "unit": "m",
				"doc": "From the player to the nearest standoff spot for oversize hulls (StandoffArea)"},
		&"in_standoff": {"get": func() -> bool: return _standoff_m() <= StandoffArea.station().room_m,
				"doc": "The player is within a standoff spot's room"},
	}), self)
	DebugConsole.registry.register_command(ConsoleCommand.new(PROVIDER,
			"Cargo at the cargo bay (M10-T101): status, park (at the bay's hold point, the bay targeted), hold (hold X for the whole load), release (let go), load / unload (set the cargo state), time [s] (a hold this long; 0 = the traffic's time)",
			[ConsoleArg.enum_optional(&"action", ACTIONS, &"status"), ConsoleArg.float_optional(&"seconds", null, 0.0, 3600.0)] \
					as Array[ConsoleArg]), _cmd_cargo, self)


func _standoff_m() -> float:
	var s: Station = station()
	if s == null or main.ship == null:
		return INF
	return StandoffArea.station().distance_to(s.to_local(main.ship.global_position))


func _cmd_cargo(args: Dictionary) -> ConsoleResult:
	match StringName(args[&"action"]):
		&"park":
			var why: String = park()
			return ConsoleResult.failure(why) if not why.is_empty() else ConsoleResult.line("parked at the cargo bay's hold point")
		&"hold":
			if not offered():
				return ConsoleResult.failure("no cargo hold offered (a cargo vessel, the cargo bay targeted, within %.0f m)"
						% Station.BAY_REACH_M)
			main.adapter.console_hold_s = hold_s() + 0.5
			return ConsoleResult.line("holding X for %.1f s" % main.adapter.console_hold_s)
		&"release":
			main.adapter.console_hold_s = 0.0
			return ConsoleResult.line("X let go")
		&"load", &"unload":
			if main.ship == null:
				return ConsoleResult.failure("no player ship")
			StationCall.set_loaded(main.ship, StringName(args[&"action"]) == &"load")
			return ConsoleResult.line("cargo %s" % ("loaded" if is_loaded() else "empty"))
		&"time":
			time_override_s = float(args[&"seconds"]) if args[&"seconds"] != null else 0.0
			return ConsoleResult.line("a hold takes %s" % ("%.1f s" % time_override_s if time_override_s > 0.0 else "the traffic's time"))
	return ConsoleResult.line("%s: %s, cargo %s, %s; hold %.1f s; loads %d, unloads %d, aborts %d" % [main.player_type(),
			StationCall.kind_name(main.player_type()), "loaded" if is_loaded() else "empty",
			"offered" if offered() else "not offered", hold_s() if is_vessel() else 0.0, loads, unloads, aborts])
