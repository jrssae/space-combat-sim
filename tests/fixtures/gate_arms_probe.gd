class_name GateArmsProbe
extends RefCounted
## Whether hulls touch a gate's arms, by the shapes themselves: the engine reports no contact for a ship the gate's control lets
## through (`GateTraffic` excepts it from the arms).

## Beyond this from the gate's middle there is no arm, m, the ship's own reach aside.
const REACH_M: float = 1900.0

var gate: Jumpgate = null
## Who touched an arm: label -> where first, in the gate's frame, and when.
var hits: Dictionary = {}
## Ticks with a hull in an arm, and hulls looked at near the gate.
var touching: int = 0
var looked: int = 0


func _init(p_gate: Jumpgate) -> void:
	gate = p_gate


## Looks at `body` and at the turning parts it carries, now. One on its way down the funnel is past the arms.
func look(label: String, body: CollisionObject3D) -> void:
	var transits: VortexTransits = VortexTransits.for_node(gate)
	if not body.is_inside_tree() or not body.is_visible_in_tree() or transits != null and transits.is_passing(body):
		return
	var parts: Array[CollisionObject3D] = [body]
	var reach: float = REACH_M
	if body is CapitalBody:
		reach += (body as CapitalBody).damageable.bounding_radius
		for rotor: Node in body.find_children("*", "CapitalRotor", true, false):
			parts.append(rotor as CollisionObject3D)
	if gate.local_of(body.global_position).length() > reach:
		return
	looked += 1
	for part: CollisionObject3D in parts:
		var name: String = _met(part)
		if not name.is_empty():
			touching += 1
			if not hits.has(label):
				hits[label] = "%s at %s, %.1f s" % [name, gate.local_of(body.global_position).round(), SimClock.now()]
			return


# The name of the arm's shape `body` is in, or none.
func _met(body: CollisionObject3D) -> String:
	var space: PhysicsDirectSpaceState3D = gate.get_world_3d().direct_space_state
	for id: int in body.get_shape_owners():
		if body.is_shape_owner_disabled(id):
			continue
		for i: int in body.shape_owner_get_shape_count(id):
			var query := PhysicsShapeQueryParameters3D.new()
			query.shape = body.shape_owner_get_shape(id, i)
			query.transform = body.global_transform * body.shape_owner_get_transform(id)
			query.collision_mask = CollisionLayers.layer_of(&"rock")
			for met: Dictionary in space.intersect_shape(query, 8):
				if met["collider"] == gate.collision_body:
					var owner: Object = gate.collision_body.shape_owner_get_owner(gate.collision_body.shape_find_owner(int(met["shape"])))
					return String((owner as Node).name)
	return ""
