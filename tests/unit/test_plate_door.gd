extends GutTest
## A bay door of plates (the White Star's): each plate goes its own way, and on the hull the door is the hull's own skin while it is
## shut, its plates and the light round the mouth while it is not, whoever moves it.

const STAR: StringName = &"isa_whitestar"
const DOOR: Dictionary = {
	"plates": [
		{"file": "a.glb", "plate": "a", "joint": [1.0, 0.0, 0.0], "way": [[0.0, [0, 0, 0], 0.0], [0.5, [0, 0, 2], 0.0], [1.0, [0, 4, 2], 90.0]]},
		{"file": "b.glb", "plate": "b", "joint": [0.0, 1.0, 0.0], "way": [[0.0, [0, 0, 0], 0.0], [0.25, [0, 0, 0], 0.0], [1.0, [0, 3, 0], -90.0]]},
	],
}


func _star() -> CapitalShip:
	var cap: CapitalShip = CapitalShip.create(STAR, &"isa", "White Star", Vector3.ZERO)
	assert_not_null(cap, "isa_whitestar is generated (scripts/gen_assets.sh)")
	add_child_autofree(cap)
	return cap


func _skin_of(piece: RenderPiece) -> Array[int]:
	var out: Array[int] = []
	var mesh: Mesh = piece._mesh_node.mesh
	for i: int in mesh.get_surface_count():
		if mesh.surface_get_material(i).resource_name.begins_with(RenderPiece.DOOR_SURFACE):
			out.append(i)
	return out


func _skin_drawn(cap: CapitalShip) -> bool:
	var drawn: Array[bool] = []
	for i: int in _skin_of(cap.hull_piece):
		drawn.append(cap.hull_piece._mesh_node.get_active_material(i) != RenderPiece.nothing_material())
	assert_eq(drawn.count(drawn[0]), drawn.size(), "all of the skin, or none")
	return drawn[0]


func test_a_plate_goes_its_way_from_shut_to_open() -> void:
	var plates: Array[BayPlate] = BayPlate.all_of(DOOR)
	assert_eq([plates.size(), plates[0].file, plates[1].joint], [2, "a.glb", Vector3.UP])
	for plate: BayPlate in plates:
		assert_true(plate.pose(0.0).is_equal_approx(Transform3D.IDENTITY), "shut, it lies where its mesh does")
	assert_true(plates[0].pose(0.25).origin.is_equal_approx(Vector3(0, 0, 1)), "half of its first step")
	assert_true((plates[0].pose(1.0) * Vector3(1, 0, 0)).is_equal_approx(Vector3(1, 4, 2)), "its joint only moves")
	assert_true((plates[0].pose(1.0) * Vector3(1, 0, 1)).is_equal_approx(Vector3(1, 3, 2)), "and what is aft of it tips down")
	assert_true(plates[1].pose(0.25).is_equal_approx(Transform3D.IDENTITY), "a step with no move")
	assert_true((plates[1].pose(1.0) * Vector3(0, 1, 1)).is_equal_approx(Vector3(0, 5, 0)), "a tip the other way lifts it")
	assert_true(plates[1].pose(1.5).is_equal_approx(plates[1].pose(1.0)), "and no further than open")


func test_a_door_that_rolls_up_has_no_plates() -> void:
	assert_eq(BayPlate.all_of({"slats": 8}).size(), 0)
	var door: BayDoorNode = autofree(BayDoorNode.create({"name": "bay_door", "size_m": [4, 4, 0.2], "slats": 8}))
	assert_is(door, ShutterDoorNode)


func test_shut_the_door_is_the_hulls_skin_and_nothing_else_is_drawn() -> void:
	var cap: CapitalShip = _star()
	var door := cap.bay_doors["bay"] as PlateDoorNode
	assert_not_null(door, "the White Star's door is one of plates")
	assert_eq(door.plates.map(func(p: BayPlate) -> String: return p.file.get_basename().get_slice("_chunk_", 1)), ["skin", "lip", "wall"])
	assert_eq(_skin_of(cap.hull_piece).size(), 2, "its skin and the bare metal in it")
	assert_true(_skin_drawn(cap), "shut on arrival")
	assert_false(door.opened.visible, "no plate, no light round the mouth")
	assert_eq(door.emitter.energy if door.emitter != null else 0.0, 0.0, "and no light from the hall")


func test_the_imported_hull_keeps_the_points_of_the_cut() -> void:
	# Packed, each surface's points move by up to 4 mm on their own, and light shows through the cut.
	var mesh: Mesh = _star().hull_piece._mesh_node.mesh
	for i: int in mesh.get_surface_count():
		assert_eq((mesh as ArrayMesh).surface_get_format(i) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES, 0, mesh.surface_get_material(i).resource_name)


