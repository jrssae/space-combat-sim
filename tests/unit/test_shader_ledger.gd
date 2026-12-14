extends GutTest
## What the game remembers of the shaders it built: each part once per computer, and again on another one.

const PATH: String = "user://test_shaders_built.cfg"


func before_each() -> void:
	ShaderLedger.path = PATH
	DirAccess.remove_absolute(PATH)


func after_all() -> void:
	DirAccess.remove_absolute(PATH)
	ShaderLedger.path = ShaderLedger.DEFAULT_PATH


func test_a_part_is_first_until_it_is_built() -> void:
	assert_true(ShaderLedger.is_first(ShaderLedger.MENU))
	ShaderLedger.mark_built(ShaderLedger.MENU)
	assert_false(ShaderLedger.is_first(ShaderLedger.MENU))
	assert_true(ShaderLedger.is_first(ShaderLedger.FLIGHT), "the other part has its own entry")
	ShaderLedger.mark_built(ShaderLedger.FLIGHT)
	assert_false(ShaderLedger.is_first(ShaderLedger.MENU), "and keeps this one")


func test_another_computer_builds_them_again() -> void:
	var file := ConfigFile.new()
	file.set_value("built_on", ShaderLedger.MENU, "another system")
	assert_eq(file.save(PATH), OK)
	assert_true(ShaderLedger.is_first(ShaderLedger.MENU))


func test_a_new_version_of_the_game_does_not() -> void:
	var version: String = str(ProjectSettings.get_setting("application/config/version"))
	assert_false(ShaderLedger.this_computer().contains(version), "the driver keeps the shaders of the last version")


func test_a_broken_file_only_means_first() -> void:
	var file: FileAccess = FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string("[built_on\nmenu=")
	file.close()
	assert_true(ShaderLedger.is_first(ShaderLedger.MENU))
	assert_engine_error_count(1, "the engine says it cannot parse it")
