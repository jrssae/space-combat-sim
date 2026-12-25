extends GutTest
## FarMeshRange (M10-T89): where a capital piece's far mesh takes over. The far mesh fades in over the margin either side of its
## swap distance while the full hull, its visibility dependent, still draws; past the band only the far mesh draws. The fade is
## a function of distance alone, so a ship sitting on the boundary never flaps.

const LOD: Dictionary = {"file": "x_far.glb", "triangles": 3000, "from_m": 13500.0, "margin_m": 1350.0}


const NEAR: Dictionary = {"file": "x_mid.glb", "triangles": 24000, "from_m": 7000.0, "margin_m": 700.0}


func after_each() -> void:
	FarMeshRange.mode = FarMeshRange.Mode.AUTO
	FarMeshRange.level = FarMeshRange.LAST_LEVEL


func test_the_last_level_is_the_far_mesh() -> void:
	assert_eq(FarMeshRange.levels_of({"lods": [NEAR, LOD]}), [NEAR, LOD] as Array[Dictionary])
	assert_eq(FarMeshRange.lod_of({"lods": [NEAR, LOD]}), LOD)
	assert_eq(FarMeshRange.levels_of({"lods": [{"file": ""}, LOD]}), [LOD] as Array[Dictionary], "one never made is left out")
	assert_eq(FarMeshRange.levels_of({}), [] as Array[Dictionary])


func test_levels_leave_no_gap_and_no_overlap_at_any_scale() -> void:
	var auto := FarMeshRange.Mode.AUTO
	for scale: float in [1.0, 1.35, 13.45]:
		for km: int in range(1, 20):
			var d: float = km * 1000.0 * scale
			var near: FarMeshRange.Shown = FarMeshRange.shown(d, NEAR, auto, scale)
			var far: FarMeshRange.Shown = FarMeshRange.shown(d, LOD, auto, scale)
			assert_true(far == FarMeshRange.Shown.FULL or near == FarMeshRange.Shown.FAR, "%.0f m: the far mesh only comes in over a whole near level" % d)


func test_one_level_alone_hides_those_before_it_and_leaves_out_those_after() -> void:
	var full := FarMeshRange.Mode.FULL
	var far := FarMeshRange.Mode.FAR
	FarMeshRange.mode = far
	assert_eq([FarMeshRange.mode_of(0, 2), FarMeshRange.mode_of(1, 2)], [far, far], "the last")
	FarMeshRange.level = FarMeshRange.level_named("1")
	assert_eq([FarMeshRange.mode_of(0, 2), FarMeshRange.mode_of(1, 2), FarMeshRange.mode_of(0, 1)], [far, full, far])
	FarMeshRange.level = FarMeshRange.level_named("2")
	assert_eq([FarMeshRange.mode_of(0, 2), FarMeshRange.mode_of(1, 2), FarMeshRange.mode_of(0, 1)], [far, far, far], "a hull of one level draws that")
	FarMeshRange.mode = FarMeshRange.Mode.AUTO
	assert_eq(FarMeshRange.mode_of(1, 2), FarMeshRange.Mode.AUTO)
	assert_eq([FarMeshRange.level_named("near"), FarMeshRange.level_named("0"), FarMeshRange.level_named("-3")], [-1, -1, -1])


func test_the_far_level_is_the_last_lods_entry_with_a_file_and_a_distance() -> void:
	assert_eq(FarMeshRange.lod_of({"lods": [LOD]}), LOD)
	assert_true(FarMeshRange.lod_of({"lods": []}).is_empty(), "a hull built before T89")
	assert_true(FarMeshRange.lod_of({}).is_empty())
	assert_true(FarMeshRange.lod_of({"lods": [{"file": "", "from_m": 10.0}]}).is_empty())
	assert_true(FarMeshRange.lod_of({"lods": [{"file": "a.glb", "from_m": 0.0}]}).is_empty())


func test_swap_distances_by_mode() -> void:
	var auto := FarMeshRange.Mode.AUTO
	assert_eq(FarMeshRange.shown(5000.0, LOD, auto), FarMeshRange.Shown.FULL)
	assert_eq(FarMeshRange.shown(12149.0, LOD, auto), FarMeshRange.Shown.FULL, "just before the band")
	assert_eq(FarMeshRange.shown(12151.0, LOD, auto), FarMeshRange.Shown.BOTH, "the band starts a margin before the swap")
	assert_eq(FarMeshRange.shown(14849.0, LOD, auto), FarMeshRange.Shown.BOTH)
	assert_eq(FarMeshRange.shown(14851.0, LOD, auto), FarMeshRange.Shown.FAR, "and ends a margin after it")
	assert_eq(FarMeshRange.shown(40000.0, LOD, FarMeshRange.Mode.FULL), FarMeshRange.Shown.FULL, "full: never the far mesh")
	assert_eq(FarMeshRange.shown(10.0, LOD, FarMeshRange.Mode.FAR), FarMeshRange.Shown.FAR, "far: always")
	assert_eq(FarMeshRange.shown(40000.0, {}, auto), FarMeshRange.Shown.FULL, "a piece without one")


