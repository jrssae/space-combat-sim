class_name OutlineAssets
extends RefCounted
## Loads the outline solid a manifest mesh entry names (`entry.outline`, `tools/procgen/core/outline_mesh.py`): what an unknown
## contact's outline is drawn from (Q181), in the frame of the entry's far mesh, or of its own without one. And the wire mesh
## some name (`entry.wire`).

static var _cache: Dictionary = {}


## The entry's outline mesh, cached per file; null when the entry has none or its glb is not imported.
static func outline_mesh(dir: String, entry: Dictionary) -> Mesh:
	return _solid(dir, entry.get("outline", {}))


## The entry's own wire mesh (`entry.wire`, `tools/procgen/core/wire_mesh.py`), for a hull whose far mesh gives the HUD's
## wireframe too many lines; null when it has none.
static func wire_mesh(dir: String, entry: Dictionary) -> Mesh:
	return _solid(dir, entry.get("wire", {}))


static func _solid(dir: String, solid: Dictionary) -> Mesh:
	var file: String = String(solid.get("file", ""))
	if file.is_empty():
		return null
	var path: String = dir.path_join(file)
	if not _cache.has(path):
		var mesh: Mesh = MeshAssets.imported_mesh(path)
		if mesh == null:
			push_warning("OutlineAssets: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
			return null
		_cache[path] = mesh
	return _cache[path]
