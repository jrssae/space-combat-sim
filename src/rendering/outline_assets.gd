class_name OutlineAssets
extends RefCounted
## Loads the outline solid a manifest mesh entry names (`entry.outline`, `tools/procgen/core/outline_mesh.py`): what an unknown
## contact's outline is drawn from (Q181), in the frame of the entry's far mesh, or of its own without one.

static var _cache: Dictionary = {}


## The entry's outline mesh, cached per file; null when the entry has none or its glb is not imported.
static func outline_mesh(dir: String, entry: Dictionary) -> Mesh:
	var outline: Dictionary = entry.get("outline", {})
	var file: String = String(outline.get("file", ""))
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
