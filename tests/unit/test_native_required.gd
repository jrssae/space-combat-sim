extends GutTest
## The native library is required (M4-T37, Q57 and Q67): `NativeLib` names every class the game needs, says which are
## missing, and the game refuses to start without them with a clear message and exit code 1. The start is checked in a
## fresh headless process, told to require a class no library has (`--native-require=`), since this process has the
## library loaded. A library built from other sources than the checkout's is refused the same way; there the fresh process
## is told to compare with another folder (`--native-sources=`).

const FAKE_CLASS: StringName = &"ScsNoSuchClass"
const OTHER_SOURCES: String = "user://test_native_required"


func after_each() -> void:
	DirAccess.remove_absolute(OTHER_SOURCES + "/src/lib.rs")
	DirAccess.remove_absolute(OTHER_SOURCES + "/src")
	DirAccess.remove_absolute(OTHER_SOURCES)


# A folder of sources this library was not built from.
func _other_sources() -> String:
	DirAccess.make_dir_recursive_absolute(OTHER_SOURCES + "/src")
	var file := FileAccess.open(OTHER_SOURCES + "/src/lib.rs", FileAccess.WRITE)
	file.store_string("// another library\n")
	file.close()
	return ProjectSettings.globalize_path(OTHER_SOURCES)


# Starts the game in a fresh headless process, checks that it exits with 1 and prints `why`.
func _assert_refuses(arg: String, why: String) -> void:
	await get_tree().process_frame  # OS.execute blocks; one idle frame keeps the runner's output in order
	var args := PackedStringArray(["--headless", "--path", ProjectSettings.globalize_path("res://"), "--", arg,
			"--console-exec=wait 120; quit"])
	var output: Array = []
	var code: int = OS.execute(OS.get_executable_path(), args, output, true)
	var text: String = "\n".join(output)
	assert_eq(code, 1, "the game exits with 1 (%s)" % text.right(400))
	assert_string_contains(text, why, "and prints why")


func test_every_required_class_is_registered_in_this_build() -> void:
	assert_gt(NativeLib.REQUIRED.size(), 5, "the list names the library's classes")
	assert_eq(NativeLib.missing(), PackedStringArray(), "this build registers every one of them")
	assert_eq(NativeLib.refusal(), "", "so nothing refuses")


func test_a_missing_class_is_named_with_how_to_build_the_library() -> void:
	var classes: Array[StringName] = [SimCore.NATIVE_CLASS, FAKE_CLASS]
	assert_eq(NativeLib.missing(classes), PackedStringArray([String(FAKE_CLASS)]), "only the missing class is named")
	var why: String = NativeLib.refusal(classes)
	assert_string_contains(why, String(FAKE_CLASS))
	assert_string_contains(why, "scripts/build_native.sh")
	assert_string_contains(why, "bin/" + NativeLib.library_file())
	var expected_file: String = "libscs_native.so"
	match OS.get_name():
		"Windows":
			expected_file = "scs_native.dll"
		"macOS":
			expected_file = "libscs_native.dylib"
	assert_eq(NativeLib.library_file(), expected_file, "named per OS")
	assert_string_contains(why, "rustup", "names what the build needs")
	assert_string_contains(why, "--import", "and the import that registers the library")


func test_the_game_refuses_to_start_without_a_required_class() -> void:
	await _assert_refuses("--native-require=" + String(FAKE_CLASS), NativeLib.refusal([FAKE_CLASS]))


func test_a_library_built_from_other_sources_is_refused_with_what_to_do() -> void:
	var why: String = NativeLib.out_of_date(_other_sources())
	assert_string_contains(why, "out of date")
	assert_string_contains(why, "bin/" + NativeLib.library_file())
	assert_string_contains(why, "scripts/build_native.sh")


func test_this_build_fits_the_checkout_and_no_sources_mean_no_check() -> void:
	var sources: String = ProjectSettings.globalize_path(NativeLib.SOURCES)
	assert_true(DirAccess.dir_exists_absolute(sources.path_join("src")), "the checkout has the sources")
	assert_eq(NativeLib.out_of_date(sources), "", "this build was made from them")
	assert_eq(NativeLib.out_of_date(""), "", "an exported game compares nothing")
	assert_eq(NativeLib.out_of_date(ProjectSettings.globalize_path("user://no_such_folder")), "", "nor does a folder without sources")


func test_the_game_refuses_to_start_with_a_library_built_from_other_sources() -> void:
	var other: String = _other_sources()
	await _assert_refuses("--native-sources=" + other, NativeLib.out_of_date(other))
