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
