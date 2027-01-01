class_name LaunchClear
extends RefCounted
## The first seconds of a fighter under AI after its release: straight on along its release path, which the launch keeps clear of the
## station, then whatever its wing does. A flight whose lead has nowhere to go would else stop where it was let go, its wingmen circling
## among the drum's arms. An order given meanwhile is flown once it is clear; one that is moved elsewhere is done with it (`end`).

const ROUTE: String = "CLEAR OF THE LAUNCH BAYS"
## How far it flies straight on, m, and how fast at least, m/s.
const WAY_OUT_M: float = 900.0
const WAY_OUT_MPS: float = 90.0


## Sends `c`, just let go, on its way out; `rest` is the station's velocity (World). One with a route of its own flies that.
static func send(c: Combatant, world: WorldFrame, rest: Vector3) -> void:
	var pilot: AiPilot = _pilot_of(c)
	if pilot == null or c.is_player or (pilot.context.route != null and not is_out(pilot)):
		return
	var velocity: Vector3 = c.ship.linear_velocity - rest
	var route := Route.new()
	route.name = ROUTE
	route.pace = Route.PACE_NONE
	route.cruise_mps = maxf(velocity.length(), WAY_OUT_MPS)
	route.add(world.to_universe(c.ship.global_position + velocity.normalized() * WAY_OUT_M))
	BehaviourFollowPath.attach(pilot, route)


## `c` was moved away from the station: its way out is no longer flown, or it would turn back for its end.
static func end(c: Combatant) -> void:
	var pilot: AiPilot = _pilot_of(c)
	if pilot != null and is_out(pilot):
		pilot.context.route = null


## Whether the route `pilot` has is its way out.
static func is_out(pilot: AiPilot) -> bool:
	return pilot.context.route != null and pilot.context.route.name == ROUTE


static func _pilot_of(c: Combatant) -> AiPilot:
	return c.driver.brain as AiPilot if c != null and c.driver != null else null
