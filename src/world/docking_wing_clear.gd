class_name DockingWingClear
extends RefCounted
## The player's wing while the player docks: once the autopilot has the player's ship its wingmen break off, stop following it
## toward the bay and fly on their last order (`Wing.away_order`), each with a stand-off beside the bow to go to (under a hold-fire
## order it holds there; under any other it fights what comes and waits there otherwise), until the player is launched again
## or its docking is called off.

## The route a wingman flies to its stand-off while the player docks.
const STAND_OFF_ROUTE: String = "STANDING OFF"

var _services: GameServices = null
var _tuning: DockingTuning = null
var _lane: DockingLane = null
# The stand-off route each wingman was given while the player docks, by the wingman's instance id.
var _stand_offs: Dictionary = {}


func _init(services: GameServices, tuning: DockingTuning, lane: DockingLane) -> void:
	_services = services
	_tuning = tuning
	_lane = lane


## The autopilot has the player's ship (its visit is listed already): its wingmen break off.
func break_wing_off() -> void:
	var wing: Wing = _own_wing()
	if wing == null:
		return
	wing.leader_away = true
	_services.wings.refresh(wing)
	keep_wing_clear(_lane.station(), true)


## Each wingman that is not docking itself gets its stand-off while the player docks (`player_docking`).
func keep_wing_clear(s: Station, player_docking: bool) -> void:
	var wing: Wing = _own_wing()
	if s == null or _lane.plan == null or wing == null or not wing.leader_away or not player_docking:
		return
	for member: Combatant in wing.members():
		var pilot: AiPilot = member.driver.brain as AiPilot if member.driver != null else null
		if pilot == null or not wing.dock_status(member).is_empty():
			continue  # docking itself: it keeps doing that
		var key: int = member.get_instance_id()
		if _stand_offs.has(key) and pilot.context.route == _stand_offs[key]:
			continue
		var route := Route.new()
		route.name = STAND_OFF_ROUTE
		route.pace = Route.PACE_NONE
		route.cruise_mps = _tuning.stand_cruise_mps
		route.yield_to_attack = not wing.holds_fire()
		route.add(_services.world.to_universe(s.global_transform * _stand_off_point(s, member, wing.slot_of(member))), &"", 1.0e9)
		BehaviourFollowPath.attach(pilot, route)
		_stand_offs[key] = route


## The player is launched again, or its docking was called off: the wingmen leave their stand-offs and rejoin it under the
## wing's order, as before.
func call_wing_back() -> void:
	var wing: Wing = _own_wing()
	if wing != null:
		wing.leader_away = false
	for member: Combatant in (wing.members() if wing != null else ([] as Array[Combatant])):
		var pilot: AiPilot = member.driver.brain as AiPilot if member.driver != null else null
		var key: int = member.get_instance_id()
		if pilot != null and _stand_offs.has(key) and pilot.context.route == _stand_offs[key]:
			pilot.context.route = null
	_stand_offs.clear()
	if wing != null:
		_services.wings.refresh(wing)


# The player's wing when the player leads it, or null.
func _own_wing() -> Wing:
	var wing: Wing = _services.wings.player_wing() if _services != null and _services.wings != null else null
	return wing if wing != null and wing.leader == _services.combatant else null


# A wingman's stand-off in the station's frame: on its own side of the docking lane, below it and off the mouth.
func _stand_off_point(s: Station, member: Combatant, slot: int) -> Vector3:
	var plan: DockingPlan = _lane.plan
	var axis: Vector3 = _lane.axis()
	var side: Vector3 = axis.cross(Vector3.UP).normalized()
	var local: Vector3 = s.global_transform.affine_inverse() * member.ship.global_position
	var offset: float = (local - plan.mouth).dot(side)
	if absf(offset) < 1.0:
		offset = 1.0 if slot % 2 == 0 else -1.0  # on the lane's line: the slots part to both sides
	return plan.mouth - axis * _tuning.stand_out_m \
			+ side * signf(offset) * (_tuning.stand_side_m + _tuning.stand_spacing_m * float(maxi(slot - 1, 0))) \
			+ _lane.below() * _tuning.stand_below_m
