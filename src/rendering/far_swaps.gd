class_name FarSwaps
extends Node
## Keeps every far mesh's swap at the same size on screen whatever the lens: Godot measures a visibility range in meters
## and knows no zoom, so a 6 degree shot of a hull 14 km off would show the rough mesh made for a few pixels. This holds the
## scale's step for the camera in use (`FarMeshRange.step_for`), and when it changes, sets the range of every live far mesh, the
## capitals' and the freighters' alike. The low-attention tier takes `scale` with each frame's draw (`FarHulls`).
##
## A child of `FramePasses`, so it runs in every scene; late, after whatever moves the camera, so a cut to another lens is drawn
## with its own ranges from its first frame. A frame with no new step costs one read of the camera. Godot's ranges belong to the
## node and not to the camera, so there is one step for all views: a second view of the world would need the larger of the two.

const NODE_NAME: String = "FarSwaps"

## The step held now, and what it multiplies the swap distances by.
static var step: int = 0
static var scale: float = 1.0

# Each live far mesh by its node's id: its manifest entry, which of its piece's levels it is and how many there are.
static var _live: Dictionary[int, Array] = {}


func _init() -> void:
	name = NODE_NAME
	process_priority = ScaledSpace.LATE_PRIORITY - 1
	process_mode = Node.PROCESS_MODE_ALWAYS  # a paused game can still change its lens


func _process(_delta: float) -> void:
	update(get_viewport().get_camera_3d())


## Has `node` swapped in as `lod` says, now and whenever the lens or the console's mode changes, until `drop`. It is level `index` of
## its piece's `count`, 0 the nearest.
static func add(node: GeometryInstance3D, lod: Dictionary, index: int = 0, count: int = 1) -> void:
	_live[node.get_instance_id()] = [lod, index, count]
	_apply(node, lod, index, count)


## Forgets the far mesh node with the id `node_id`, which is about to go.
static func drop(node_id: int) -> void:
	_live.erase(node_id)


## Takes the step for what `camera` sees; without a camera the last one stays. Only a new step touches the nodes.
static func update(camera: Camera3D) -> void:
	if camera == null:
		return
	var zoom: float = FarMeshRange.zoom_of(camera.fov) if camera.projection == Camera3D.PROJECTION_PERSPECTIVE else 1.0
	set_step(FarMeshRange.step_for(zoom, step))


static func set_step(to: int) -> void:
	if to == step:
		return
	step = to
	scale = FarMeshRange.scale_of(to)
	_apply_all()


## Uses every live far mesh as `mode` says (the console's `capital far`), and every one built from now on; `Mode.FAR` draws `level`.
static func set_mode(mode: FarMeshRange.Mode, level: int = FarMeshRange.LAST_LEVEL) -> void:
	FarMeshRange.mode = mode
	FarMeshRange.level = level
	_apply_all()


## Live far meshes.
static func count() -> int:
	return _live.size()


static func _apply_all() -> void:
	for id: int in _live.keys():
		var node := instance_from_id(id) as GeometryInstance3D
		if node == null:
			_live.erase(id)
		else:
			_apply(node, _live[id][0], _live[id][1], _live[id][2])


static func _apply(node: GeometryInstance3D, lod: Dictionary, index: int, count: int) -> void:
	FarMeshRange.apply(node, lod, FarMeshRange.mode_of(index, count), scale)
	if node is HullFarMesh:
		(node as HullFarMesh).follow_hull()  # a ship's shows only while its hull does