func test_the_cross_fade_has_no_gap_and_cannot_flap() -> void:
	# Hysteresis by construction: the far mesh's opacity is a smooth function of distance, and the full hull draws whenever it is
	# not opaque, so moving back and forth over the swap only moves the fade (no frame shows neither, none pops).
	var auto := FarMeshRange.Mode.AUTO
	var last: float = -1.0
	var d: float = 11000.0
	while d < 16000.0:
		var alpha: float = FarMeshRange.far_alpha(d, LOD, auto)
		var shown: FarMeshRange.Shown = FarMeshRange.shown(d, LOD, auto)
		assert_true(alpha >= last - 1e-6, "the far mesh only grows more opaque outward (%.0f m)" % d)
		assert_true(shown != FarMeshRange.Shown.FAR or alpha >= 0.999, "the full hull stops only behind an opaque far mesh")
		last = alpha
		d += 25.0
	assert_almost_eq(FarMeshRange.far_alpha(13500.0, LOD, auto), 0.5, 1e-6, "half way at the swap")
	assert_eq(FarMeshRange.far_alpha(13600.0, LOD, auto), FarMeshRange.far_alpha(13600.0, LOD, auto), "no state: the same answer")


func test_the_margin_stays_inside_the_swap() -> void:
	assert_eq(FarMeshRange.margin_m({"from_m": 1000.0, "margin_m": 900.0}, FarMeshRange.Mode.AUTO), 500.0)
	assert_eq(FarMeshRange.margin_m(LOD, FarMeshRange.Mode.FAR), 0.0)


func test_in_the_tier_a_later_swap_begins_at_the_edge_and_one_under_way_goes_on() -> void:
	var early: Dictionary = FarMeshRange.in_tier(LOD, 11000.0)
	var auto: FarMeshRange.Mode = FarMeshRange.Mode.AUTO
	assert_eq(FarMeshRange.far_alpha(11000.0, early, auto), 0.0, "at the edge it looks as its body does")
	assert_eq(FarMeshRange.shown(11000.0 + FarMeshRange.TIER_FADE_M, early, auto), FarMeshRange.Shown.FAR)
	assert_eq(LOD["from_m"], 13500.0, "the manifest's entry stays as it is")
	assert_eq(FarMeshRange.in_tier(LOD, 12500.0), LOD, "its fade is under way at the edge: the body's own goes on")
	assert_eq(FarMeshRange.in_tier(LOD, 20000.0), LOD, "nor is one moved out that is over by then")
	assert_eq(FarMeshRange.in_tier({}, 11000.0), {})
	assert_eq(FarMeshRange.in_tier(LOD, 500.0), FarMeshRange.in_tier(LOD, FarMeshRange.TIER_SWAP_FROM_M), "a tier set nearer keeps the full hull near")


func test_the_core_takes_the_fade_as_its_two_ends() -> void:
	assert_eq(FarMeshRange.fade_m(LOD, FarMeshRange.Mode.AUTO), Vector2(12150.0, 14850.0))
	assert_eq(FarMeshRange.fade_m(LOD, FarMeshRange.Mode.FAR), Vector2.ZERO, "the far mesh at every range")
	assert_gt(FarMeshRange.fade_m(LOD, FarMeshRange.Mode.FULL).x, 1.0e6, "and at none")


func test_70_degrees_change_nothing_and_a_wider_lens_swaps_no_sooner() -> void:
	for fov: float in [70.0, 75.0, 110.0]:
		assert_eq(FarMeshRange.step_for(FarMeshRange.zoom_of(fov)), 0, "%d degrees" % fov)
	assert_eq(FarMeshRange.scale_of(0), 1.0)
	assert_eq(FarMeshRange.begin_m(LOD, FarMeshRange.Mode.AUTO, 1.0), 13500.0)


