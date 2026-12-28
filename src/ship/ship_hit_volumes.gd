class_name ShipHitVolumes
extends RefCounted
## A ship's hit volumes in Jolt, built from its hardpoints: a `CollisionShape3D` node each, or on a lean ship a shape owner of the
## body each (the same shapes and contacts without the nodes). The `ShipBody` owns one and hands in itself and what the build
## needs per call; this keeps no reference to it.

## The full ship's nodes, in hardpoints order.
var nodes: Array[CollisionShape3D] = []
## A lean ship's shape owners, in hardpoints order.
var shape_owners: PackedInt32Array = PackedInt32Array()


## Adds one volume per entry of the hardpoints' collision list.
func build(body: RigidBody3D, hardpoints: Hardpoints, lean: bool) -> void:
	for entry: Dictionary in hardpoints.collision:
		if lean:
			var owner_id: int = body.create_shape_owner(body)
			body.shape_owner_add_shape(owner_id, entry["shape"])
			body.shape_owner_set_transform(owner_id, entry["transform"])
			shape_owners.append(owner_id)
			continue
		var node := CollisionShape3D.new()
		node.name = ("Collision_" + str(entry["name"])).to_pascal_case().validate_node_name()
		node.shape = entry["shape"]
		node.transform = entry["transform"]
		body.add_child(node)
		nodes.append(node)


## Switches the volumes at `off` (their places in the hardpoints' list) off, and every other one on.
func set_off(body: RigidBody3D, off: PackedInt32Array) -> void:
	for i: int in nodes.size():
		nodes[i].disabled = off.has(i)
	for i: int in shape_owners.size():
		body.shape_owner_set_disabled(shape_owners[i], off.has(i))


## Freed at once rather than queued: a rebuild must not leave the old shapes in the body for the rest of the frame.
func clear(body: RigidBody3D) -> void:
	for node: Node in nodes:
		body.remove_child(node)
		node.free()
	nodes.clear()
	for owner_id: int in shape_owners:
		body.remove_shape_owner(owner_id)
	shape_owners.clear()


## Moves the volumes whose names begin with `prefix` by `turn` (the hull's frame) from where they were built.
func turn(body: RigidBody3D, hardpoints: Hardpoints, lean: bool, prefix: String, turn_by: Transform3D) -> void:
	for i: int in hardpoints.collision.size():
		var entry: Dictionary = hardpoints.collision[i]
		if not str(entry["name"]).begins_with(prefix):
			continue
		var placed: Transform3D = turn_by * (entry["transform"] as Transform3D)
		if lean and i < shape_owners.size():
			body.shape_owner_set_transform(shape_owners[i], placed)
		elif not lean and i < nodes.size():
			nodes[i].transform = placed
