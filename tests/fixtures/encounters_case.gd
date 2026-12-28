class_name EncountersCase
extends GutTest
## The shared setup of the free-flight encounters' tests: a real main scene with the encounters on or off over a small
## pools file, flown with the physics rate and the time scale raised together, and the steps that read the director.

const SMALL: String = "res://tests/fixtures/encounters/small.json"
## Two allies only, so most patrols cannot start and another kind stands in.
const PACE: String = "res://tests/fixtures/encounters/pace.json"
const SEED: int = 5
## Ticks per real tick: the physics rate and the time scale raised together, so each step is still 1/60 s of sim time.
const SPEED_UP: float = 4.0

var main: Main
var _settings_backup: Dictionary = {}
var _rate_backup: int = 60
var _scale_backup: float = 1.0


func before_each() -> void:
	get_tree().paused = false
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	for key: StringName in [&"encounter_max_ships", &"encounter_interval_s"]:
		_settings_backup[key] = Settings.get_value(key)


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	for key: StringName in _settings_backup:
		Settings.set_value(key, _settings_backup[key])
	DebugConsole.flags.invulnerable = false
	get_tree().paused = false


func _make_main(encounters_on: bool, pools_path: String = SMALL, seed_value: int = SEED) -> Main:
	var m := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	m.input_source = FakeInputSource.new()
	m.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	m.scenario_seed = seed_value
	m.encounters = encounters_on
	m.encounter_pools_path = pools_path
	add_child_autofree(m)
	await wait_physics_frames(2)
	return m


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute_tokens(line.split(" ", false))


func _director() -> EncounterDirector:
	return main.encounter_director


func _range_from_player(c: Combatant) -> float:
	return c.ship.global_position.distance_to(main.ship.global_position)


# Flies `seconds` of sim time at `speed_up`, stopping early when `done` says so.
func _fly(seconds: float, done: Callable = Callable(), speed_up: float = SPEED_UP) -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * speed_up)
	Engine.time_scale = speed_up
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < seconds:
		await get_tree().physics_frame
		if done.is_valid() and bool(done.call()):
			break
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup


# A raid of the plan's draws, aimed as asked.
func _raid(at_civilian: bool, min_count: int = 2) -> EncounterEvent:
	for i: int in 200:
		var e: EncounterEvent = _director().plan.event(EncounterDirector.FORCED_INDEX + 500 + i, &"raid")
		if e.count() >= min_count:
			e.at_civilian = at_civilian
			e.target_pick = 0.0
			return e
	return null
