extends GutTest
## The console's `thrustlog`: the last seconds of the player's thrust, frame by frame, in a file.

const PATH: String = "user://test_thrust_log.csv"


func after_each() -> void:
	DirAccess.remove_absolute(PATH)


func test_it_saves_what_the_engines_did() -> void:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	main.waves_auto_start = false
	main.player_ship = &"ea_omega"
	add_child_autofree(main)
	await wait_physics_frames(2)
	(main.input_source as FakeInputSource).hold(&"main_right")
	await wait_physics_frames(30)
	var said: ConsoleResult = DebugConsole.registry.execute("thrustlog %s" % PATH)[0]
	assert_true(said.ok, "\n".join(said.lines))
	var lines: PackedStringArray = FileAccess.get_file_as_string(PATH).strip_edges().split("\n")
	assert_eq(lines[0], ThrustLog.COLUMNS)
	assert_gt(lines.size(), 10, "a line a frame")
	var names: PackedStringArray = lines[0].split(",")
	var last: PackedStringArray = lines[-1].split(",")
	assert_eq(last.size(), names.size())
	assert_eq(last[names.find("ship")], "ea_omega")
	assert_eq(last[names.find("right")], "1.000", "the side that burns")
	assert_eq(last[names.find("left")], "0.000", "the side that does not")
	assert_eq(last[names.find("engines")].split(" ").size(), 4, "every engine's level")
	assert_gt(int(last[0]), int(lines[1].split(",")[0]), "the newest frame last")


func test_it_keeps_only_the_last_frames() -> void:
	var main := (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	add_child_autofree(main)
	await wait_physics_frames(2)
	var log: ThrustLog = main.get_node(^"ThrustLog")
	for i: int in ThrustLog.FRAMES + 50:
		log._process(1.0 / 60.0)
	assert_eq(log.size(), ThrustLog.FRAMES)
	var lines: PackedStringArray = log.text().strip_edges().split("\n")
	assert_eq(lines.size(), ThrustLog.FRAMES + 1)
	assert_almost_eq(float(lines[-1].split(",")[1]) - float(lines[1].split(",")[1]), (ThrustLog.FRAMES - 1) / 60.0, 0.01, "the oldest went first")
