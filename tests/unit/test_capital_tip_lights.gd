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
