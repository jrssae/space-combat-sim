class_name WarmupHold
extends RefCounted
## Keeps a scene's own models away from the renderer while the shader warm-up runs. The first 3D frame queues the shaders of every
## model that exists, hidden ones too, and then draws nothing until that whole queue is done: no progress to show and no way to
## stop. With the models held back, the warm-up decides what compiles next.
##
## Only the renderer's side is touched: a node keeps its mesh, its materials, its transform and whether it shows. Nothing may
## change the nodes' meshes between `take` and `release`.

var _held: Array[GeometryInstance3D] = []


## Holds every mesh and multimesh node under `root`.
func take(root: Node) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children(true))
		if (node is MeshInstance3D or node is MultiMeshInstance3D) and (node as VisualInstance3D).get_base().is_valid():
			_held.append(node)
			RenderingServer.instance_set_base((node as VisualInstance3D).get_instance(), RID())


## Gives them all back as they were. The renderer drops a surface's own material with the mesh, so those are set again.
func release() -> void:
	for node: GeometryInstance3D in _held:
		if not is_instance_valid(node):
			continue
		RenderingServer.instance_set_base(node.get_instance(), node.get_base())
		var mesh_node := node as MeshInstance3D
		if mesh_node == null:
			continue
		for surface: int in mesh_node.get_surface_override_material_count():
			var material: Material = mesh_node.get_surface_override_material(surface)
			if material != null:
				RenderingServer.instance_set_surface_override_material(node.get_instance(), surface, material.get_rid())
	_held.clear()


func count() -> int:
	return _held.size()
