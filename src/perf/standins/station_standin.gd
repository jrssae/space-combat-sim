class_name StationStandin
extends Node3D
## The Babylon 5 station stand-in for the render comparison (M4-T27, Q24): bench-only, the game's station asset
## (`Station.ASSET_ID`, from a reference model), about 20.5 km long. The habitat drum (with the Cobra arms) turns about the station's long axis; the frame around it
## (bow, dorsal spine, hub, vanes, reactor) stands still. Each is a `RenderPiece` drawn as its textured mesh (M4-T30d).
##
## The drum's turn is a visual: it has no body, so it turns each frame by the frame's own time.

const ASSET_ID: String = Station.ASSET_ID

var frame_piece: RenderPiece = null
var drum_piece: RenderPiece = null
var drum_pivot: Node3D = null
var length_m: float = 0.0
## The drum's spin, rad/s, from the manifest.
var drum_rad_s: float = 0.0


func _init() -> void:
	add_to_group(WorldFrame.SHIFTABLE_GROUP)
	add_to_group(WorldFrame.ANCHORED_GROUP)


## Builds both pieces from the generated asset; false (and nothing built) when it was not generated.
func build() -> bool:
	var manifest: Dictionary = MeshAssets.read_manifest(ASSET_ID)
	var pieces: Dictionary = manifest.get("pieces", {})
	if not pieces.has("drum") or not pieces.has("frame"):
		push_warning("StationStandin: %s is not generated (run scripts/gen_assets.sh, then import)" % ASSET_ID)
		return false
	length_m = float(manifest.get("length_m", 0.0))
	drum_rad_s = float((pieces["drum"] as Dictionary).get("spin_rad_s", 0.0))
	var dir: String = ShipSpec.ASSET_ROOT.path_join(ASSET_ID)
	frame_piece = RenderPiece.new()
	frame_piece.name = "Frame"
	frame_piece.build(dir, pieces["frame"])
	add_child(frame_piece)
	drum_pivot = Node3D.new()
	drum_pivot.name = "DrumPivot"
	drum_pivot.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # turned each frame, not each tick
	var pivot: Array = (pieces["drum"] as Dictionary).get("pivot", [0.0, 0.0, 0.0])
	drum_pivot.position = Vector3(float(pivot[0]), float(pivot[1]), float(pivot[2]))
	add_child(drum_pivot)
	drum_piece = RenderPiece.new()
	drum_piece.name = "Drum"
	drum_piece.build(dir, pieces["drum"])
	drum_pivot.add_child(drum_piece)
	return true


func _process(delta: float) -> void:
	if drum_pivot != null:
		drum_pivot.rotate_object_local(Vector3.BACK, drum_rad_s * delta)
