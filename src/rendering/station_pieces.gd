class_name StationPieces
extends Node3D
## Babylon 5's two hull pieces (`Station.ASSET_ID`), drawn only: no body, grid, bays or lights, for the render comparison's scene
## and the look sheets. The game's own station is `Station`. The drum turns about the station's long axis by the frame's own
## time; the frame round it stands still.

var frame_piece: RenderPiece = null
var drum_piece: RenderPiece = null
var drum_pivot: Node3D = null
## The drum's spin, rad/s, from the manifest.
var drum_rad_s: float = 0.0


func _init() -> void:
	add_to_group(WorldFrame.SHIFTABLE_GROUP)
	add_to_group(WorldFrame.ANCHORED_GROUP)


## The station's pieces from its generated asset under `asset_root`; null when it was not generated.
static func create(asset_root: String = ShipSpec.ASSET_ROOT) -> StationPieces:
	var manifest: Dictionary = MeshAssets.read_manifest(Station.ASSET_ID, asset_root)
	var pieces: Dictionary = manifest.get("pieces", {})
	if not pieces.has("drum") or not pieces.has("frame"):
		push_warning("StationPieces: %s is not generated (run scripts/gen_assets.sh, then import)" % Station.ASSET_ID)
		return null
	var dir: String = asset_root.path_join(Station.ASSET_ID)
	var made := StationPieces.new()
	made.name = "Station"
	made.drum_rad_s = float((pieces["drum"] as Dictionary).get("spin_rad_s", 0.0))
	made.frame_piece = _piece(dir, pieces["frame"], "Frame")
	made.add_child(made.frame_piece)
	made.drum_pivot = Node3D.new()
	made.drum_pivot.name = "DrumPivot"
	made.drum_pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # turned each frame, not each tick
	var pivot: Array = (pieces["drum"] as Dictionary).get("pivot", [0.0, 0.0, 0.0])
	made.drum_pivot.position = Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2]))
	made.add_child(made.drum_pivot)
	made.drum_piece = _piece(dir, pieces["drum"], "Drum")
	made.drum_pivot.add_child(made.drum_piece)
	return made


static func _piece(dir: String, entry: Dictionary, piece_name: String) -> RenderPiece:
	var made := RenderPiece.new()
	made.name = piece_name
	made.build(dir, entry)
	return made


func _process(delta: float) -> void:
	drum_pivot.rotate_object_local(Vector3.BACK, drum_rad_s * delta)
