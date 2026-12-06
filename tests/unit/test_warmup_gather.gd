extends GutTest
## M9-T22: what the shader warm-up gathers from a built scene. One item per distinct mesh and material set, hidden nodes
## included; a fade or a light layer does not make a new item, the shadow caster layer does; multimeshes and particle systems
## carry their stand-in; every material the node draws with, its mesh's own and the next passes, is listed for settling.


func _mesh(material: Material = null) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = PackedVector3Array([Vector3.ZERO, Vector3.RIGHT, Vector3.UP])
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	if material != null:
		mesh.surface_set_material(0, material)
	return mesh


func _instance(mesh: Mesh, parent: Node) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	parent.add_child(node)
	return node


func test_one_item_per_distinct_mesh_and_material_hidden_ones_included() -> void:
	var root: Node3D = autofree(Node3D.new())
	var mesh: ArrayMesh = _mesh()
	var red := StandardMaterial3D.new()
	_instance(mesh, root)
	_instance(mesh, root).visible = false  # a pooled ship: hidden until spawned, the same draw
	_instance(mesh, root).material_override = red
	_instance(_mesh(), root)
	var items: Array[Dictionary] = WarmupGather.gather(root, null)
	assert_eq(items.size(), 3, "the plain mesh once, the mesh in red, the other mesh")


func test_a_fade_and_the_light_layers_do_not_split_an_item_the_shadow_caster_layer_does() -> void:
	var root: Node3D = autofree(Node3D.new())
	var mesh: ArrayMesh = _mesh()
	_instance(mesh, root)
	_instance(mesh, root).transparency = 0.7
	_instance(mesh, root).layers = 1 | LightRig.INTERIOR_LAYER
	_instance(mesh, root).layers = 1 | LightRig.SHADOW_CASTER_LAYER
	var items: Array[Dictionary] = WarmupGather.gather(root, null)
	assert_eq(items.size(), 2)
	var casters: Array = items.filter(func(item: Dictionary) -> bool: return item["caster"])
	assert_eq(casters.size(), 1)


func test_a_node_with_nothing_to_draw_is_left_out() -> void:
	var root: Node3D = autofree(Node3D.new())
	root.add_child(MeshInstance3D.new())
	assert_eq(WarmupGather.gather(root, null).size(), 0)


func test_the_materials_include_the_mesh_own_and_next_passes_once() -> void:
	var root: Node3D = autofree(Node3D.new())
	var outline := StandardMaterial3D.new()
	var own := StandardMaterial3D.new()
	own.next_pass = outline
	var override := StandardMaterial3D.new()
	var node: MeshInstance3D = _instance(_mesh(own), root)
	node.set_surface_override_material(0, override)
	node.material_overlay = outline
	var item: Dictionary = WarmupGather.item_of(node)
	var materials: Array = item["materials"]
	assert_eq(materials.size(), 3, "override, overlay (also the next pass) and the mesh's own, no repeats and no nulls")
	for material: Material in [override, outline, own]:
		assert_true(materials.has(material))
	assert_eq(item["surfaces"], [override.get_rid()] as Array[RID])


func test_a_multimesh_carries_its_stand_in() -> void:
	var root: Node3D = autofree(Node3D.new())
	var multi := MultiMeshInstance3D.new()
	multi.multimesh = MultiMesh.new()
	multi.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multi.multimesh.use_colors = true
	multi.multimesh.mesh = _mesh(StandardMaterial3D.new())
	root.add_child(multi)
	var items: Array[Dictionary] = WarmupGather.gather(root, null)
	assert_eq(items.size(), 1, "an empty multimesh still gathered")
	var instanced: Dictionary = items[0]["instanced"]
	assert_eq(instanced["format"], MultiMesh.TRANSFORM_3D)
	assert_true(instanced["colors"])
	assert_false(instanced["custom"])
	assert_eq(instanced["meshes"], [multi.multimesh.mesh.get_rid()] as Array[RID])
	assert_eq((items[0]["materials"] as Array).size(), 1, "the multimesh's mesh material")


func test_a_particle_system_carries_a_stand_in_per_draw_pass() -> void:
	var root: Node3D = autofree(Node3D.new())
	var particles := GPUParticles3D.new()
	particles.process_material = ParticleProcessMaterial.new()
	particles.draw_passes = 2
	particles.draw_pass_1 = _mesh()
	particles.draw_pass_2 = _mesh()
	root.add_child(particles)
	var instanced: Dictionary = WarmupGather.instanced_of(particles)
	assert_eq((instanced["meshes"] as Array).size(), 2)
	assert_true(instanced["colors"] and instanced["custom"], "particles carry colour and custom data")
	assert_eq(WarmupGather.instanced_of(_instance(_mesh(), root)), {}, "a plain mesh needs no stand-in")


func test_a_node_in_another_world_is_left_out() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)
	_instance(_mesh(), root)
	var view := SubViewport.new()
	view.own_world_3d = true
	root.add_child(view)
	_instance(_mesh(), view)
	assert_eq(WarmupGather.gather(root, root.get_world_3d()).size(), 1, "the SubViewport's mesh draws in its own world")
	assert_eq(WarmupGather.gather(root, null).size(), 2)


func test_the_key_is_the_identity() -> void:
	var root: Node3D = autofree(Node3D.new())
	var mesh: ArrayMesh = _mesh()
	var a: MeshInstance3D = _instance(mesh, root)
	var b: MeshInstance3D = _instance(mesh, root)
	b.transparency = 0.3
	assert_eq(WarmupGather.key_of(WarmupGather.item_of(a)), WarmupGather.key_of(WarmupGather.item_of(b)))
	b.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	assert_ne(WarmupGather.key_of(WarmupGather.item_of(a)), WarmupGather.key_of(WarmupGather.item_of(b)))
	assert_eq(WarmupGather.key_of({}), "")
