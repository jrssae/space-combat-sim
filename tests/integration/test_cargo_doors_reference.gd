extends GutTest
## The cargo bay doors on the reference Babylon 5 in play (`StationCargoDoors`): both leaves are built on the frame, the console holds
## them open (the starboard leaf slides its whole travel to starboard, the port one to port) and gives them back to the traffic,
## which shuts them with nothing waiting; the provider reads them. Skipped while that station is not generated.

const SCENARIO: String = "res://data/scenarios/station_launch.json"

var main: Main
var station: Station
var _model_before: Variant = null


@warning_ignore("untyped_declaration")  # GutTest declares it untyped
func should_skip_script():
	var why: String = StationModel.problem(StationModel.id_of(StationModel.REFERENCE))
	return false if why.is_empty() else "the reference station: %s" % why


func before_each() -> void:
	get_tree().paused = false
	_model_before = Settings.get_value(StationModel.SETTING)
	Settings.set_value(StationModel.SETTING, StationModel.REFERENCE)
	StationModel.reset()
	ContactScan.invalidate()


func after_each() -> void:
	get_tree().paused = false
	Settings.set_value(StationModel.SETTING, _model_before)
	StationModel.reset()
	ContactScan.invalidate()


func _start() -> bool:
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = SCENARIO
	main.raider_pool_size = 0
	main.waves_auto_start = false
	add_child_autofree(main)
	await get_tree().physics_frame
	await get_tree().physics_frame
	station = main.far_props.station
	return station != null


func _run(line: String) -> ConsoleResult:
	return DebugConsole.registry.execute(line)[0]


func _until(done: Callable, limit_s: float) -> bool:
	var t0: float = SimClock.now()
	while SimClock.now() - t0 < limit_s:
		if done.call():
			return true
		await get_tree().physics_frame
	return bool(done.call())


func test_the_console_slides_the_leaves_sideways_open_and_the_traffic_shuts_them() -> void:
	assert_true(await _start(), "station_launch starts")
	assert_eq(station.asset_id, StationModel.id_of(StationModel.REFERENCE))
	var doors: StationCargoDoors = station.cargo_doors
	assert_not_null(doors, "the reference station's cargo bay has doors")
	if doors == null:
		return
	assert_eq(doors.leaves.count(), 2, "both leaves are built on the frame")
	assert_true(doors.leaves.on_hull(), "drawn with their section's hull")
	assert_eq(doors.leaves.tint, Vector3.ONE, "at the bay walls' own brightness")
	assert_gt(doors.open_m, 145.4, "each slides past the room's side wall")
	assert_true(doors.gate.doors.is_shut(), "shut with nothing waiting")
	var starboard: Vector3 = doors.leaves.leaf_origin(0)
	var port: Vector3 = doors.leaves.leaf_origin(1)
	var result: ConsoleResult = _run("cargodoors open")
	assert_true(result.ok, "\n".join(result.lines))
	assert_true(await _until(func() -> bool: return doors.gate.doors.is_open(), 30.0), "held open, they open")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_almost_eq(doors.leaves.leaf_origin(0) - starboard, Vector3.RIGHT * doors.open_m, Vector3.ONE * 0.05, "starboard")
	assert_almost_eq(doors.leaves.leaf_origin(1) - port, Vector3.LEFT * doors.open_m, Vector3.ONE * 0.05, "port")
	assert_eq(DebugConsole.registry.execute("get cargo_doors.state")[0].lines[0], "cargo_doors.state = open", "the provider reads them")
	_run("cargodoors auto")
	assert_true(await _until(func() -> bool: return doors.gate.doors.is_shut(), 30.0), "given back, they shut")
	await get_tree().process_frame
	await get_tree().process_frame
	assert_almost_eq(doors.leaves.leaf_origin(0).distance_to(starboard), 0.0, 0.05, "and the leaves are back")
	assert_string_contains(_run("cargodoors").text(), "shut")
