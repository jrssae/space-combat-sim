extends GutTest
## Holding a scene's models away from the renderer during the shader warm-up: every mesh and multimesh, hidden ones too, and the
## nodes themselves are left as they were. What the renderer draws afterwards is checked on a GPU.


func _mesh_node(parent: Node, material: Material = null) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = BoxMesh.new()
	if material != null:
		node.set_surface_override_material(0, material)
	parent.add_child(node)
	return node


func test_it_holds_meshes_and_multimeshes_and_nothing_else() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	_mesh_node(_mesh_node(root)).visible = false
	var many := MultiMeshInstance3D.new()
	many.multimesh = MultiMesh.new()
	root.add_child(many)
	root.add_child(MeshInstance3D.new())  # no mesh yet: nothing to hold
	root.add_child(OmniLight3D.new())
	var hold := WarmupHold.new()
	hold.take(root)
	assert_eq(hold.count(), 3)
	hold.release()
	assert_eq(hold.count(), 0)


func test_the_nodes_keep_what_they_had() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var paint := StandardMaterial3D.new()
	var node: MeshInstance3D = _mesh_node(root, paint)
	var mesh: Mesh = node.mesh
	var hold := WarmupHold.new()
	hold.take(root)
	assert_eq(node.get_base(), mesh.get_rid(), "only the renderer let go of it")
	hold.release()
	assert_same(node.mesh, mesh)
	assert_same(node.get_surface_override_material(0), paint)


func test_a_node_freed_meanwhile_is_skipped() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var node: MeshInstance3D = _mesh_node(root)
	_mesh_node(root)
	var hold := WarmupHold.new()
	hold.take(root)
	node.free()
	hold.release()
	assert_eq(hold.count(), 0)


func test_it_finds_a_visibility_parent_as_godot_does() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var far: MeshInstance3D = _mesh_node(root)
	var piece := Node3D.new()
	root.add_child(piece)
	var hull: MeshInstance3D = _mesh_node(piece)
	var mark: MeshInstance3D = _mesh_node(hull)
	assert_false(WarmupHold.visibility_parent_of(hull).is_valid(), "none set")
	piece.visibility_parent = piece.get_path_to(far)
	assert_eq(WarmupHold.visibility_parent_of(hull), far.get_instance(), "from its 3D parent")
	assert_eq(WarmupHold.visibility_parent_of(mark), far.get_instance(), "and on down")
	var near: MeshInstance3D = _mesh_node(root)
	hull.visibility_parent = hull.get_path_to(near)
	assert_eq(WarmupHold.visibility_parent_of(hull), near.get_instance(), "its own comes first")
	assert_eq(WarmupHold.visibility_parent_of(mark), near.get_instance(), "and its children take that")
	var plain := Node.new()
	piece.add_child(plain)
	var below: MeshInstance3D = _mesh_node(plain)
	assert_false(WarmupHold.visibility_parent_of(below).is_valid(), "a node that is not 3D passes nothing on")


# A held far mesh's dependents (the hull, what hangs off it) are let go before it gets its mesh back and tied back after: else the
# engine logs "dep_instance->array_index == -1" once for each, which fails this test as an unexpected error.
func test_a_far_mesh_and_its_dependents_come_back_without_engine_errors() -> void:
	var root := Node3D.new()
	add_child_autofree(root)
	var far: MeshInstance3D = _mesh_node(root)
	var hull: MeshInstance3D = _mesh_node(root)
	_mesh_node(hull)
	var light := OmniLight3D.new()
	hull.add_child(light)
	light.visible = false  # hidden: never in the renderer's lists
	hull.visibility_parent = hull.get_path_to(far)
	var hold := WarmupHold.new()
	hold.take(root)
	hold.release()
	assert_eq(hold.count(), 0)
	assert_eq(far.get_base(), far.mesh.get_rid())
	assert_eq(WarmupHold.visibility_parent_of(light), far.get_instance(), "the node keeps its visibility parent")
