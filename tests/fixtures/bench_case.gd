class_name BenchCase
extends TestSteps
## The shared harness of the bench tests: the real main scene in free flight, the report folder each test starts clean,
## and the steps that run a bench line and read what it wrote.

const ROOT: String = "user://test_bench"
const STAGE_KEYS: Array[StringName] = [&"tick_us", &"ai_us", &"scan_us", &"physics_us", &"resolvers_us", &"targeting_us",
		&"rebase_us", &"ships"]
const ENTITY_KEYS: Array[String] = ["fighters_near", "fighters_far", "capitals", "turrets", "interceptors", "beams", "missiles",
		"mines", "bolts", "asteroids", "launches", "sides"]

var main: Main


func before_each() -> void:
	get_tree().paused = false
	ContactScan.invalidate()
	main = (load("res://src/game/main.tscn") as PackedScene).instantiate() as Main
	main.input_source = FakeInputSource.new()
	main.waves_auto_start = false
	main.scenario_path = ScenarioLoader.FREE_FLIGHT_PATH
	add_child_autofree(main)
	main.bench.report_root = ROOT
	await _ticks(2)


func after_each() -> void:
	DebugConsole.flags.invulnerable = false
	ContactScan.invalidate()
	Factions.reset()


# The bench's capitals in play whose type is `type` (any when empty).
func _capitals(type: StringName = &"") -> Array[CapitalShip]:
	return main.bench.capitals().filter(func(c: CapitalShip) -> bool: return type == &"" or c.type_id == type)


func _read(path: String) -> Variant:
	return DebugConsole.registry.read(path)["value"]


func _summary_of(label: String) -> Dictionary:
	var path: String = ROOT.path_join(label).path_join("summary.json")
	assert_true(FileAccess.file_exists(path), "%s written" % path)
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	assert_true(parsed is Dictionary, "summary.json is a JSON object")
	return parsed if parsed is Dictionary else {}


func _run(line: String) -> void:
	var result: ConsoleResult = _exec(line)
	assert_true(result.ok, "%s: %s" % [line, result.text()])
	await wait_for_signal(main.bench.finished, 60.0, "the bench finishes")
