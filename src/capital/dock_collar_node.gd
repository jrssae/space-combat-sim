class_name DockCollarNode
extends BayDoorNode
## A docking collar that nobody sees while it is in (the White Star's, `collar` in its port's entry of `hardpoints.json`): the hull's skin
## lies uncut over it. Told to come out, its sleeves slide through the skin, each on its own way (`BayPlate`), and in again. It runs on a
## bay door's clock: `amount` 0 is in, 1 is out, where its port's `position` is the middle of its face.
## Far off, where the hull's far mesh is drawn, it is not. A ship out of play has it in.

var sleeves: Array[BayPlate] = []
var sleeve_nodes: Array[MeshInstance3D] = []
## Whether it is shot off with its section: it stays away until the section stands again.
var lost: bool = false:
	set(value):
		lost = value
		_show_at(amount)
## Holds the sleeves in the hull's frame.
var _held: Node3D = null


## The collar of docking port `port` of the hull in folder `dir`, in; null for a port whose collar is part of the hull.
static func of_port(port: Dictionary, dir: String) -> DockCollarNode:
	if not port.get("collar") is Dictionary:
		return null
	var node := DockCollarNode.new()
	node.bay = str(port.get("name", ""))
	node.name = "Collar%s" % node.bay.to_pascal_case().validate_node_name()
	node._door = port["collar"]
	node._dir = dir
	node._roll_s = BayDoors.roll_seconds(node._door)
	node.position = ShipDockPorts.port_of(port).get("position", Vector3.ZERO)
	node._build(node._door, false)
	node._draw()
	node.set_process(false)
	node.set_physics_process(false)
	return node


func _build(door: Dictionary, _hall_lit: bool) -> void:
	_held = Node3D.new()
	_held.name = "Sleeves"
	_held.position = -position  # their meshes lie in the hull's frame
	_held.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF  # placed each frame, not each tick
	add_child(_held)
	sleeves = BayPlate.all_of(door)
	for sleeve: BayPlate in sleeves:
		var node := MeshInstance3D.new()
		node.name = sleeve.file.get_basename().to_pascal_case()
		node.mesh = MeshAssets.section_mesh(_dir, door.get("mesh", {}) as Dictionary, sleeve.file)
		node.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
		_held.add_child(node)
		sleeve_nodes.append(node)


func _show_at(at: float) -> void:
	_held.visible = at > 0.0 and not lost
	if not _held.visible:
		return
	for i: int in sleeves.size():
		sleeve_nodes[i].transform = sleeves[i].pose(at)


func _notification(what: int) -> void:
	if what == NOTIFICATION_VISIBILITY_CHANGED and is_inside_tree() and _held != null and not is_visible_in_tree():
		snap(false)  # its ship left play
