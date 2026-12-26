extends GutTest
## A bay door that is the hull's own living skin (`SkinDoorNode`, the Vorlon heavy cruiser's): shut, the hull is drawn as it is and nothing is
## added to it; opening, the skin itself gives way, on that side of the ship alone.

const CRUISER: StringName = &"vorlon_heavy_cruiser"
const DOOR: Dictionary = {"name": "bay_r_door", "kind": "skin", "position": [173.0, 0.0, 60.0], "forward": [1.0, 0.0, 0.0], "up": [0.0, 1.0, 0.0],
		"size_m": [21.0, 21.0, 0.0], "roll_s": 3.0}


func _cruiser(label: String = "Kosh") -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(CRUISER, &"vorlons", label, Vector3.ZERO)
	assert_not_null(cap, "vorlon_heavy_cruiser is generated (scripts/gen_assets.sh)")
	if cap != null:
		add_child_autofree(cap)
	return cap


# How far the skin is open to starboard and to port, on every mesh the hull is drawn with; they must agree.
func _opened(cap: CapitalShip) -> Vector2:
	var seen: Array[Vector2] = []
	for node: MeshInstance3D in cap.hull_piece.outside_nodes():
		if not cap.hull_piece.is_far_level(node):
			var value: Variant = node.get_instance_shader_parameter(HullSheenMaterial.OPENING_PARAMETER)
			seen.append(value if value is Vector2 else Vector2.ZERO)
	assert_gt(seen.size(), 0)
	assert_eq(seen.count(seen[0]), seen.size(), "every section alike")
	return seen[0]


func test_a_door_of_skin_draws_nothing_of_its_own() -> void:
	var door: BayDoorNode = autofree(BayDoorNode.create(DOOR))
	assert_is(door, SkinDoorNode)
	door.snap(true)
	assert_eq(door.find_children("*", "GeometryInstance3D", true, false).size(), 0)


func test_only_a_hull_that_opens_pays_for_it() -> void:
	var cap: CapitalShip = _cruiser()
	var skins: int = 0
	for mesh: Mesh in cap.hull_piece.hull_meshes():
		for i: int in mesh.get_surface_count():
			var material := mesh.surface_get_material(i) as ShaderMaterial
			if material != null and material.shader == HullSheenMaterial.OPENS:
				skins += 1
				assert_between(float(material.get_shader_parameter(&"opening_radius_m")), 10.0, 11.0, "20 m wide")
	assert_gt(skins, 0, "its skin can open")
	assert_ne(HullSheenMaterial.OPENS, HullSheenMaterial.SHADER, "and the other living hulls keep their own shader")


func test_at_rest_there_is_no_trace_and_each_side_opens_by_itself() -> void:
	var cap: CapitalShip = _cruiser()
	assert_eq(cap.bay_doors.size(), 2, "one each side")
	assert_eq(_opened(cap), Vector2.ZERO, "shut on arrival: the hull as it is")
	(cap.bay_doors["bay_r"] as BayDoorNode).snap(true)
	assert_eq(_opened(cap), Vector2(1.0, 0.0), "to starboard alone")
	(cap.bay_doors["bay_l"] as BayDoorNode).hold(0.5)
	assert_eq(_opened(cap), Vector2(1.0, 0.5))
	(cap.bay_doors["bay_r"] as BayDoorNode).snap(false)
	(cap.bay_doors["bay_l"] as BayDoorNode).snap(false)
	assert_eq(_opened(cap), Vector2.ZERO, "shut again, as it was")


# The engine draws a hull a few hundred meters off with fewer triangles, too few round the opening to part.
func test_an_open_hull_keeps_the_skin_that_parts_at_every_distance() -> void:
	var cap: CapitalShip = _cruiser()
	var door := cap.bay_doors["bay_l"] as BayDoorNode
	for step: Array in [[0.0, 1.0], [0.1, RenderPiece.OPEN_LOD_BIAS], [1.0, RenderPiece.OPEN_LOD_BIAS], [0.0, 1.0]]:
		door.hold(step[0])
		for node: MeshInstance3D in cap.hull_piece.outside_nodes():
			if not cap.hull_piece.is_far_level(node):
				assert_almost_eq(node.lod_bias, float(step[1]), 0.001, "%s with the door at %s" % [node.name, step[0]])


func test_the_opening_lies_where_the_bay_does() -> void:
	var cap: CapitalShip = _cruiser()
	var material: ShaderMaterial = null
	for mesh: Mesh in cap.hull_piece.hull_meshes():
		for i: int in mesh.get_surface_count():
			var skin := mesh.surface_get_material(i) as ShaderMaterial
			if skin != null and skin.shader == HullSheenMaterial.OPENS:
				material = skin
	var at: Vector3 = material.get_shader_parameter(&"opening_at")
	assert_lt((cap.bay_doors["bay_r"] as BayDoorNode).position.distance_to(at), 0.01)
	assert_lt((cap.bay_doors["bay_l"] as BayDoorNode).position.distance_to(at * Vector3(-1.0, 1.0, 1.0)), 0.01)
