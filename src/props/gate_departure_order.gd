class_name GateDepartureOrder
extends RefCounted
## Which goes first at a gate, an arrival or a departure. An arrival goes first and every departure holds back for it
## (`Jumpgate.arrival_first`), unless a departure can no longer stop short of the plane at its speed and braking: that one
## finishes its jump first and the arrival opens after it, since holding it back would fly it into the forming vortex (a heavy
## freighter sent in at cruise when a late arrival is asked for). One per gate: it keeps the tick's verdict, and stamps the
## gate's departure entries with the braking it read (`stop_capability`) and when a committed one stops counting
## (`commit_until`).

## An arrival asked for that goes first whatever departs (the player coming back, in the black): no departure holds it.
var arrival_wins: bool = false
var _tick: int = -1
var _verdict: bool = false


## Whether a departure goes first at `gate` now: one of its `departures` (the gate's entries) that commits (`_commits`). It counts
## while it still closes on the plane, for at most its time to the plane when last seen to commit plus its swallow, so no arrival waits
## forever and one that brakes on its way in keeps its turn. Worked out once per physics tick.
func departure_first(gate: Jumpgate, departures: Array[Dictionary]) -> bool:
	if arrival_wins:
		return false
	var tick: int = Engine.get_physics_frames()
	if tick != _tick:
		_tick = tick
		_verdict = _any_committed(gate, departures)
	return _verdict


static func _any_committed(gate: Jumpgate, departures: Array[Dictionary]) -> bool:
	var now: float = SimClock.now()
	var transits: VortexTransits = VortexTransits.for_node(gate)
	var rest: Vector3 = transits.rest_velocity() if transits != null else Vector3.ZERO
	for entry: Dictionary in departures:
		var node: Variant = entry["body"]
		if not is_instance_valid(node) or not (node is RigidBody3D):
			continue
		var body: RigidBody3D = node
		var local: Vector3 = gate.local_of(body.global_position)
		var velocity: Vector3 = gate.global_basis.inverse() * (body.linear_velocity - rest)
		if _commits(gate, entry, body, local, velocity):
			var swallow: float = maxf(float(entry.get("swallow_s", 0.0)), Jumpgate.AI_SWALLOW_S)
			entry["commit_until"] = now - local.z / velocity.z + swallow
		# In front as the gate last saw it (`z`): on the tick it crosses it still goes first, so the gate takes it through.
		if float(entry.get("z", local.z)) < 0.0 and velocity.z > 0.0 and now < float(entry.get("commit_until", -INF)):
			return true
	return false


## Whether `entry`'s ship is on its way into the mouth and can no longer stop short of the plane.
static func committed(gate: Jumpgate, entry: Dictionary) -> bool:
	var body := entry["body"] as RigidBody3D if is_instance_valid(entry["body"]) else null
	if body == null or not body.is_inside_tree():
		return false
	var transits: VortexTransits = VortexTransits.for_node(gate)
	var rest: Vector3 = transits.rest_velocity() if transits != null else Vector3.ZERO
	return _commits(gate, entry, body, gate.local_of(body.global_position),
			gate.global_basis.inverse() * (body.linear_velocity - rest))


# Whether a departure at `local` moving at `velocity` (gate-local) commits: in front of the gate, its course meeting the plane inside the
# mouth, and unable to stop short of it (`cannot_stop`), however far out: a heavy freighter at cruise needs many kilometers. One off
# to the side holds no arrival.
static func _commits(gate: Jumpgate, entry: Dictionary, body: RigidBody3D, local: Vector3, velocity: Vector3) -> bool:
	if local.z >= 0.0 or velocity.z <= 0.0:
		return false
	var at_plane := Vector2(local.x, local.y) + Vector2(velocity.x, velocity.y) * (-local.z / velocity.z)
	if gate.fit == null or not gate.fit.contains(at_plane, Jumpgate.THROUGH_RADIUS):
		return false
	if not entry.has("stop_capability"):
		entry["stop_capability"] = capability_of(body)
	return cannot_stop(-local.z, velocity.z, entry["stop_capability"])


## Whether a ship `distance_m` short of the plane, closing on it at `closing_mps`, can no longer stop short of it with
## `capability` (`GateLineUp.stop_speed_mps`, its turn counted, at the planning margin). False without a capability.
static func cannot_stop(distance_m: float, closing_mps: float, capability: ShipCapability) -> bool:
	return capability != null and distance_m > 0.0 \
			and closing_mps > GateLineUp.stop_speed_mps(distance_m, capability) * StoppingDistance.PLAN_MARGIN


## The braking `body` has: a ship's from its spec, a capital's from its flight spec; null for any other body.
static func capability_of(body: Node) -> ShipCapability:
	var ship := body as Ship
	if ship != null and ship.flown_body() == ship and ship.spec != null:
		return ship.capability()
	var capital := (ship.flown_body() if ship != null else body) as CapitalShip
	if capital != null and capital.flight_spec != null and capital.layout != null:
		return ShipCapability.from_spec(capital.flight_spec, capital.layout)
	return null
