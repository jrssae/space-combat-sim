extends GutTest
## `JsonFile`: what each way of reading a file gives for one that is good, missing, broken or holds something else, and which lists are
## vectors.

const PATH: String = "user://test_json_file.json"
const MISSING: String = "user://no_such_file.json"


func after_each() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(PATH))


func _write(text: String) -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(text)
	file.close()


func test_a_good_file_reads_the_same_every_way() -> void:
	_write('{"a": [1, 2.5]}')
	var held: Dictionary = {"a": [1.0, 2.5]}
	assert_eq(JsonFile.read(PATH), held)
	assert_eq(JsonFile.read_if_any(PATH), held)
	assert_eq(JsonFile.object_if_any(PATH), held)
	assert_eq(JsonFile.load_checked(PATH), {"data": held, "error": ""})


func test_a_missing_file_is_quiet_only_where_it_may_be_missing() -> void:
	assert_null(JsonFile.read_if_any(MISSING))
	assert_eq(JsonFile.object_if_any(MISSING), {})
	assert_eq(JsonFile.load_checked(MISSING)["error"], "%s: cannot open (File not found)" % MISSING)
	assert_engine_error_count(0)
	assert_null(JsonFile.read(MISSING))
	assert_engine_error("Parse JSON failed")


func test_a_broken_file_says_the_line() -> void:
	_write('{"a": 1,\n"b" 2}')
	var got: Dictionary = JsonFile.load_checked(PATH)
	assert_null(got["data"])
	assert_string_contains(got["error"], "%s: invalid JSON at line 1: Expected ':'" % PATH)  # the engine counts from 0
	assert_engine_error_count(0)
	assert_eq(JsonFile.object_if_any(PATH), {})
	assert_engine_error("Parse JSON failed")


func test_a_file_without_an_object_is_an_empty_one() -> void:
	_write("[1, 2]")
	assert_eq(JsonFile.object_if_any(PATH), {})
	assert_eq(JsonFile.read_if_any(PATH), [1.0, 2.0])


func test_an_entry_of_a_table_is_a_copy_of_its_own() -> void:
	_write('{"one": {"share": 0.5}, "two": 3}')
	var got: Dictionary = JsonFile.entry(PATH, "one")
	assert_eq(got, {"share": 0.5})
	got["share"] = 1.0
	assert_eq(JsonFile.entry(PATH, "one"), {"share": 0.5})
	for none: String in ["two", "three"]:
		assert_eq(JsonFile.entry(PATH, none), {}, none)
	assert_eq(JsonFile.entry(MISSING, "one"), {})
	JsonFile._tables.erase(PATH)


func test_only_three_numbers_or_a_vector_are_a_vector() -> void:
	var at := Vector3(1.0, 2.0, 3.5)
	for good: Variant in [[1, 2, 3.5], at]:
		assert_eq(JsonFile.vec3(good, Vector3.UP), at)
		assert_eq(JsonFile.vec3_or_null(good), at)
	for bad: Variant in [null, [], [1, 2], [1, 2, 3, 4], [1, "2", 3], [1, null, 3], "1, 2, 3", {"x": 1}]:
		assert_eq(JsonFile.vec3(bad), Vector3.ZERO, str(bad))
		assert_eq(JsonFile.vec3(bad, Vector3.UP), Vector3.UP, str(bad))
		assert_null(JsonFile.vec3_or_null(bad), str(bad))
		assert_false(JsonFile.is_vec3(bad), str(bad))
