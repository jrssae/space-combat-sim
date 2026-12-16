class_name DockingCase
extends GutTest
## The shared setup of the docking tests: the real main scene on `station_dock`, flown with the physics rate and the time
## scale raised together, and the steps that run it and read a ship's place on the docking lane. A case sets `station_model` to run
## on another of the station's models (`StationModel`); it is put back after each test.

const SCENARIO: String = "res://data/scenarios/station_dock.json"
const SPEED_UP: float = 8.0

var main: Main
var station: Station
var source: FakeInputSource
var rams: int = 0
var shots_seen: PackedStringArray = PackedStringArray()
var _rate_backup: int = 60
var _scale_backup: float = 1.0
var _steps_backup: int = 8
var station_model: StringName = StationModel.PROCGEN
var _model_before: Variant = null


func before_each() -> void:
	get_tree().paused = false
	_model_before = Settings.get_value(StationModel.SETTING)
	Settings.set_value(StationModel.SETTING, station_model)
	StationModel.reset()
	DockingBayFit.reset()
	ContactScan.invalidate()
	rams = 0
	shots_seen = PackedStringArray()
	_rate_backup = Engine.physics_ticks_per_second
	_scale_backup = Engine.time_scale
	_steps_backup = Engine.max_physics_steps_per_frame


func after_each() -> void:
	Engine.physics_ticks_per_second = _rate_backup
	Engine.time_scale = _scale_backup
	Engine.max_physics_steps_per_frame = _steps_backup
	get_tree().paused = false
	Settings.set_value(StationModel.SETTING, _model_before)
	StationModel.reset()
	DockingBayFit.reset()
	ContactScan.invalidate()


func _start(scenario: String = SCENARIO) -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	source = FakeInputSource.new()
	main.input_source = source
	main.scenario_path = _scenario_for_model(scenario)
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await _ticks(2)
	station = main.far_props.station
	if station == null:
		return scenario != SCENARIO  # a scenario without a station is what some tests want
	main.combatant.damageable.hit_taken.connect(func(info: HitInfo) -> void:
		rams += 1 if info != null and info.cause == HitInfo.CAUSE_RAM else 0)
	return true


# station_dock places Babylon 5 in the player's coordinates as today's station needs; on another model the station is moved along
# its axis so the player starts as far off that model's docking bay (a copy under user://).
func _scenario_for_model(scenario: String) -> String:
	if scenario != SCENARIO or station_model == StationModel.PROCGEN:
		return scenario
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(scenario))
	var at: Array = (data["anchor"] as Dictionary)["at"]
	at[2] = float(at[2]) + _mouth_z(Station.ASSET_ID) - _mouth_z(StationModel.id_of(station_model))
	var path: String = "user://test_station_dock_%s.json" % station_model
	var file: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(data))
	file.close()
	return path


# Where a station model's docking bay mouth lies along its axis, in the station's frame, m.
static func _mouth_z(asset_id: String) -> float:
	var manifest: Dictionary = MeshAssets.read_manifest(asset_id)
	var bay: Dictionary = StationHardpoints.from_manifest(manifest).main_docking_bay
	var pivot: Array = ((manifest.get("pieces", {}) as Dictionary).get("drum", {}) as Dictionary).get("pivot", [0.0, 0.0, 0.0])
	return (bay.get("main_docking_bay_mouth", Vector3.ZERO) as Vector3).z + float(pivot[2])


func _fast() -> void:
	Engine.physics_ticks_per_second = roundi(60.0 * SPEED_UP)
	Engine.time_scale = SPEED_UP
	Engine.max_physics_steps_per_frame = maxi(_steps_backup, roundi(SPEED_UP))


func _ticks(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame
		_note_shot()


func _note_shot() -> void:
	var shot: CinematicShot = main.camera_rig.playing_shot() if main != null and is_instance_valid(main) else null
	if shot != null and (shots_seen.is_empty() or shots_seen[-1] != String(shot.id)):
		shots_seen.append(String(shot.id))


# Flies until `done` or `limit_s` of sim time; whether it was done.
func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await get_tree().physics_frame
		_note_shot()
	return bool(done.call())


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _ship(ship_name: String) -> Combatant:
	for c: Combatant in main.ships.alive():
		if c.display_name == ship_name:
			return c
	return null


func _local(ship: Ship) -> Vector3:
	return station.global_transform.affine_inverse() * ship.global_position


func _speed(ship: Ship) -> float:
	return (ship.linear_velocity - main.world.anchored_velocity()).length()


func _state() -> String:
	return String(DebugConsole.registry.read("dock.player")["value"])


func _damage(c: Combatant, hull_left: float) -> void:
	c.damageable.hull.apply(c.damageable.hull.max_hp * (1.0 - hull_left))


# What the roster says `ship_name` is doing: the director's row and the HUD's line for it.
func _roster(ship_name: String) -> Array[String]:
	var behaviour: String = ""
	for row: Dictionary in main.wings.hud_roster():
		if row["callsign"] == ship_name:
			behaviour = str(row["behaviour"])
	var line: String = ""
	for row: HudLayout.RosterRow in HudLayout.compute(main._build_hud_input()).roster_rows:
		if row.text.begins_with(ship_name):
			line = row.text
	return [behaviour, line]


func _select_bay() -> void:
	assert_true(main.ship.targeting.select_id(station.docking_bay.targetable.get_instance_id()), "the bay can be selected")
	await _ticks(1)


# How far along the docking lane `ship` is from the mouth (negative outside), and how far off its line, m.
func _on_lane(ship: Ship) -> Vector2:
	var plan: DockingPlan = main.docking.plan
	var axis: Vector3 = (plan.mouth - (plan.dock_in[0]["at"] as Vector3)).normalized()
	var local: Vector3 = _local(ship)
	return Vector2((local - plan.mouth).dot(axis), DockAutopilot.off_axis_m(local, plan.mouth, axis))