func test_the_scale_follows_the_lens_in_steps() -> void:
	var wanted: Dictionary = {16.0: 38, 6.0: 60}
	for fov: float in wanted:
		var zoom: float = FarMeshRange.zoom_of(fov)
		var step: int = FarMeshRange.step_for(zoom)
		assert_eq(step, wanted[fov], "%d degrees" % fov)
		assert_between(FarMeshRange.scale_of(step) / zoom, 1.0, pow(2.0, 1.0 / 16.0), "never sooner than at 70 degrees, a step later at most")
	assert_eq(FarMeshRange.step_for(2.0), 16, "twice the zoom is a step of its own")
	var scale: float = FarMeshRange.scale_of(60)
	assert_gt(FarMeshRange.begin_m(LOD, FarMeshRange.Mode.AUTO, scale) - FarMeshRange.margin_m(LOD, FarMeshRange.Mode.AUTO, scale), 50000.0,
			"6 degrees: past the camera's far plane")
	assert_eq(FarMeshRange.shown(15000.0, LOD, FarMeshRange.Mode.AUTO, scale), FarMeshRange.Shown.FULL)
	assert_eq(FarMeshRange.shown(15000.0, LOD, FarMeshRange.Mode.FAR, scale), FarMeshRange.Shown.FAR, "the console's modes go by no distance")
	assert_almost_eq(FarMeshRange.far_alpha(27000.0, LOD, FarMeshRange.Mode.AUTO, 2.0), 0.5, 1e-6, "half way at the scaled swap")


func test_a_lens_trembling_at_a_steps_edge_moves_nothing() -> void:
	var held: int = FarMeshRange.step_for(2.001)
	assert_eq(held, 17, "just past a step")
	for zoom: float in [1.99, 2.03, 1.97, 2.08, 1.96]:
		assert_eq(FarMeshRange.step_for(zoom, held), held, "%.2f times" % zoom)
	assert_eq(FarMeshRange.step_for(2.1, held), 18, "a longer lens moves it at once")
	assert_eq(FarMeshRange.step_for(1.95, held), 16, "a clearly shorter one lets it go")
	assert_eq(FarMeshRange.step_for(1.0, 60), 0, "a cut back to 70 degrees goes all the way")
	assert_eq(FarMeshRange.step_for(1.0, 1), 0, "and from the first step too")


func test_a_swap_brought_in_to_the_tier_scales_from_there() -> void:
	var early: Dictionary = FarMeshRange.in_tier(LOD, 11000.0)
	var scale: float = FarMeshRange.scale_of(FarMeshRange.step_for(FarMeshRange.zoom_of(6.0)))
	assert_eq(FarMeshRange.shown(50000.0, early, FarMeshRange.Mode.AUTO, scale), FarMeshRange.Shown.FULL)


func test_apply_sets_the_node_range() -> void:
	var node: MeshInstance3D = autofree(MeshInstance3D.new())
	FarMeshRange.apply(node, LOD, FarMeshRange.Mode.AUTO)
	assert_eq(node.visibility_range_begin, 13500.0)
	assert_eq(node.visibility_range_begin_margin, 1350.0)
	assert_eq(node.visibility_range_end, 0.0, "drawn however far: beyond the camera the far plane takes it")
	assert_eq(node.visibility_range_fade_mode, GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF)
	assert_true(node.visible)
	FarMeshRange.apply(node, LOD, FarMeshRange.Mode.AUTO, 2.0)
	assert_eq(node.visibility_range_begin, 27000.0)
	assert_eq(node.visibility_range_begin_margin, 2700.0, "the fade grows with the distance")
	FarMeshRange.apply(node, LOD, FarMeshRange.Mode.FULL)
	assert_false(node.visible, "hidden: out of the dependency tree, so the full hull draws at every range")
	FarMeshRange.apply(node, LOD, FarMeshRange.Mode.FAR)
	assert_true(node.visible)
	assert_almost_eq(node.visibility_range_begin, FarMeshRange.ALWAYS_M, 1e-6)
	assert_eq(node.visibility_range_fade_mode, GeometryInstance3D.VISIBILITY_RANGE_FADE_DISABLED)


func test_mode_names() -> void:
	assert_eq(FarMeshRange.mode_named("auto"), FarMeshRange.Mode.AUTO)
	assert_eq(FarMeshRange.mode_named("FULL"), FarMeshRange.Mode.FULL)
	assert_eq(FarMeshRange.mode_named("far"), FarMeshRange.Mode.FAR)
	assert_eq(FarMeshRange.mode_named("near"), -1)
	assert_eq(FarMeshRange.mode_name(FarMeshRange.Mode.FAR), "far")
