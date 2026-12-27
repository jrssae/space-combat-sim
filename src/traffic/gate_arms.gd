class_name GateArms
extends RefCounted
## Tells the core where the arms of the jumpgates are, so the computer's pilots and captains steer round them. The gates' own collision
## shapes say it, one rule for every gate: each arm is the box round the shapes named after it, and a shape of no arm stands for itself.

## Gates the core knows now, and how many times it was told (readouts).
var gates: int = 0
var sends: int = 0

var _sent: Array = []


## Tells `core` of the gates of `tree` when they are others than it was last told of.
func tell(tree: SceneTree, core: Object) -> void:
	var key: Array = [core]
	var bodies: Array[StaticBody3D] = []
	for node: Node in tree.get_nodes_in_group(Jumpgate.GROUP):
		var gate := node as Jumpgate
		if gate != null and gate.collision_body != null and gate.is_inside_tree():
			bodies.append(gate.collision_body)
			key.append(gate.collision_body.get_instance_id())
	if core == null or key == _sent:
		return
	_sent = key
	gates = bodies.size()
	sends += 1
	var counts := PackedInt32Array()
	var solids: Array[HitShape] = []
	for body: StaticBody3D in bodies:
		var own: Array[HitShape] = volumes(body.get_parent() as Jumpgate)
		counts.append(own.size())
		solids.append_array(own)
	core.set_gates(bodies, counts, Station.pack_volumes(solids))


## The solid parts of `gate` as the pilots see them, in its body's frame.
static func volumes(gate: Jumpgate) -> Array[HitShape]:
	var parts: Dictionary = {}
	for node: Node in gate.collision_body.get_children():
		var shape := node as CollisionShape3D
		if shape == null or not (shape.shape is BoxShape3D):
			continue
		var arm: String = gate.arm_of(shape.name)
		var key: String = arm if not arm.is_empty() else String(shape.name)
		(parts.get_or_add(key, [] as Array[CollisionShape3D]) as Array[CollisionShape3D]).append(shape)
	var out: Array[HitShape] = []
	for key: String in parts:
		out.append(_box_round(parts[key], key))
	return out


# The box round `shapes`, lying as the biggest of them does.
static func _box_round(shapes: Array[CollisionShape3D], named: String) -> HitShape:
	var biggest: CollisionShape3D = shapes[0]
	for shape: CollisionShape3D in shapes:
		if _volume(shape) > _volume(biggest):
			biggest = shape
	var into: Transform3D = biggest.transform.affine_inverse()
	var bounds := AABB()
	for shape: CollisionShape3D in shapes:
		var size: Vector3 = (shape.shape as BoxShape3D).size
		var own: AABB = into * shape.transform * AABB(-0.5 * size, size)
		bounds = own if shape == shapes[0] else bounds.merge(own)
	return HitShape.make_box(biggest.transform * Transform3D(Basis.IDENTITY, bounds.get_center()), bounds.size, named)


static func _volume(shape: CollisionShape3D) -> float:
	var size: Vector3 = (shape.shape as BoxShape3D).size
	return size.x * size.y * size.z
