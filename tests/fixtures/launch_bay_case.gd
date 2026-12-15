class_name LaunchBayCase
extends GutTest
## The shared setup of the cobra-bay launch tests: the real main scene on the `station_launch` scenario, the fixed
## step, and the steps that run it and read where a ship is on the turning drum. A case sets `station_model` to run on another of
## the station's models (`StationModel`); it is put back after each test.

const DT: float = 1.0 / 60.0
const SCENARIO: String = "res://data/scenarios/station_launch.json"

var main: Main
var station: Station
var source: FakeInputSource
var shots_seen: PackedStringArray = PackedStringArray()
var station_model: StringName = StationModel.PROCGEN
var _model_before: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_model_before = Settings.get_value(StationModel.SETTING)
	Settings.set_value(StationModel.SETTING, station_model)
	StationModel.reset()
	ContactScan.invalidate()
	shots_seen = PackedStringArray()


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(StationModel.SETTING, _model_before)
	StationModel.reset()
	ContactScan.invalidate()


func _start() -> void:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = SCENARIO
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	station = main.far_props.station


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
		var shot: CinematicShot = main.camera_rig.playing_shot() if main != null else null
		if shot != null and (shots_seen.is_empty() or shots_seen[-1] != String(shot.id)):
			shots_seen.append(String(shot.id))


func _until(done: Callable, limit: int) -> bool:
	for i: int in limit:
		if done.call():
			return true
		await _ticks(1)
	return bool(done.call())


func _ship(ship_name: String) -> Combatant:
	for c: Combatant in main.ships.alive():
		if c.display_name == ship_name:
			return c
	return null


# Where the drum carries a point given in its frame, now (the drum's body after this tick's step).
func _on_drum(point: Vector3) -> Vector3:
	return station.to_world(point, StationHardpoints.DRUM)
