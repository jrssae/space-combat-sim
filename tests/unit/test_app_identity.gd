extends GutTest
## The display name (M9-T30, Q14): the title every OS shows, while the settings folder keeps its old name.


func test_apply_sets_the_window_title() -> void:
	var window := Window.new()
	add_child_autofree(window)
	AppIdentity.apply(window)
	assert_eq(window.title, "B5 Space Combat Sim")


func test_the_project_name_stays_so_user_data_does_not_move() -> void:
	# `user://` is `.../app_userdata/<config/name>/`: renaming it would lose every player's settings and career.
	assert_eq(ProjectSettings.get_setting("application/config/name"), "space-combat-sim")
