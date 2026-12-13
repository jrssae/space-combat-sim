extends GutTest
## Screen-space contact shadows (Godot 4.8): a video setting, off by default. The renderer's project switch follows it for the
## whole run; the light rig sets the key star's own flag.

const SwitchesScript := preload("res://src/rendering/renderer_switches.gd")
const PROJECT_SWITCH: String = SwitchesScript.CONTACT_SHADOWS_PROJECT_SETTING


func after_each() -> void:
	Settings.reset(&"contact_shadows")


func test_the_setting_is_a_video_switch_off_by_default() -> void:
	var schema := SettingsSchema.new()
	assert_eq(schema.get_default(&"contact_shadows"), false)
	assert_true(schema.is_menu(&"contact_shadows"), "the settings page lists it")
	assert_eq(schema.category_of(&"contact_shadows"), &"graphics")


func test_the_engine_defines_the_switch_by_this_name() -> void:
	# Only a setting the engine defines has a default to go back to; `has_setting` is true for any key once it is written.
	assert_eq(typeof(ProjectSettings.property_get_revert(PROJECT_SWITCH)), TYPE_BOOL)


func test_the_switch_follows_the_setting_with_no_rig_up() -> void:
	Settings.set_value(&"contact_shadows", true)
	assert_true(bool(ProjectSettings.get_setting(PROJECT_SWITCH)))
	Settings.set_value(&"contact_shadows", false)
	assert_false(bool(ProjectSettings.get_setting(PROJECT_SWITCH)))


func test_the_switch_is_applied_at_start_up() -> void:
	Settings.set_value(&"contact_shadows", true)
	ProjectSettings.set_setting(PROJECT_SWITCH, false)
	add_child_autofree(SwitchesScript.new())
	assert_true(bool(ProjectSettings.get_setting(PROJECT_SWITCH)))


func test_the_star_follows_the_setting_live() -> void:
	var rig: LightRig = _rig()
	assert_false(rig.key_star.shadow_contact_shadows_allow)
	assert_eq(DebugConsole.registry.read("lights.contact_shadows").get("value"), "switch=false star=false")
	Settings.set_value(&"contact_shadows", true)
	assert_true(rig.key_star.shadow_contact_shadows_allow)
	assert_eq(DebugConsole.registry.read("lights.contact_shadows").get("value"), "switch=true star=true")
	Settings.set_value(&"contact_shadows", false)
	assert_false(rig.key_star.shadow_contact_shadows_allow)


func test_a_rig_built_with_the_setting_on_has_them() -> void:
	Settings.set_value(&"contact_shadows", true)
	assert_true(_rig().key_star.shadow_contact_shadows_allow)


func test_a_rig_put_back_in_the_tree_follows_the_setting_again() -> void:
	var rig: LightRig = _rig()
	remove_child(rig)
	Settings.set_value(&"contact_shadows", true)
	add_child(rig)
	assert_true(rig.key_star.shadow_contact_shadows_allow, "what changed while it was out")
	Settings.set_value(&"contact_shadows", false)
	assert_false(rig.key_star.shadow_contact_shadows_allow, "and what changes after")


func _rig() -> LightRig:
	var rig := LightRig.new()
	var star := DirectionalLight3D.new()
	star.name = "KeyStar"
	rig.add_child(star)
	add_child_autofree(rig)
	return rig
