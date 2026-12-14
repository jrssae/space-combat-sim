extends Node
## Measures how each departing ship faces as it crosses a gate's plane into the mouth: the angle between its jump-facing axis
## (`GateFacing.jump_axis`) and the gate's departure axis, at the tick it crosses. Watches every ship the gate has a departure
## for, and any other body handed to `watch`.

var gate: Jumpgate = null
## Every crossing into the open mouth, in order: {name, deg, open_s (how long the vortex had been fully open, s), taken (the gate
## took it through; one it did not is a miss)}.
var crossings: Array[Dictionary] = []

var _was_z: Dictionary = {}  # body -> gate-local z last tick
var _bodies: Array = []


static func attach(parent: Node, p_gate: Jumpgate) -> Node:
	var meter: Node = (load("res://tests/fixtures/gate_crossing_meter.gd") as GDScript).new()
	meter.set("gate", p_gate)
	parent.add_child(meter)
	return meter


func watch(body: Node3D) -> void:
	if not _bodies.has(body):
		_bodies.append(body)
		_was_z[body] = gate.local_of(body.global_position).z


## The worst angle measured so far, degrees (0 with no crossing).
func worst_deg() -> float:
	var worst: float = 0.0
	for c: Dictionary in crossings:
		worst = maxf(worst, float(c["deg"]))
	return worst


## The angle of `body` against the gate's axis now, degrees.
func angle_deg(body: Node3D) -> float:
	var axis: Vector3 = (gate.global_basis * gate.departure_forward).normalized()
	return rad_to_deg(GateFacing.jump_axis(body).angle_to(axis))


func _physics_process(_delta: float) -> void:
	if gate == null or not is_instance_valid(gate):
		return
	for entry: Dictionary in gate.departures():
		var held: Variant = entry["body"]
		if is_instance_valid(held):
			watch(held as Node3D)
	for held: Variant in _bodies.duplicate():
		if not is_instance_valid(held):
			_bodies.erase(held)
			continue
		var body := held as Node3D
		var local: Vector3 = gate.local_of(body.global_position)
		var was: float = float(_was_z.get(body, local.z))
		_was_z[body] = local.z
		var into_mouth: bool = gate.fit.contains(Vector2(local.x, local.y), Jumpgate.THROUGH_RADIUS)
		if was < 0.0 and local.z >= 0.0 and into_mouth and gate.vortex.is_passable_for(JumpVortex.Direction.DEPARTURE):
			crossings.append({"name": String(body.name), "deg": snappedf(angle_deg(body), 0.01),
					"open_s": snappedf(gate.vortex.age_s - gate.vortex.timing.open_at_s, 0.01), "taken": not _departing(body)})


# Whether the gate still has a departure for `body` (it lets go of one it takes this tick, before the meter looks).
func _departing(body: Node3D) -> bool:
	for entry: Dictionary in gate.departures():
		if entry["body"] == body:
			return true
	return false
