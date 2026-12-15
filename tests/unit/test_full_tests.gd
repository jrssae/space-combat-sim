extends GutTest
## The full-run switch: full-run files skip themselves unless `GUT_FULL=1`, which only `--full` and CI's nightly and manual runs set.

const FULL_FILES: Array[String] = [
	"res://tests/unit/test_cargo_carry_clearance.gd",
	"res://tests/integration/test_vortex_hold.gd",
	"res://tests/integration/test_gravity_orbit.gd",
	"res://tests/integration/test_station_tour.gd",
	"res://tests/integration/test_ai_attack.gd",
	"res://tests/integration/test_turret_defense.gd",
	"res://tests/integration/test_nav_goto.gd",
	"res://tests/integration/test_ai_ram.gd",
	"res://tests/integration/test_speed_and_autotrack.gd",
	"res://tests/integration/test_heavy_cannon.gd",
]

var _saved: String = ""


func before_each() -> void:
	_saved = OS.get_environment(FullTests.ENV)


func after_each() -> void:
	OS.set_environment(FullTests.ENV, _saved)


func test_the_switch_reads_the_environment() -> void:
	OS.set_environment(FullTests.ENV, "")
	assert_false(FullTests.enabled())
	assert_typeof(FullTests.skip_reason(), TYPE_STRING, "off: skipped, with a reason (GUT skips on any String)")
	OS.set_environment(FullTests.ENV, "1")
	assert_true(FullTests.enabled())
	assert_eq(FullTests.skip_reason(), false, "on: runs (a String, even empty, would skip it)")


func test_every_named_full_run_file_skips_itself_when_the_switch_is_off() -> void:
	for path: String in FULL_FILES:
		var script := load(path) as GDScript
		assert_not_null(script, path)
		var instance: Object = script.new()
		assert_true(instance.has_method("should_skip_script"), "%s asks the switch" % path)
		OS.set_environment(FullTests.ENV, "")
		assert_typeof(instance.call("should_skip_script"), TYPE_STRING, "%s skips with the switch off" % path)
		OS.set_environment(FullTests.ENV, "1")
		assert_eq(instance.call("should_skip_script"), false, "%s runs with it on" % path)
		instance.free()


func test_the_full_run_and_the_nightly_ci_set_the_switch_and_the_gate_leaves_it_off() -> void:
	var runner: String = FileAccess.get_file_as_string("res://scripts/run_tests.sh")
	assert_true(runner.contains("export GUT_FULL=1"), "--full turns it on")
	assert_true(runner.contains("export GUT_FULL=\"${GUT_FULL:-0}\""), "--standard leaves it off")
	var ci: String = FileAccess.get_file_as_string("res://.github/workflows/ci.yml")
	assert_true(ci.contains("GUT_FULL: \"1\""), "windows-full runs them")
	assert_true(ci.contains("GUT_FULL: ${{ (github.event_name == 'workflow_dispatch' || github.event_name == 'schedule') && '1' || '0' }}"),
			"the Linux shards run them on the nightly and manual runs only")
