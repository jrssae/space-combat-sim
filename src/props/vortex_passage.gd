class_name VortexPassage
extends RefCounted
## One body flying a jump vortex's funnel (M6-T22): what `VortexTransits` keeps for it from the mouth to the ring or back.

enum Kind { ARRIVAL, DEPARTURE }

var kind: Kind = Kind.ARRIVAL
var body: RigidBody3D = null
var vortex: JumpVortex = null
var scaler: TransitScale = null
## Its radius across its line of flight and its bounding radius, m, at its whole size.
var lateral_radius_m: float = 0.0
var bounding_radius_m: float = 0.0
## A capital's outline, which must stand inside the funnel whole; null for a craft small against any funnel.
var hull: VortexHull = null
## A departure ends this deep at the latest: a hull shrunk to the ring would touch the base there, m.
var end_m: float = INF
## Arriving: its offset across the mouth (the vortex's x and y, m), the velocity it leaves the funnel with (against the frame's
## rest), and whether it has come out of the ring yet (it waits through its vortex's opening flash).
var lateral: Vector2 = Vector2.ZERO
var exit_velocity_rel: Vector3 = Vector3.ZERO
var emerged: bool = false
## One of a fleet's hulls beside the opener, `lateral` across the mouth: flown straight down the funnel it would meet the flaring wall, so
## it closes on the axis as it shrinks.
var closes_in: bool = false
## Arriving behind others: how much longer than they it waits, s.
var after_s: float = 0.0
## Arriving to attack (`ArrivalFacing`), and coming out stern first: its nose is held then, though its helm would turn it round at once.
var fighting: bool = false
var stern_first: bool = false
## A departure's ring flash has started (it starts just before the ship reaches the ring).
var flashed: bool = false
## Its speed through the funnel, m/s, and the longest its passage may take before it is ended anyway, s.
var speed_mps: float = 0.0
## A passage flown in this many seconds whatever the ship's speed (the player's swallow into and burst out of a gate, M8-T29); 0:
## its own pace.
var burst_s: float = 0.0
var limit_s: float = 20.0
## Departing: called with the body once its nose touches the base.
var on_through: Callable = Callable()
## The AI driver held for the passage (null for the player's ship and a body without one), and what steers a departing one.
var driver: AiPilotDriver = null
var capability: ShipCapability = null
var age_s: float = 0.0
var tier_exempt_was: bool = false
var body_id: int = 0
## Bodies of the same funnel this one does not collide with while both pass.
var exempt: Array[RigidBody3D] = []


## Where it is drawn after a tick of `delta` s that starts with its middle at `local` in the vortex's frame, as far as its size asks:
## a big hull going in is as large as fits where the tick takes it, for the funnel narrows on the way.
func drawn_at(local: Vector3, delta: float) -> Vector3:
	return local + Vector3(0.0, 0.0, speed_mps * delta) if hull != null and kind == Kind.DEPARTURE else local


## Takes its ship over until `let_go`: out of the low-attention tier's reach, an AI pilot's hands off it. `waits`: it is not there yet for
## anybody (`VortexCover`), until it comes out of the ring.
func take_hold(waits: bool) -> void:
	body_id = body.get_instance_id()
	if &"tier_exempt" in body:  # a pooled ship or a capital
		tier_exempt_was = bool(body.get(&"tier_exempt"))
		body.set(&"tier_exempt", true)
	for child: Node in body.get_children():
		if child is AiPilotDriver and (child as AiPilotDriver).brain != null:
			driver = child as AiPilotDriver
	if driver != null:
		driver.in_passage = true
		if driver.combatant != null:
			driver.combatant.apply_commands(FlightCommand.new(), CombatCommand.new())
	if waits:
		VortexCover.hide(body)


func let_go() -> void:
	VortexCover.show(body_id)
	if is_instance_valid(body) and &"tier_exempt" in body:
		body.set(&"tier_exempt", tier_exempt_was)
	if driver != null and is_instance_valid(driver):
		driver.in_passage = false


## Whether its ship is out of play: gone, back in its pool, parked or destroyed, or its vortex is.
func is_over() -> bool:
	if not is_instance_valid(body) or not body.is_inside_tree() or not body.is_visible_in_tree() or not is_instance_valid(vortex):
		return true
	var damageable: Damageable = Damageable.of(body)
	return damageable != null and damageable.hull != null and damageable.hull.destroyed
