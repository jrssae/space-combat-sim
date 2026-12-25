class_name BlindDoorNode
extends ShutterDoorNode
## A bay door with no housing: each slat parts in the middle, and its two halves turn edge-on and swing in along the hall's walls. A thin
## adapter; the rules are in `BayDoors`.


func _build(door: Dictionary, _hall_lit: bool) -> void:
	_add_slats(_half_slat(door, _shared_material(BayDoors.colour_of(door))), 2 * maxi(int(door.get("slats", 1)), 1))


# Puts every half slat where it stands: none of them leaves the picture, as they stay in the hall.
func _show_at(at: float) -> void:
	var halves: Array[Transform3D] = BayDoors.blind_halves(_door, at)
	for i: int in halves.size():
		MultiMeshUpload.set_instance_transform(slats.multimesh, i, halves[i])


# Half a slat, one unit long from its hinge and one unit tall: a dark plate, and the bar along its middle that stands out of it.
static func _half_slat(door: Dictionary, paint: StandardMaterial3D) -> Mesh:
	var thick: float = float((door.get("size_m", [1.0, 1.0, 0.2]) as Array)[2])
	var bar: Vector2 = BayDoors.blind_bar(door)
	var out := ArrayMesh.new()
	var plate := AABB(Vector3(0.0, -0.5, -0.5 * thick), Vector3(1.0, 1.0, thick))
	_add_box(out, plate, _shared_material(BayDoors.colour_of(door).darkened(BayDoors.BLIND_PLATE_DARK)))
	if bar.x > 0.0 and bar.y > 0.0:
		_add_box(out, AABB(Vector3(0.0, -0.5 * bar.x, 0.5 * thick), Vector3(1.0, bar.x, bar.y)), paint)
	return out


static func _add_box(to: ArrayMesh, part: AABB, paint: StandardMaterial3D) -> void:
	var box := BoxMesh.new()
	box.size = part.size
	var tool := SurfaceTool.new()
	tool.append_from(box, 0, Transform3D(Basis.IDENTITY, part.get_center()))
	tool.set_material(paint)
	tool.commit(to)
