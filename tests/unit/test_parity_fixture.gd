extends GutTest
## The parity recordings' guard (M4-T37 fix round 1): recording mode rewrites the stored references from the code that runs,
## so it refuses on CI, where nobody reviews what it would write. And the platform switch (M9-T05): Linux reads the
## recordings bit for bit unless the Windows mode is forced.

var _saved: Dictionary = {}


func before_each() -> void:
	for key: String in [ParityFixture.ENV, "CI", ParityFixture.WINDOWS_MODE_ENV]:
		_saved[key] = OS.get_environment(key)


func after_each() -> void:
	for key: String in _saved.keys():
		OS.set_environment(key, _saved[key])


func test_recording_runs_when_asked_off_ci() -> void:
	OS.set_environment(ParityFixture.ENV, "1")
	OS.set_environment("CI", "")
	OS.set_environment(ParityFixture.WINDOWS_MODE_ENV, "")
	if OS.get_name() != "Linux":
		pass_test("recording runs on Linux only (the Windows mode refuses it)")
		return
	assert_true(ParityFixture.recording(), "asked for, not on CI, on Linux: records")


func test_recording_refuses_on_ci() -> void:
	OS.set_environment(ParityFixture.ENV, "1")
	OS.set_environment("CI", "true")
	assert_false(ParityFixture.recording(), "on CI the recordings are only read")
	assert_push_error("refuses", "and says why")


func test_no_recording_unless_asked() -> void:
	OS.set_environment(ParityFixture.ENV, "")
	OS.set_environment("CI", "true")
	assert_false(ParityFixture.recording())


# --- the platform switch (M9-T05) ----------------------------------------------------------------------------------------


func test_linux_reads_the_recordings_bit_for_bit_unless_forced() -> void:
	assert_true(ParityFixture.exact_on("Linux", false), "Linux without the variable is exact")
	assert_false(ParityFixture.exact_on("Linux", true), "the variable forces the Windows mode on Linux")
	assert_false(ParityFixture.exact_on("Windows", false), "Windows takes its own mode")
	assert_false(ParityFixture.exact_on("macOS", false), "and so does any other platform")


func test_this_run_takes_the_mode_its_platform_and_variable_say() -> void:
	OS.set_environment(ParityFixture.WINDOWS_MODE_ENV, "")
	assert_eq(ParityFixture.exact(), OS.get_name() == "Linux", "unforced: exact on Linux only")
	OS.set_environment(ParityFixture.WINDOWS_MODE_ENV, "1")
	assert_false(ParityFixture.exact(), "forced: the Windows mode")


func test_recording_refuses_in_the_windows_mode() -> void:
	OS.set_environment(ParityFixture.ENV, "1")
	OS.set_environment("CI", "")
	OS.set_environment(ParityFixture.WINDOWS_MODE_ENV, "1")
	assert_false(ParityFixture.recording(), "the recordings are Linux's bits; the Windows mode never writes them")
	assert_push_error("Windows mode", "and says why")
