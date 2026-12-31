extends GutTest
## The project's Newtonian physics settings (architecture §5.4), read without a scene: the quick tier's damping check. The
## damping guard itself (`test_ship_physics`: these settings, the ship's body and a measured coast in Jolt) runs in the
## standard tier; M6-T18 turned `test_smoke` into this file.


func test_newtonian_project_settings() -> void:
	# Any non-zero default silently bleeds momentum.
	assert_eq(ProjectSettings.get_setting("physics/3d/physics_engine"), "Jolt Physics")
	assert_eq(float(ProjectSettings.get_setting("physics/3d/default_gravity")), 0.0)
	assert_eq(float(ProjectSettings.get_setting("physics/3d/default_linear_damp")), 0.0)
	assert_eq(float(ProjectSettings.get_setting("physics/3d/default_angular_damp")), 0.0)


func test_the_window_icon_loads() -> void:
	# The engine shows its own icon, without an error, when the setting is empty or left out of an export.
	var image: Image = Image.new()
	assert_eq(image.load_png_from_buffer(FileAccess.get_file_as_bytes(String(ProjectSettings.get_setting("application/config/icon")))), OK)
	assert_eq(image.get_size(), Vector2i(256, 256))
	assert_true(FileAccess.file_exists(String(ProjectSettings.get_setting("application/config/windows_native_icon"))))
