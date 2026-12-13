extends GutTest
## Screen-space contact shadows (Godot 4.8): a video setting, off by default, that turns the renderer's switch and the key
## star's own flag on and off together, live.

const PROJECT_SWITCH: String = "rendering/lights_and_shadows/contact_shadow/enabled"


func after_each() -> void:
	Settings.reset(&"contact_shadows")


func test_the_setting_is_a_video_switch_off_by_default() -> void:
	var schema := SettingsSchema.new()
	assert_eq(schema.get_default(&"contact_shadows"), false)
	assert_true(schema.is_menu(&"contact_shadows"), "the settings page lists it")
	assert_eq(schema.category_of(&"contact_shadows"), &"graphics")


func test_off_leaves_the_renderer_and_the_star_without_them() -> void:
	var rig: LightRig = _rig()
	assert_true(ProjectSettings.has_setting(PROJECT_SWITCH), "the engine knows the switch by this name")
	assert_false(bool(ProjectSettings.get_setting(PROJECT_SWITCH)))
	assert_false(rig.key_star.shadow_contact_shadows_allow)


func test_the_setting_applies_live() -> void:
	var rig: LightRig = _rig()
	Settings.set_value(&"contact_shadows", true)
	assert_true(bool(ProjectSettings.get_setting(PROJECT_SWITCH)))
	assert_true(rig.key_star.shadow_contact_shadows_allow)
	Settings.set_value(&"contact_shadows", false)
	assert_false(bool(ProjectSettings.get_setting(PROJECT_SWITCH)))
	assert_false(rig.key_star.shadow_contact_shadows_allow)


func test_a_rig_built_with_the_setting_on_has_them() -> void:
	Settings.set_value(&"contact_shadows", true)
	var rig: LightRig = _rig()
	assert_true(bool(ProjectSettings.get_setting(PROJECT_SWITCH)))
	assert_true(rig.key_star.shadow_contact_shadows_allow)


func _rig() -> LightRig:
	var rig := LightRig.new()
	var star := DirectionalLight3D.new()
	star.name = "KeyStar"
	rig.add_child(star)
	add_child_autofree(rig)
	return rig
