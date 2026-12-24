class_name PlateDoorNode
extends BayDoorNode
## A bay door that cannot be seen while it is shut (the White Star's): shut, it is the hull's own skin, a part of the hull's mesh
## (`RenderPiece.show_shut_door`), and nothing here is drawn. While it moves or stands open the hull leaves that skin out and the
## door's plates stand in its place, each on its own way under the hull (`BayPlate`), with the strip of light round the mouth.
## The hull's far mesh has the shut door in it, so beyond its distance the door looks shut.

## The door's plates, and the node each is drawn by.
var plates: Array[BayPlate] = []
var plate_nodes: Array[MeshInstance3D] = []
## Holds the plates and the light round the mouth, in the hull's frame; hidden while the door is shut.
var opened: Node3D = null
## The strip of light round the mouth (null when the model has none).
var rim: MeshInstance3D = null


func _build(door: Dictionary, _hall_lit: bool) -> void:
	opened = Node3D.new()
	opened.name = "Opened"
	opened.transform = transform.affine_inverse()  # the plates' meshes lie in the hull's frame
	opened.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # they are placed each frame, not each tick
	add_child(opened)
	plates = BayPlate.all_of(door)
	for plate: BayPlate in plates:
		plate_nodes.append(_add_mesh(door, plate.file))
	if door.has("rim"):
		rim = _add_mesh(door, str(door["rim"]))
	# Never shown: the shader warm-up finds the material here that leaves the shut door out.
	var left_out := MeshInstance3D.new()
	left_out.name = "LeftOut"
	left_out.mesh = QuadMesh.new()
	left_out.material_override = RenderPiece.nothing_material()
	left_out.visible = false
	opened.add_child(left_out)


func _add_mesh(door: Dictionary, file: String) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = file.get_basename().to_pascal_case()
	node.mesh = MeshAssets.section_mesh(_dir, door.get("mesh", {}) as Dictionary, file)
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	opened.add_child(node)
	return node


func _show_at(at: float) -> void:
	var shut: bool = at <= 0.0
	opened.visible = not shut
	var hull := get_parent() as RenderPiece
	if hull != null:
		hull.show_shut_door(shut)
	if shut:
		return
	for i: int in plates.size():
		plate_nodes[i].transform = plates[i].pose(at)
