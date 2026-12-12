class_name GateDepartureOrder
extends RefCounted
## Which goes first at a gate, an arrival or a departure. An arrival goes first and every departure holds back for it
## (`Jumpgate.arrival_first`), unless a departure can no longer stop short of the plane at its speed and braking: that one
## finishes its jump first and the arrival opens after it, since holding it back would fly it into the forming vortex (a heavy
## freighter sent in at cruise when a late arrival is asked for). Reads the departing bodies; no state of its own.


## Whether a departure goes first at `gate` now: one of its `departures` (the gate's entries) closing on the plane in front of
## it that could not stop short of it when first seen so (`cannot_stop`). It counts while it still closes, for at most its time
## to the plane then plus its swallow (`commit_until` in its entry), so no arrival waits forever.
static func departure_first(gate: Jumpgate, departures: Array[Dictionary]) -> bool:
	var now: float = SimClock.now()
	var transits: VortexTransits = VortexTransits.for_node(gate)
	var rest: Vector3 = transits.rest_velocity() if transits != null else Vector3.ZERO
	for entry: Dictionary in departures:
		var node: Variant = entry["body"]
		if not is_instance_valid(node) or not (node is RigidBody3D):
			continue
		var body: RigidBody3D = node
		var local: Vector3 = gate.local_of(body.global_position)
		var closing: float = (gate.global_basis.inverse() * (body.linear_velocity - rest)).z
		if not entry.has("commit_until") and cannot_stop(-local.z, closing, capability_of(body)):
			var swallow: float = maxf(float(entry.get("swallow_s", 0.0)), Jumpgate.AI_SWALLOW_S)
			entry["commit_until"] = now - local.z / closing + swallow
		# In front as the gate last saw it (`z`): on the tick it crosses it still goes first, so the gate takes it through.
		if float(entry.get("z", local.z)) < 0.0 and closing > 0.0 and now < float(entry.get("commit_until", -INF)):
			return true
	return false


## Whether a ship `distance_m` short of the plane, closing on it at `closing_mps`, can no longer stop short of it with
## `capability` (`GateLineUp.stop_speed_mps`, its turn counted, at the planning margin). False without a capability.
static func cannot_stop(distance_m: float, closing_mps: float, capability: ShipCapability) -> bool:
	return capability != null and distance_m > 0.0 \
			and closing_mps > GateLineUp.stop_speed_mps(distance_m, capability) * StoppingDistance.PLAN_MARGIN


## The braking `body` has: a ship's from its spec, a capital's from its flight spec; null for any other body.
static func capability_of(body: Node) -> ShipCapability:
	var ship := body as Ship
	if ship != null and ship.spec != null:
		return ShipCapability.from_spec(ship.spec, ship.get_layout())
	var capital := body as CapitalShip
	if capital != null and capital.flight_spec != null and capital.layout != null:
		return ShipCapability.from_spec(capital.flight_spec, capital.layout)
	return null
