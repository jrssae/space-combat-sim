extends GutTest
## The dim glow in a hall's corners: the patches' pure rules and the node that shows them.

# A hall 40 m wide and 20 m high with slanted roof corners, 60 m deep; the glow in the deck's two edges and the roof's corners.
const GLOW: Dictionary = {"name": "bay_a_glow", "role": "corner_glow", "position": [1.0, 2.0, 3.0], "colour": [1.0, 0.1, 0.05],
		"radius_m": 8.0, "level": 0.25, "half_depth_m": 30.0,
		"outline": [[-20.0, -10.0], [20.0, -10.0], [20.0, 6.0], [16.0, 10.0], [-16.0, 10.0], [-20.0, 6.0]],
		"corners": [[-20.0, -10.0], [20.0, -10.0], [18.0, 8.0], [-18.0, 8.0]]}


func test_the_glow_comes_from_the_bays_name() -> void:
	var hardpoints: Dictionary = {"lights": [{"name": "bay_a_light", "role": "bay"}, GLOW]}
	assert_eq(BayGlow.of(hardpoints, "bay_a"), GLOW)
	assert_eq(BayGlow.of(hardpoints, "bay_b"), {}, "another bay has none")
	assert_eq(BayGlow.of({}, "bay_a"), {})


func test_a_patch_is_full_in_its_corner_and_gone_at_its_reach() -> void:
	assert_almost_eq(BayGlow.falloff(0.0, 8.0), 1.0, 1e-6)
	assert_almost_eq(BayGlow.falloff(8.0, 8.0), 0.0, 1e-6)
	assert_almost_eq(BayGlow.falloff(20.0, 8.0), 0.0, 1e-6, "nothing past it")
	assert_lt(BayGlow.falloff(4.0, 8.0), 0.5, "it falls off fast, then gently: no hard edge")


func test_the_patches_lie_on_the_walls_round_each_corner_at_both_ends() -> void:
	var built: Dictionary = BayGlow.patches(GLOW)
	var vertices: PackedVector3Array = built["vertices"]
	var levels: PackedFloat32Array = built["levels"]
	assert_gt(vertices.size(), 0)
	assert_eq(vertices.size() % 3, 0, "whole triangles")
	assert_eq(levels.size(), vertices.size())
	var outline := PackedVector2Array()
	for p: Array in GLOW["outline"]:
		outline.append(Vector2(float(p[0]), float(p[1])))
	var corners: Array[Vector2] = []
	for p: Array in GLOW["corners"]:
		corners.append(Vector2(float(p[0]), float(p[1])))
	var ends: Dictionary = {}
	var brightest: float = 0.0
	var off_walls: int = 0
	var far: int = 0
	var bright_far: int = 0
	for i: int in vertices.size():
		var v: Vector3 = vertices[i]
		var flat := Vector2(v.x, v.y)
		var end_z: float = 30.0 if v.z > 0.0 else -30.0
		ends[end_z] = true
		var gap: float = INF  # to the nearest wall, or to the end wall
		for k: int in outline.size():
			gap = minf(gap, Geometry2D.get_closest_point_to_segment(flat, outline[k], outline[(k + 1) % outline.size()]).distance_to(flat))
		gap = minf(gap, absf(absf(v.z) - 30.0))
		off_walls += 1 if gap > BayGlow.INSET_M + 1e-3 else 0
		var reach: float = INF
		for corner: Vector2 in corners:
			reach = minf(reach, Vector3(corner.x, corner.y, end_z).distance_to(v))
		far += 1 if reach > 8.0 * 1.45 else 0  # along the wall and into the hall at once: the patch's far corner
		bright_far += 1 if reach > 8.0 + 0.1 and levels[i] > 0.01 else 0
		brightest = maxf(brightest, levels[i])
	assert_eq(off_walls, 0, "every patch lies a hair off a wall, the deck, the roof or the end wall")
	assert_eq(far, 0, "none strays from its corner")
	assert_eq(bright_far, 0, "and each is dark by its reach")
	assert_almost_eq(brightest, 1.0, 1e-4, "full in the corner")
	assert_eq(ends.size(), 2, "at the mouth's end and at the end wall")


func test_no_patch_lies_on_the_open_mouth() -> void:
	var vertices: PackedVector3Array = BayGlow.patches(GLOW)["vertices"]
	var at_mouth: int = 0
	var at_end_wall: int = 0
	for t: int in range(0, vertices.size(), 3):
		var flat: bool = is_equal_approx(vertices[t].z, vertices[t + 1].z) and is_equal_approx(vertices[t].z, vertices[t + 2].z)
		at_mouth += 1 if flat and vertices[t].z < -29.0 else 0
		at_end_wall += 1 if flat and vertices[t].z > 29.0 else 0
	assert_eq(at_mouth, 0, "the mouth is open: nothing to glow on")
	assert_gt(at_end_wall, 0, "the end wall has its patches")


func test_a_glow_with_no_outline_builds_nothing() -> void:
	assert_eq((BayGlow.patches({"radius_m": 8.0})["vertices"] as PackedVector3Array).size(), 0)
	assert_null(BayGlowNode.create({"name": "bay_a_glow", "radius_m": 8.0}))


func test_the_node_is_unlit_added_colour_shown_as_far_as_the_door_is_open() -> void:
	var node: BayGlowNode = BayGlowNode.create(GLOW)
	assert_not_null(node)
	if node == null:
		return
	autofree(node)
	assert_eq(node.bay, "bay_a")
	assert_eq(node.position, Vector3(1.0, 2.0, 3.0), "at the hall's middle, in the hull's frame")
	assert_false(node.visible, "hidden with the door shut")
	var material := node.material_override as StandardMaterial3D
	assert_eq(material.shading_mode, BaseMaterial3D.SHADING_MODE_UNSHADED, "no light makes it: none of the rig's slots is taken")
	assert_eq(material.blend_mode, BaseMaterial3D.BLEND_MODE_ADD, "added to the wall behind it: no patch to see where it is dark")
	node.set_level(1.0)
	assert_true(node.visible)
	assert_almost_eq(node.shown_colour().r, 0.25, 1e-5, "its red at its strength")
	assert_lt(node.shown_colour().g, 0.05, "red")
	node.set_level(0.5)
	assert_almost_eq(node.shown_colour().r, 0.125, 1e-5, "half way with the door half open")


func test_a_door_shows_its_halls_glow_as_it_opens() -> void:
	var door: Dictionary = {"name": "bay_a_door", "position": [0.0, 0.0, -30.0], "forward": [0.0, 0.0, -1.0], "up": [0.0, 1.0, 0.0],
			"size_m": [40.0, 20.0, 0.2], "slats": 20}
	var node: BayDoorNode = BayDoorNode.create(door, {}, false, GLOW)
	autofree(node)
	assert_not_null(node.glow)
	if node.glow == null:
		return
	autofree(node.glow)
	assert_false(node.glow.visible, "shut: dark")
	node.hold(0.5)
	assert_almost_eq(node.glow.level, 0.5, 1e-6)
	node.snap(true)
	assert_almost_eq(node.glow.level, 1.0, 1e-6, "open: the corners glow")
	node.set_power(0.0)
	assert_false(node.glow.visible, "a hulk's glow is out with its lamps")
	var plain: BayDoorNode = BayDoorNode.create(door)
	autofree(plain)
	assert_null(plain.glow, "a bay with no glow has none")
