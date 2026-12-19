class_name WarmupHold
extends RefCounted
## Keeps a scene's own models away from the renderer while the shader warm-up runs. The first 3D frame queues the shaders of every
## model that exists, hidden ones too, and then draws nothing until that whole queue is done: no progress to show and no way to
## stop. With the models held back, the warm-up decides what compiles next.
##
## Only the renderer's side is touched: a node keeps its mesh, its materials, its transform and whether it shows. Nothing may
## change the nodes' meshes between `take` and `release`.

var _held: Array[GeometryInstance3D] = []
## The nodes drawn only while a held node is not (its visibility dependents, such as a hull under its far mesh).
var _dependents: Array[VisualInstance3D] = []


## Holds every mesh and multimesh node under `root`.
func take(root: Node) -> void:
	var visuals: Array[VisualInstance3D] = []
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children(true))
		if node is VisualInstance3D:
			visuals.append(node)
		if (node is MeshInstance3D or node is MultiMeshInstance3D) and (node as VisualInstance3D).get_base().is_valid():
			_held.append(node)
			RenderingServer.instance_set_base((node as VisualInstance3D).get_instance(), RID())
	var held_instances: Dictionary = {}  # instance RID -> true
	for node: GeometryInstance3D in _held:
		held_instances[node.get_instance()] = true
	for node: VisualInstance3D in visuals:
		if held_instances.has(visibility_parent_of(node)):
			_dependents.append(node)


## Gives them all back as they were. The renderer drops a surface's own material with the mesh, so those are set again.
## A held node's dependents are not in the renderer's lists until the next frame, and a node given its mesh back while it has
## such dependents makes the engine log an error for each of them: they are let go first and tied back after.
func release() -> void:
	for node: VisualInstance3D in _dependents:
		if is_instance_valid(node):
			RenderingServer.instance_set_visibility_parent(node.get_instance(), RID())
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
	for node: VisualInstance3D in _dependents:
		if is_instance_valid(node):
			RenderingServer.instance_set_visibility_parent(node.get_instance(), visibility_parent_of(node))
	_held.clear()
	_dependents.clear()


func count() -> int:
	return _held.size()


## The renderer instance `node` draws only while it does not, as Godot works it out: the node's own `visibility_parent`, else
## the one its 3D parent has, and so on up. An empty RID for none.
static func visibility_parent_of(node: Node3D) -> RID:
	var at: Node3D = node
	while at != null:
		if not at.visibility_parent.is_empty():
			var parent := at.get_node_or_null(at.visibility_parent) as GeometryInstance3D
			return parent.get_instance() if parent != null and parent != at else RID()
		at = at.get_parent() as Node3D
	return RID()
