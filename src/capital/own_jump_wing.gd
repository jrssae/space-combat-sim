class_name OwnJumpWing
extends RefCounted
## The fighters that go through the player's own jump point behind the ship and come out with it (`OwnJumpPoint`): hidden and
## touching nothing in between, always their hangar's.

## They wait behind the funnel this far apart, m.
const PARK_SPACING_M: float = 100.0

## The fighters away now.
var away: Array[Ship] = []

var _kept: Dictionary = {}  # ship -> {layer, mask}


## Takes `craft`, through `point`, out of sight. With none the jump was cut off with it in the funnel: it stays, off its way out.
func take(craft: Ship, point: JumpVortex) -> void:
	if away.has(craft) or not is_instance_valid(craft) or JumpCapability.is_destroyed(craft):
		return
	if point == null:
		var pilot: AiPilot = Jumpgate.pilot_of(craft).brain as AiPilot if Jumpgate.pilot_of(craft) != null else null
		if pilot != null:
			pilot.context.route = null
		return
	_kept[craft] = {"layer": craft.collision_layer, "mask": craft.collision_mask}
	craft.collision_layer = 0
	craft.collision_mask = 0
	var driver: AiPilotDriver = Jumpgate.pilot_of(craft)
	if driver != null:
		driver.in_passage = true  # nobody flies it meanwhile
		if driver.brain is AiPilot:
			(driver.brain as AiPilot).context.route = null
			(driver.brain as AiPilot).context.clear_wing()
	craft.set_flight_command(FlightCommand.new())
	craft.set_combat_command(CombatCommand.new())
	craft.reset_to(Transform3D(craft.global_basis, point.true_frame()
			* Vector3(PARK_SPACING_M * float(away.size() + 1), 0.0, JumpgateHost.PARK_BEHIND_M)))
	craft.linear_velocity = WorldFrame.of(point).rest_velocity()
	craft.visible = false
	away.append(craft)


## To black: of `crew`, `carrier`'s, one in the funnel of `point` goes along and one outside stays; `near_too` takes those that would have made it.
func take_rest(crew: Array[Combatant], carrier: CapitalShip, point: JumpVortex, near_too: bool) -> void:
	var transits: VortexTransits = VortexTransits.for_node(point)
	for c: Combatant in crew:
		var comes: bool = transits.is_passing(c.ship) or (near_too and GateWingJump.run_s(c.ship, point.true_frame().origin,
				WorldFrame.of(point).rest_velocity()) <= GateJump.FOLLOW_WINDOW_S)
		CarrierJumps.attach(WorldFrame.of(point)).cancel_departure(c.ship)
		if comes:
			transits.cancel(c.ship)
			carrier.hangar.turn_back(c.ship.get_instance_id())
			take(c.ship, point)
		else:
			point.let_off(c.ship)


## Brings them all out of `point` round their ship, at `velocity` (World).
func bring_out(point: JumpVortex, velocity: Vector3) -> void:
	var transits: VortexTransits = VortexTransits.for_node(point)
	for k: int in away.size():
		if not is_instance_valid(away[k]):
			continue
		var xform: Transform3D = CarrierJumps.ride_transform(point, k, away[k])
		_restore(away[k], xform, velocity)
		transits.begin_arrival(away[k], point, xform.origin, velocity, true)
	away.clear()
	_kept.clear()


## The jump is off: they are back in sight in front of `point`.
func put_back(point: JumpVortex) -> void:
	for k: int in away.size():
		if is_instance_valid(away[k]) and is_instance_valid(point):
			_restore(away[k], CarrierJumps.ride_transform(point, k, away[k]), WorldFrame.of(point).rest_velocity())
	away.clear()
	_kept.clear()


func _restore(craft: Ship, xform: Transform3D, velocity: Vector3) -> void:
	craft.collision_layer = int(_kept[craft]["layer"])
	craft.collision_mask = int(_kept[craft]["mask"])
	craft.reset_to(xform)
	craft.linear_velocity = velocity
	craft.visible = true
	craft.reset_physics_interpolation()
	var driver: AiPilotDriver = Jumpgate.pilot_of(craft)
	if driver != null:
		driver.in_passage = false
