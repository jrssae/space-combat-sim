@tool
extends EditorScenePostImport
## A hull's levels of detail judged by its shape alone (Godot 4.8). Godot's simplifier (meshoptimizer 1.3) will not
## move a vertex on a texture seam, so a hull cut into many small atlas charts (the crew shuttle) stops thinning early. The
## levels are made from a copy without texture coordinates; they index the same vertices, so the hull keeps its own mapping (a
## vertex a level merges keeps one chart's coordinates, so a coarse level can smear a texture a little along a seam).
## `generate_lods` welds vertices itself before it simplifies (importer_mesh.cpp, 4.8-stable, lines 646-709): equal positions
## join when their texture coordinates, tangent sign, colour and normals (within the merge angle) agree, and the simplifier gets
## the joined indices. Without the coordinates the charts of one surface join along their seams; only a hard edge (normals past
## the angle) stays split. The crew shuttle's 71 655 vertices come to 32 814 this way, against 37 209 with its coordinates.
## A generator names this script in a hull glb's `.import` (`import_script/path`); it runs in the editor's import only.
## Godot does not watch this script. After editing it, rebuild the assets that name it (`python3 -m tools.procgen build
## ea_shuttle --out assets/generated` under the write lock), then import: a rebuild replaces Godot's `.import` file and forces a
## reimport; an import alone keeps the old levels.

## The normal merge angle Godot's importer uses by default, degrees.
const NORMAL_MERGE_DEG: float = 20.0
## The bit where a surface format's version starts (the engine's `ARRAY_FLAG_FORMAT_VERSION_SHIFT`, not exposed to scripts).
const FORMAT_VERSION_SHIFT: int = 35


func _post_import(scene: Node) -> Object:
	for node: Node in scene.find_children("*", "MeshInstance3D", true, false):
		var instance := node as MeshInstance3D
		if instance.mesh is ArrayMesh:
			instance.mesh = with_seamless_lods(instance.mesh as ArrayMesh)
	return scene


## `mesh` again, every surface with levels made by shape alone; materials, names and the surface format flags (compression, custom
## channels, 8 bone weights) kept. The shadow mesh is made again with the same levels, as the importer's own does: the renderer
## draws a shadow with the visible surface's level index, so the two chains must match level for level (a shadow surface with
## fewer levels would be read past its end). A mesh with blend shapes or a surface that is not triangles is left as it is, with a
## warning.
static func with_seamless_lods(mesh: ArrayMesh) -> ArrayMesh:
	if mesh.get_blend_shape_count() > 0:
		push_warning("seamless_lods: %s has blend shapes; its levels are left as the importer made them" % mesh.resource_name)
		return mesh
	for s: int in mesh.get_surface_count():
		if mesh.surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
			push_warning("seamless_lods: %s surface %d is not triangles; its levels are left as the importer made them" % [mesh.resource_name, s])
			return mesh
	var out := ArrayMesh.new()
	out.resource_name = mesh.resource_name
	var shadow := ArrayMesh.new()
	var skinned: bool = false
	for s: int in mesh.get_surface_count():
		var arrays: Array = mesh.surface_get_arrays(s)
		var flags: int = carried_flags(mesh.surface_get_format(s))
		var lods: Dictionary = seamless_lods(arrays)
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], lods, flags)
		out.surface_set_material(s, mesh.surface_get_material(s))
		out.surface_set_name(s, mesh.surface_get_name(s))
		skinned = skinned or arrays[Mesh.ARRAY_BONES] != null or arrays[Mesh.ARRAY_WEIGHTS] != null
		if not skinned:
			_add_shadow_surface(shadow, arrays, lods, flags, mesh.surface_get_name(s))
	if not skinned:
		out.shadow_mesh = shadow
	return out


## One surface of a shadow mesh: the positions alone, equal ones joined, the full surface and every level indexing them.
static func _add_shadow_surface(shadow: ArrayMesh, arrays: Array, lods: Dictionary, flags: int, surface_name: String) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var remap := PackedInt32Array()
	var joined := PackedVector3Array()
	var first_at: Dictionary = {}
	for v: Vector3 in vertices:
		if not first_at.has(v):
			first_at[v] = joined.size()
			joined.append(v)
		remap.append(first_at[v])
	var shadow_arrays: Array = []
	shadow_arrays.resize(Mesh.ARRAY_MAX)
	shadow_arrays[Mesh.ARRAY_VERTEX] = joined
	shadow_arrays[Mesh.ARRAY_INDEX] = _remapped(arrays[Mesh.ARRAY_INDEX], remap)
	var shadow_lods: Dictionary = {}
	for distance: float in lods:
		shadow_lods[distance] = _remapped(lods[distance], remap)
	shadow.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, shadow_arrays, [], shadow_lods, flags)
	shadow.surface_set_name(shadow.get_surface_count() - 1, surface_name)


static func _remapped(indices: PackedInt32Array, remap: PackedInt32Array) -> PackedInt32Array:
	var out := PackedInt32Array()
	out.resize(indices.size())
	for i: int in indices.size():
		out[i] = remap[indices[i]]
	return out


## The part of a surface's format the importer's `add_surface` takes as flags: everything past the attribute bits (the custom
## channels' formats, 2D vertices, dynamic update, compressed attributes, 8 bone weights), without the format version.
static func carried_flags(format: int) -> int:
	return format & ~((1 << Mesh.ARRAY_FORMAT_CUSTOM_BASE) - 1) & ((1 << FORMAT_VERSION_SHIFT) - 1)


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
