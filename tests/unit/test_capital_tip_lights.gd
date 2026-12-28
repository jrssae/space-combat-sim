extends GutTest
## The small lights at a capital's mast and aerial tips: which hardpoints they are, their places and colors, and how they go out.

const HARDPOINTS: Dictionary = {"lights": [
	{"name": "light_keel", "role": "beacon", "position": [0.0, -9.0, 0.0], "colour": [1.0, 0.2, 0.05], "range_m": 600.0},
	{"name": "tip_mast", "role": "tip", "position": [1.0, 20.0, -3.0], "colour": [1.0, 0.1, 0.05], "radius_m": 2.0},
	{"name": "tip_boom", "role": "tip", "position": [0.0, 0.0, -50.0], "colour": [1.0, 0.7, 0.3], "radius_m": 1.2}]}


func test_only_the_tips_are_points_and_a_hull_without_has_none() -> void:
	assert_eq(CapitalTipLights.tips_of(HARDPOINTS).size(), 2, "a beacon is a lamp on the hull")
	assert_null(CapitalTipLights.make({}))
	assert_null(CapitalTipLights.make({"lights": [HARDPOINTS["lights"][0]]}), "no tip, no node")


func test_each_point_stands_at_its_tip_in_one_draw() -> void:
	var tips: CapitalTipLights = autofree(CapitalTipLights.make(HARDPOINTS))
	assert_eq(tips.places.size(), 2)
	assert_eq(tips.multimesh.instance_count, 4, "each with its glow")
	assert_eq(tips.places[0], Vector3(1.0, 20.0, -3.0))
	assert_almost_eq(tips.drawn(1).a, 1.2, 0.001, "the radius the shader reads")
	assert_eq(tips.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	var other: CapitalTipLights = autofree(CapitalTipLights.make(HARDPOINTS))
	assert_same(other.multimesh.mesh, tips.multimesh.mesh, "every ship shares the quad and its material")


func test_a_turning_pieces_lights_hang_on_it_and_the_hulls_leave_them_out() -> void:
	var sections := CapitalSections.new()
	sections.pieces = [{"name": "bow", "piece": CapitalSections.HULL}, {"name": "drum", "piece": "drum"}]
	var points: Dictionary = {"lights": [(HARDPOINTS["lights"][1] as Dictionary).merged({"section": "bow"}), (HARDPOINTS["lights"][2] as Dictionary).merged({"section": "drum"})]}
	var still: CapitalTipLights = autofree(CapitalTipLights.make(points, sections))
	assert_eq(still.places, PackedVector3Array([Vector3(1.0, 20.0, -3.0)]))
	var turning: CapitalTipLights = autofree(CapitalTipLights.make(points, sections, "drum", Vector3(0.0, 5.0, -40.0)))
	assert_eq(turning.places, PackedVector3Array([Vector3(0.0, -5.0, -10.0)]), "from its pivot")
	assert_null(CapitalTipLights.make(points, sections, "boom"), "none on a piece without")


func test_they_dim_and_come_back_without_touching_another_ships() -> void:
	var tips: CapitalTipLights = autofree(CapitalTipLights.make(HARDPOINTS))
	var sister: CapitalTipLights = autofree(CapitalTipLights.make(HARDPOINTS))
	tips.set_level(0.0)
	var dark: Color = tips.drawn(0)
	assert_eq(Vector3(dark.r, dark.g, dark.b), Vector3.ZERO, "the shader draws no dark point")
	assert_almost_eq(dark.a, 2.0, 0.001, "its size kept")
	assert_almost_eq(sister.drawn(0).r, 1.0, 0.001)
	tips.set_level(1.0)
	assert_almost_eq(tips.drawn(0).r, 1.0, 0.001)


func test_a_light_of_the_drive_follows_the_engine_nearest_to_it() -> void:
	var made: Dictionary = {"engines": [{"name": "engine_r", "position": [10.0, 0.0, 50.0]}, {"name": "engine_l", "position": [-10.0, 0.0, 50.0]}],
			"lights": [HARDPOINTS["lights"][1], {"name": "heart_l", "role": "tip", "drive": true, "position": [-10.0, 0.0, 52.0], "colour": [1.0, 0.5, 0.2], "radius_m": 3.0}]}
	var tips: CapitalTipLights = autofree(CapitalTipLights.make(made))
	assert_false((autofree(CapitalTipLights.make(HARDPOINTS)) as CapitalTipLights).has_drive(), "a mast's light is no drive's")
	assert_eq(tips.engines, PackedInt32Array([-1, 1]))
	tips.rest = 0.2
	tips.set_engine_levels(PackedFloat64Array())
	assert_almost_eq(tips.drawn(1).r, 0.2, 0.001, "nobody runs them: it rests")
	tips.set_engine_levels(PackedFloat64Array([0.0, 1.0]))
	assert_almost_eq(tips.drawn(1).r, 1.0, 0.001)
	assert_almost_eq(tips.drawn(0).r, 1.0, 0.001, "the mast's as before")
	tips.set_engine_levels(PackedFloat64Array([1.0, 0.0]))
	assert_eq(tips.drawn(1).r, 0.0, "its engine dead")
	assert_almost_eq(tips.resting_tints()[1].r, 0.2, 0.001)


func test_a_blinking_light_is_told_apart_by_its_radius_and_seen_as_far() -> void:
	var beacon: Dictionary = (HARDPOINTS["lights"][1] as Dictionary).merged({"blink": true})
	var tips: CapitalTipLights = autofree(CapitalTipLights.make({"lights": [HARDPOINTS["lights"][1], beacon]}))
	assert_almost_eq(tips.drawn(0).a, 2.0, 0.001, "a steady one")
	assert_almost_eq(tips.drawn(1).a, -2.0, 0.001, "the shader blinks a point of negative radius")
	assert_lt(tips.point_tints()[3].a, 0.0, "and its glow with it")
	assert_almost_eq(CapitalTipLights.seen_m(tips.drawn(1)), CapitalTipLights.seen_m(tips.drawn(0)), 0.01)
	assert_string_contains(CapitalTipLights.MARKER_SHADER.code, "INSTANCE_CUSTOM.a < 0.0")