func test_the_plates_take_the_skins_place_the_moment_it_moves_and_give_it_back() -> void:
	var cap: CapitalShip = _star()
	var door := cap.bay_doors["bay"] as PlateDoorNode
	cap.set_bay_door("bay", true)
	door._physics_process(1.0 / 60.0)
	door.set_physics_process(false)
	door._draw()
	assert_gt(door.amount, 0.0)
	assert_eq([_skin_drawn(cap), door.opened.visible], [false, true], "never both, never neither")
	assert_not_null(door.rim, "the light round the mouth")
	assert_true(door.rim.is_visible_in_tree(), "is seen while the door stands open")
	door.hold(1.0)
	for i: int in door.plates.size():
		assert_true(door.plate_nodes[i].transform.is_equal_approx(door.plates[i].pose(1.0)), door.plates[i].file)
	door.snap(false)
	assert_eq([_skin_drawn(cap), door.opened.visible], [true, false], "shut again")


func test_a_plate_lies_in_the_hulls_frame_with_the_hulls_paint() -> void:
	var cap: CapitalShip = _star()
	var door := cap.bay_doors["bay"] as PlateDoorNode
	door.hold(0.5)
	assert_true((cap.hull_piece.global_transform.affine_inverse() * door.opened.global_transform).is_equal_approx(Transform3D.IDENTITY))
	var skin: Mesh = cap.hull_piece._mesh_node.mesh
	var hull_skin: Material = skin.surface_get_material(_skin_of(cap.hull_piece)[0])
	var box := AABB()
	for node: MeshInstance3D in door.plate_nodes:
		assert_not_null(node.mesh, node.name)
		assert_eq(node.mesh.surface_get_material(0).get_class(), hull_skin.get_class(), "the hull's kind of skin")
		box = node.mesh.get_aabb() if box.size == Vector3.ZERO else box.merge(node.mesh.get_aabb())
	assert_between(box.size.x, 9.0, 12.0, "together as wide as the mouth")
	if hull_skin is ShaderMaterial:
		var plate_skin := door.plate_nodes[0].mesh.surface_get_material(0) as ShaderMaterial
		assert_eq(plate_skin.shader, (hull_skin as ShaderMaterial).shader)
		for key: StringName in [&"iri_strength", &"pattern_cells", &"pattern_scale_m", &"pattern_edge"]:
			assert_eq(plate_skin.get_shader_parameter(key), (hull_skin as ShaderMaterial).get_shader_parameter(key), key)


func test_from_afar_the_far_mesh_shows_the_door_shut_and_the_plates_go_with_the_near_hull() -> void:
	var cap: CapitalShip = _star()
	var door := cap.bay_doors["bay"] as PlateDoorNode
	door.hold(1.0)
	var far: MeshInstance3D = cap.hull_piece.far_node
	assert_not_null(far)
	for i: int in far.mesh.get_surface_count():
		assert_ne(far.get_active_material(i), RenderPiece.nothing_material(), "the far hull is whole")
	assert_gt(far.visibility_range_begin, 1000.0, "where the open mouth is a few pixels wide")
	assert_eq(door.get_node(door.visibility_parent), far, "the plates are drawn only while the far hull is not")


func test_a_wreck_keeps_its_door_as_it_was() -> void:
	var cap: CapitalShip = _star()
	var door := cap.bay_doors["bay"] as PlateDoorNode
	door.hold(1.0)
	door.set_power(0.0)
	door.set_open(false)
	assert_eq([door.amount, _skin_drawn(cap), door.opened.visible], [1.0, false, true])


func test_the_plates_maps_are_whole_from_the_first_frame() -> void:
	var cap: CapitalShip = _star()
	var door := cap.bay_doors["bay"] as PlateDoorNode
	var maps: int = 0
	for mesh: MeshInstance3D in door.find_children("*", "MeshInstance3D", true, false):
		for i: int in mesh.mesh.get_surface_count():
			var material := mesh.get_active_material(i) as ShaderMaterial
			for uniform: Dictionary in material.shader.get_shader_uniform_list() if material != null else []:
				var value: Variant = material.get_shader_parameter(uniform["name"])
				if value is Texture2D and (value as Texture2D).resource_path.contains("_door_"):
					maps += 1
					assert_false((value as Texture2D).is_class("StreamedTexture2D"), "%s would show blurred plates" % (value as Texture2D).resource_path)
	assert_gt(maps, 0, "the plates wear maps of their own")
