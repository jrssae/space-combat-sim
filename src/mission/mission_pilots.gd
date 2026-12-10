class_name MissionPilots
extends RefCounted
## What a mission tells the AI pilots of its ships, for `MissionStage`: objectives, routes to fly, a route's end to hold, and a
## pilot swapped for another and back. The stage finds each ship by name and hands it in with whether it is in play.

## A ship that holds its route's end (`hold_route_end`) is sent back once it is further than this from it, m; its way back
## is planned to take about `RETURN_S`, at no less than `RETURN_MIN_MPS`.
const HOLD_END_M: float = 500.0
const RETURN_S: float = 40.0
const RETURN_MIN_MPS: float = 15.0
## Taken so much further off that its way back asks for this many times its planned speed, it is sent again.
const REPLAN_FACTOR: float = 1.5

var world: WorldFrame = null
var player: Combatant = null
var system_id: StringName = &"local"
var seed_value: int = 0
var _routes: Callable = Callable()  # a scenario route by its name (`Main.scenario_route`)
var _own_pilots: Dictionary = {}  # an actor's key -> the pilot it flew before `pilot` gave it another
var _holds_end: Dictionary = {}  # an actor's key -> {cruise_mps: its own route's, back: its route back or null} (`hold_route_end`)


func _init(p_world: WorldFrame, routes: Callable, p_player: Combatant, p_system: StringName, p_seed: int) -> void:
	world = p_world
	_routes = routes
	player = p_player
	system_id = p_system
	seed_value = p_seed


## Forgets every held route's end and every swapped pilot (the stage's teardown).
func clear() -> void:
	_holds_end.clear()
	_own_pilots.clear()


## The snapshot's route for the ship `k` (`node` its body): its route's end and whether it has flown it, and a held end kept.
func refresh_route(snapshot: MissionWorld, k: String, combatant: Combatant, node: Node3D) -> void:
	var path: BehaviourFollowPath = path_of(combatant)
	if path != null:
		var route: Route = route_of(combatant)
		if route != null and route.count() > 0:
			snapshot.set_route(k, route.waypoint(route.count() - 1).position, path.phase == BehaviourFollowPath.Phase.DONE)
			if _holds_end.has(k):
				_hold_route_end(k, combatant, route, node, path.phase == BehaviourFollowPath.Phase.DONE)


## From now on the AI ship `ship_name` goes back to the end of the route it leads whenever it has flown it and is no longer
## there (a civilian chased off after arriving idled where the chase ended, kilometres from its goal). False, with an error,
## when there is no such AI ship in play.
func hold_route_end(ship_name: String, k: String, combatant: Combatant, in_play: bool) -> bool:
	if combatant == null or not in_play or path_of(combatant) == null:
		push_error("Mission: hold_route_end: no AI ship '%s' leading a route" % ship_name)
		return false
	var route: Route = route_of(combatant)
	_holds_end[k] = {"cruise_mps": route.cruise_mps if route != null else Route.DEFAULT_CRUISE_MPS, "back": null}
	return true


## Sends the AI ship `ship_name` on along the scenario's route `route_name` from its first waypoint (the escort's civilian flies
## its last leg only once the last wave has come). One that holds its route's end holds the new one's. False, with an error,
## when there is no such ship or route.
func fly_route(ship_name: String, k: String, combatant: Combatant, in_play: bool, route_name: String) -> bool:
	var pilot := combatant.driver.brain as AiPilot if combatant != null and in_play and combatant.driver != null else null
	var route := _routes.call(route_name) as Route if _routes.is_valid() else null
	if pilot == null or route == null or route.count() == 0:
		push_error("Mission: fly_route: no AI ship '%s' in play or no route '%s' in the scenario" % [ship_name, route_name])
		return false
	BehaviourFollowPath.attach(pilot, route)
	if _holds_end.has(k):
		_holds_end[k] = {"cruise_mps": route.cruise_mps, "back": null}
	return true


