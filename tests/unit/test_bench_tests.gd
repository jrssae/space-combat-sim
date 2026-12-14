extends GutTest
## The cost file switch: cost files skip themselves unless `GUT_BENCH=1`, and `scripts/bench_quick.sh` runs every one of them.

const QUICK: String = "res://scripts/bench_quick.sh"

var _saved: String = ""


func before_each() -> void:
	_saved = OS.get_environment(BenchTests.ENV)


func after_each() -> void:
	OS.set_environment(BenchTests.ENV, _saved)


func test_the_switch_reads_the_environment() -> void:
	OS.set_environment(BenchTests.ENV, "")
	assert_false(BenchTests.enabled())
	assert_typeof(BenchTests.skip_reason(), TYPE_STRING, "off: skipped, with a reason (GUT skips on any String)")
	OS.set_environment(BenchTests.ENV, "1")
	assert_true(BenchTests.enabled())
	assert_eq(BenchTests.skip_reason(), false, "on: runs (a String, even empty, would skip it)")


func test_the_quick_check_runs_every_cost_file_with_the_switch_on() -> void:
	var quick: String = FileAccess.get_file_as_string(QUICK)
	assert_true(quick.contains("GUT_BENCH=1"), "bench_quick.sh turns the switch on")
	var cost_files: PackedStringArray = []
	_collect("res://tests", cost_files)
	assert_gt(cost_files.size(), 0, "there are cost files")
	for path: String in cost_files:
		assert_true(quick.contains(path), "%s is in bench_quick.sh's COST_FILES" % path)
	var regex := RegEx.create_from_string("res://tests/[A-Za-z0-9_/]+\\.gd")
	for found: RegExMatch in regex.search_all(quick):
		assert_true(FileAccess.file_exists(found.get_string()), "%s exists" % found.get_string())
		assert_has(cost_files, found.get_string(), "%s is a cost file" % found.get_string())


# Every GUT file under `dir` that returns the switch's skip verdict (this one only names it).
func _collect(dir: String, out: PackedStringArray) -> void:
	for sub: String in DirAccess.get_directories_at(dir):
		_collect(dir.path_join(sub), out)
	for file: String in DirAccess.get_files_at(dir):
		if file.begins_with("test_") and file.ends_with(".gd"):
			var path: String = dir.path_join(file)
			if path != (get_script() as Script).resource_path and FileAccess.get_file_as_string(path).contains("return BenchTests.skip_reason()"):
				out.append(path)
