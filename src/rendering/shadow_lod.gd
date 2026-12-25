class_name ShadowLod
extends RefCounted
## A lighter shadow for a big hull section: the section stops casting, and a shadows-only twin casts in its place from one of the
## section's own import levels, the coarsest whose error is under the section's `shadow_lod_m` in the manifest, with the coarser
## levels still below it. Close in, the star's shadow draws the station's sections into every cascade, so most of the triangles
## a frame there are its shadow, and a level a few meters off the hull casts one that looks the same. Built at load from the
## imported mesh (positions only, the vertices the kept levels use), once per mesh.
##
## A twin rather than the mesh's own `shadow_mesh`: Godot draws the depth prepass from that too, and a coarser surface there would
## hide the full one where it stands in front of it.

## The twin's node name, under its section.
const NODE_NAME: String = "ShadowCaster"

## The twins made, by the source mesh's path and error.
static var _cache: Dictionary = {}


## The shadows-only twin of `node` (a section's mesh node), its mesh from levels under `max_error_m`, added under `node`, which
## then casts no shadow itself; null when its mesh has no surfaces.
static func attach(node: MeshInstance3D, max_error_m: float) -> MeshInstance3D:
	var mesh: Mesh = lighter_mesh(node.mesh, max_error_m)
	if mesh == null:
		return null
	var twin := MeshInstance3D.new()
	twin.name = NODE_NAME
	twin.mesh = mesh
	twin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	twin.layers = node.layers
	twin.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.add_child(twin)
	return twin


## `source`'s positions drawn from its coarsest import level with an error under `max_error_m` (else its full index list), the
## coarser levels kept as this mesh's levels; cached per source and error. Null for a mesh with no surfaces.
static func lighter_mesh(source: Mesh, max_error_m: float) -> ArrayMesh:
	if source == null or source.get_surface_count() == 0:
		return null
	var key: String = "%s#%d#%.3f" % [source.resource_path, source.get_rid().get_id(), max_error_m]
	if _cache.has(key):
		return _cache[key]
	var out := ArrayMesh.new()
	for i: int in source.get_surface_count():
		var arrays: Array = source.surface_get_arrays(i)
		var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var full: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		var levels: Array = levels_of(RenderingServer.mesh_get_surface(source.get_rid(), i))
		var chosen: Dictionary = pick(levels, max_error_m, full)
		var used: Array = compact(positions, chosen["base"], chosen["lods"])
		var plain: Array = []
		plain.resize(Mesh.ARRAY_MAX)
		plain[Mesh.ARRAY_VERTEX] = used[0]
		plain[Mesh.ARRAY_INDEX] = used[1]
		out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, plain, [], used[2])
	out.custom_aabb = source.get_aabb()
	_cache[key] = out
	return out


## A surface's import levels (`RenderingServer.mesh_get_surface`), finest first: `[edge_length, index data bytes, index bytes
## per index]`.
static func levels_of(surface: Dictionary) -> Array:
	var data: PackedByteArray = surface.get("index_data", PackedByteArray())
	var count: int = int(surface.get("index_count", 0))
	var width: int = 2 if count > 0 and data.size() == count * 2 else 4
	var out: Array = []
	for lod: Dictionary in surface.get("lods", []):
		out.append([float(lod.get("edge_length", 0.0)), lod.get("index_data", PackedByteArray()), width])
	out.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	return out


## The index list to draw from (the coarsest level under `max_error_m`, else `full`) and the coarser levels, by edge length.
static func pick(levels: Array, max_error_m: float, full: PackedInt32Array) -> Dictionary:
	var base: PackedInt32Array = full
	var lods: Dictionary = {}
	for level: Array in levels:
		if float(level[0]) <= max_error_m:
			base = decode(level[1], int(level[2]))
		else:
			lods[float(level[0])] = decode(level[1], int(level[2]))
	return {"base": base, "lods": lods}


## An index buffer's bytes as indices (2 or 4 bytes each, little-endian).
static func decode(data: PackedByteArray, width: int) -> PackedInt32Array:
	if width == 4:
		return data.to_int32_array()
	var out := PackedInt32Array()
	out.resize(data.size() / 2)
	for i: int in out.size():
		out[i] = data.decode_u16(i * 2)
	return out


## Only the positions the kept lists use, renumbered: `[positions, base, lods]`.
static func compact(positions: PackedVector3Array, base: PackedInt32Array, lods: Dictionary) -> Array:
	var remap := PackedInt32Array()
	remap.resize(positions.size())
	remap.fill(-1)
	var kept := PackedVector3Array()
	var lists: Array[PackedInt32Array] = [base]
	for edge: float in lods:
		lists.append(lods[edge])
	var renumbered: Array[PackedInt32Array] = []
	for list: PackedInt32Array in lists:
		var out := PackedInt32Array()
		out.resize(list.size())
		for k: int in list.size():
			var v: int = list[k]
			if remap[v] < 0:
				remap[v] = kept.size()
				kept.append(positions[v])
			out[k] = remap[v]
		renumbered.append(out)
	var new_lods: Dictionary = {}
	var keys: Array = lods.keys()
	for k: int in keys.size():
		new_lods[keys[k]] = renumbered[k + 1]
	return [kept, renumbered[0], new_lods]


## The triangles `mesh` draws at full detail, over its surfaces.
static func triangles(mesh: Mesh) -> int:
	var total: int = 0
	if mesh == null:
		return 0
	for i: int in mesh.get_surface_count():
		total += int(RenderingServer.mesh_get_surface(mesh.get_rid(), i).get("index_count", 0)) / 3
	return total
