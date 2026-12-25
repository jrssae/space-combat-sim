extends GutTest
## The setting for the capital ships' own shadows, and the console's switches of the key star's shadow map.

const KEY: StringName = CapitalShadows.SETTING


func after_each() -> void:
	Settings.reset(KEY)


func test_near_ones_cast_by_default_and_the_video_page_can_switch_it() -> void:
	var schema := SettingsSchema.new()
	assert_eq(StringName(schema.get_default(KEY)), CapitalShadows.NEAR)
	assert_true(schema.is_menu(KEY), "the settings page lists it")
	assert_eq(schema.category_of(KEY), &"graphics")
	assert_eq(schema.get_entry(KEY)["choices"], [CapitalShadows.OFF, CapitalShadows.NEAR, CapitalShadows.ALL, CapitalShadows.FAR_MESH, CapitalShadows.CRAFT])


func test_the_console_sets_it() -> void:
	assert_true(_runs("set settings.capital_shadows all"))
	assert_eq(CapitalShadows.mode(), CapitalShadows.ALL)
	assert_false(_runs("set settings.capital_shadows some"))


func test_the_shadow_map_can_be_made_smaller_for_a_trial() -> void:
	var rig := LightRig.new()
	var sent: Array[int] = []
	rig.atlas_sizer = func(px: int, _is_16_bits: bool) -> void: sent.append(px)
	var star := DirectionalLight3D.new()
	star.name = "KeyStar"
	rig.add_child(star)
	add_child_autofree(rig)
	assert_eq(DebugConsole.registry.read("lights.shadow_reach_m")["value"], LightRig.STAR_SHADOW_M)
	assert_eq(DebugConsole.registry.read("lights.shadow_atlas_px")["value"], LightRig.STAR_SHADOW_ATLAS_PX)
	assert_true(_runs("set lights.shadow_reach_m 10000"))
	assert_true(_runs("set lights.shadow_atlas_px 4096"))
	assert_eq(star.directional_shadow_max_distance, 10000.0)
	assert_eq(DebugConsole.registry.read("lights.shadow_atlas_px")["value"], 4096)
	assert_true(_runs("set lights.shadow_atlas_px %d" % LightRig.STAR_SHADOW_ATLAS_PX))
	assert_eq(sent, [LightRig.STAR_SHADOW_ATLAS_PX, 4096, LightRig.STAR_SHADOW_ATLAS_PX], "the renderer hears of the first size too")


func test_a_caster_keeps_its_other_layers() -> void:
	var node := MeshInstance3D.new()
	node.layers = 1
	LightRig.set_caster(node, true)
	assert_eq(node.layers, 1 | LightRig.SHADOW_CASTER_LAYER)
	assert_eq(node.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	LightRig.set_caster(node, false)
	assert_eq(node.layers, 1)
	assert_eq(node.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	node.free()


func _runs(line: String) -> bool:
	return DebugConsole.registry.execute_all(line).all(func(result: ConsoleResult) -> bool: return result.ok)
