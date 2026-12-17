class_name CargoBayCase
extends GutTest
## The shared setup of the cargo bay's tests: the real main scene at Babylon 5's cargo bay, flown with the physics rate and
## the time scale raised together, and the steps that start, hold, run and read a visit.

const SHORT_S: float = 3.0
const DT: float = 1.0 / 60.0
const SPEED_UP: float = 8.0

var main: Main
var source: FakeInputSource
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	ContactScan.invalidate()


func _start(ship: StringName, raiders: int = 0) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.raider_pool_size = raiders
	main.player_ship = ship
	add_child_autofree(main)
	await _ticks(2)
	if main.far_props.station == null or main.cargo_bay.station() == null:
		pending("the babylon5_station_ref asset is not generated")
		return false
	if main.traffic != null:
		main.traffic.auto = false  # no freighter of the run's own takes the bay meanwhile
	return true


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _seconds(s: float) -> void:
	await _ticks(ceili(s * float(Engine.physics_ticks_per_second)))


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _until(done: Callable, limit_ticks: int) -> bool:
	for i: int in limit_ticks:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


# Holds X (pad, or Tab with `keyboard`) for `seconds`, then lets go.
func _hold_x(seconds: float, keyboard: bool = false) -> void:
	source.hold(InputAdapter.AUTOTRACK, 1.0, keyboard)
	await _seconds(seconds)
	source.release(InputAdapter.AUTOTRACK)
	await _ticks(2)


# Parks at the bay (or `out_m` off the lane), the bay targeted, the pods' work shortened.
func _park(out_m: float = 0.0) -> void:
	assert_true(_run("cargo park %f" % out_m).ok)
	assert_true(_run("cargo time %f" % SHORT_S).ok)
	await _until(func() -> bool: return main.cargo_bay.offered(), 60)
	await _ticks(1)


# The short hold that starts a visit: the settings' hold and a little.
func _start_hold(keyboard: bool = false) -> void:
	await _hold_x(main.interactions.hold_s() + 0.2, keyboard)


func _state() -> String:
	return String(DebugConsole.registry.read("cargo.state")["value"])


func _at_hold() -> float:
	var s: Station = main.far_props.station
	return main.ship.global_position.distance_to(s.to_global(s.hardpoints.cargo_bay["cargo_bay_hold"]))


# Whether the ship looks as its cargo state says: the hull as built when loaded, without its cargo blocks when empty.
func _look_is(loaded: bool) -> bool:
	var empty_look: bool = false
	for child: Node in main.ship.get_children():
		empty_look = empty_look or (child is FreighterCargo and not (child as FreighterCargo).restored)
	return main.ship.hull.visible == loaded and empty_look == not loaded


# Starts a visit at the traffic's own time, the clock sped up, and waits for the pods' work.
func _start_real_visit() -> void:
	assert_true(_run("cargo park").ok)
	assert_true(_run("cargo time 0").ok)
	await _until(func() -> bool: return main.cargo_bay.offered(), 60)
	_fast()
	assert_true(_run("cargo start").ok)
	assert_true(await _until(func() -> bool: return _state() == "work", roundi(120.0 / DT * SPEED_UP)), "the pods' work starts")


func _pods_home(pods_before: int) -> bool:
	return await _until(func() -> bool: return main.far_props.station.cargo_pods.pods.size() == pods_before, roundi(150.0 / DT))
