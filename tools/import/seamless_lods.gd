@tool
extends EditorScenePostImport
## A hull's levels of detail judged by its shape alone (Godot 4.8). Godot's simplifier (meshoptimizer 1.3) will not
## move a vertex on a texture seam, so a hull cut into many small atlas charts (the crew shuttle) stops thinning early. The
## levels are made from a copy without texture coordinates; they index the same vertices, so the hull keeps its own mapping.
## A generator names this script in a hull glb's `.import` (`import_script/path`); it runs in the editor's import only.

## The normal merge angle Godot's importer uses by default, degrees.
const NORMAL_MERGE_DEG: float = 20.0


func _post_import(scene: Node) -> Object:
	for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh is ArrayMesh:
			instance.mesh = with_seamless_lods(instance.mesh as ArrayMesh)
	return scene


## `mesh` again, every surface with levels made by shape alone; materials, names, compression and shadow mesh kept.
static func with_seamless_lods(mesh: ArrayMesh) -> ArrayMesh:
	var out := ArrayMesh.new()
	out.resource_name = mesh.resource_name
	for s: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var flags: int = mesh.surface_get_format(s) & Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arrays, [], seamless_lods(arrays), flags)
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
	out.shadow_mesh = mesh.shadow_mesh
	return out


## Godot's own levels for one surface's arrays, made without its texture seams: {screen error distance: indices}.
static func seamless_lods(arrays: Array) -> Dictionary:
	var shape: Array = arrays.duplicate()
	shape[Mesh.ARRAY_TEX_UV] = null
	shape[Mesh.ARRAY_TANGENT] = null
	var importer := ImporterMesh.new()
	importer.add_surface(Mesh.PRIMITIVE_TRIANGLES, shape)
	importer.generate_lods(NORMAL_MERGE_DEG, 0.0, [])
	var lods: Dictionary = {}
	for level: int in importer.get_surface_lod_count(0):
		lods[importer.get_surface_lod_size(0, level)] = importer.get_surface_lod_indices(0, level)
	return lods