# One look at a ship that holds its route's end: once it has flown `route` and is off its end it is sent back, slower the
# nearer it is, so it stops inside `HOLD_END_M` instead of coasting past again; taken much further off on its way back (a
# raid chased it), it is sent again at the speed that distance asks for.
func _hold_route_end(k: String, combatant: Combatant, route: Route, node: Node3D, flown: bool) -> void:
	var hold: Dictionary = _holds_end[k]
	if not flown and route != hold["back"]:
		return  # still on its own route
	var end: UniversePos = route.waypoint(route.count() - 1).position
	var away_m: float = world.to_universe(node.global_position).distance_to(end)
	var cruise_mps: float = clampf(away_m / RETURN_S, RETURN_MIN_MPS, maxf(float(hold["cruise_mps"]), RETURN_MIN_MPS))
	if (flown and away_m <= HOLD_END_M) or (not flown and cruise_mps <= REPLAN_FACTOR * route.cruise_mps):
		return
	var back := Route.new()
	back.name = route.name
	back.pace = Route.PACE_NONE
	back.loop = false
	back.cruise_mps = cruise_mps
	back.add(end)
	hold["back"] = back
	BehaviourFollowPath.attach(combatant.driver.brain as AiPilot, back)


## A forced `arrived` finished the ship's route: its follow-path behaviour is told it is at the end.
func finish_route(combatant: Combatant) -> void:
	var path: BehaviourFollowPath = path_of(combatant) if combatant != null else null
	if path != null:
		path.index = maxi(path.waypoint_count() - 1, 0)
		path.phase = BehaviourFollowPath.Phase.DONE


## Sets the pilot objective of the AI ship `ship_name`: `target_name` ("none" or "" clears it). False, with an error, when
## there is no such AI ship in play.
func send(ship_name: String, combatant: Combatant, in_play: bool, target_name: String) -> bool:
	if combatant == null or not in_play:
		push_error("Mission: send: no ship '%s' in play" % ship_name)
		return false
	var pilot := combatant.driver.brain as AiPilot if combatant.driver != null else null
	if pilot == null:
		push_error("Mission: send: %s flies no AI pilot, so it takes no objective" % ship_name)
		return false
	var target: String = target_name.strip_edges()
	pilot.context.objective_name = "" if target.to_lower() == "none" else target
	return true


## Sends the AI ship `ship_name` along `points` (metres from the scenario's origin) at `cruise_mps`, waiting for the player when
## `paced`; a point may name a demo to show there (`Manoeuvres.NAMES`). "" or why not.
func fly(ship_name: String, combatant: Combatant, in_play: bool, points: Array, cruise_mps: float, paced: bool,
		demo: StringName = &"") -> String:
	var pilot := combatant.driver.brain as AiPilot if combatant != null and combatant.driver != null and in_play else null
	if pilot == null:
		return "no AI ship %s in play" % ship_name
	var route := Route.new()
	route.name = ship_name
	route.cruise_mps = cruise_mps
	route.loop = false
	route.pace = Route.PACE_PLAYER if paced else Route.PACE_NONE
	if paced and player != null and player.targetable != null:
		route.pace_id = player.targetable.get_instance_id()
	for i: int in points.size():
		var p: Vector3 = points[i]
		route.add(UniversePos.new(p.x, p.y, p.z, system_id), demo if i == points.size() - 1 else &"")
	if route.count() == 0:
		route.add(world.to_universe(combatant.ship.global_position), demo)  # where it is: the demo starts at once
	BehaviourFollowPath.attach(pilot, route)
	return ""


## Gives the AI ship `ship_name` a pilot of `profile` (`AiProfile.PATHS`), or with "" its own pilot back (the tutorial's
## instructor flies as a fighting wingman for a drill, then instructs again). "" or why not.
func pilot(ship_name: String, k: String, combatant: Combatant, in_play: bool, profile: String) -> String:
	if combatant == null or combatant.driver == null or not in_play:
		return "no AI ship %s in play" % ship_name
	if profile.is_empty():
		if _own_pilots.has(k):
			combatant.driver.brain = _own_pilots[k]
			_own_pilots.erase(k)
		return ""
	var made: Dictionary = BrainFactory.from_behaviour({"type": "ai", "profile": profile},
			world.to_universe(combatant.ship.global_position), hash([ship_name, seed_value, profile, _own_pilots.size()]))
	if not bool(made["ok"]):
		return String(made["error"])
	if not _own_pilots.has(k):
		_own_pilots[k] = combatant.driver.brain
	combatant.driver.brain = made["brain"]
	return ""


## The follow-path behaviour the ship's AI pilot flies, or null.
static func path_of(combatant: Combatant) -> BehaviourFollowPath:
	if combatant == null or combatant.driver == null:
		return null
	var pilot := combatant.driver.brain as AiPilot
	return pilot.behaviour(&"follow_path") as BehaviourFollowPath if pilot != null else null


## The route the ship's AI pilot flies, or null.
static func route_of(combatant: Combatant) -> Route:
	var pilot := combatant.driver.brain as AiPilot if combatant != null and combatant.driver != null else null
	return pilot.context.route if pilot != null else null
