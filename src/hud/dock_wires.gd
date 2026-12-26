class_name DockWires
extends RefCounted
## The wireframe of a place to dock, for the target menu's preview (architecture §18.20): the piece of the hull round its mouth, cut when
## the asset is built (`tools/procgen/core/dock_mesh.py`), or the one collar every docking collar shows. A place is named by its
## `key`, its asset and its own name; nothing is read before a menu shows it, and each file is read once.

const DOCKS_FILE: String = "docks.json"
const SEPARATOR: String = ":"
## Every hull's collars.
const COLLAR: String = "docking_collar:collar"

static var _docks: Dictionary = {}  # asset id -> its docks.json
static var _meshes: Dictionary = {}  # path -> Mesh


## Names docking place `place` of `asset_id`.
static func key(asset_id: String, place: String) -> String:
	return asset_id + SEPARATOR + place


## What `WirePreview` draws for the place `wire` (`key`), in the place's own frame (the way out is -Z); empty when it has none.
static func parts(wire: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if wire.is_empty():
		return out
	var asset_id: String = wire.get_slice(SEPARATOR, 0)
	var entry: Dictionary = _docks_of(asset_id).get(wire.get_slice(SEPARATOR, 1), {})
	var mesh: Mesh = _mesh(ShipSpec.ASSET_ROOT.path_join(asset_id).path_join(String(entry["file"]))) if entry.has("file") else null
	if mesh != null:
		out.append({"mesh": mesh, "transform": Transform3D.IDENTITY})
	return out


static func _docks_of(asset_id: String) -> Dictionary:
	if not _docks.has(asset_id):
		var path: String = ShipSpec.ASSET_ROOT.path_join(asset_id).path_join(DOCKS_FILE)
		var read: Variant = JSON.parse_string(FileAccess.get_file_as_string(path)) if FileAccess.file_exists(path) else null
		_docks[asset_id] = read if read is Dictionary else {}
	return _docks[asset_id]


static func _mesh(path: String) -> Mesh:
	if not _meshes.has(path):
		var mesh: Mesh = MeshAssets.imported_mesh(path)
		if mesh == null:
			push_warning("DockWires: %s is missing or not imported (run scripts/gen_assets.sh, then import)" % path)
			return null
		_meshes[path] = mesh
	return _meshes[path]
