class_name ScenarioCast
extends RefCounted
## The ships and capitals the scenario places at load, and the lesson they may lead. Ships come from the pool; one that leads
## a `route` (the instructor) is paced to the player, and the HUD, status line and console `route` provider follow it. A
## respawn places the route leaders again, so the lesson restarts; wing ships and fighting ships stay in play (a downed
## wingman is replaced at the next wave).

## The ships the scenario places at load (`spawns`), from the pool; the route leaders are placed again on a respawn.
var scenario_ships: Array[Combatant] = []
## The ship leading a route (the instructor) and its follow-path behaviour; null when the scenario has none.
var instructor: Combatant = null
var instructor_path: BehaviourFollowPath = null
## The capital hulls the scenario's `capitals[]` parked, each tagged with its catalogue type in meta `line_up_type`.
var scenario_capitals: Array[CapitalBody] = []
## The scenario's `spawns`, `capitals`, `fleets`, `platforms` and `wings` entries, as the loader read them.
var spawns: Array[Dictionary] = []
var capitals: Array[Dictionary] = []
var fleets: Array[Dictionary] = []
var platforms: Array[Dictionary] = []
var wing_entries: Array[Dictionary] = []

var _services: GameServices
# By `scenario_ships` index: the brain each was given, to tell when the pool has reused the ship, and the spawn it came from.
var _scenario_brains: Array[PilotBrain] = []
var _scenario_entries: Array[Dictionary] = []


func _init(services: GameServices) -> void:
	_services = services


## Places the scenario's `spawns` from the pool, at load.
func spawn_ships() -> void:
	for entry: Dictionary in spawns:
		_place_spawn(entry)


## Lays the scenario's groups of platforms, each hull at its post.
func spawn_platforms() -> void:
	for group: Dictionary in platforms:
		PlatformMesh.spawn(_services.world, group["entry"], group["centre"])


## Parks the scenario's capital hulls at their places with the helm holding still (the ship line-up).
func spawn_capitals() -> void:
	var world: WorldFrame = _services.world
	var anchor := UniversePos.new(0.0, 0.0, 0.0, _services.system_id)
	var named: Dictionary = {}
	for entry: Dictionary in capitals:
		var type: StringName = entry["type"]
		var faction: StringName = entry["faction"]
		var label: String = String(entry["name"])
		if label.is_empty():
			label = ShipNames.pick(type, faction, int(named.get(type, 0)))
			named[type] = int(named.get(type, 0)) + 1
		if label.is_empty():
			label = ShipNames.free_name(type, faction, hash([_services.scenario_seed, "capital name", entry["offset"]]),
					ShipNames.names_in_play(_services.scene_root.get_tree()))
		if label.is_empty():
			label = ShipCatalog.entry_text(type, "name").to_upper()
		var at: UniversePos = anchor.plus_local(entry["offset"])
		var basis: Basis = ScenarioLoader.basis_facing(entry["forward"])
		var cap: CapitalShip = CapitalShip.create(type, faction, label, world.rest_velocity())
		if cap == null:
			push_warning("Main: capital %s could not be built" % type)
			continue
		world.spawn(cap, at, basis)
		if StringName(entry.get("helm", ScenarioLoader.HELM_HOLD)) != ScenarioLoader.HELM_FREE:
			cap.set_course(Vector3.ZERO, world.rest_velocity())  # held still; `helm: free` leaves it to its brain
		if not bool(entry.get("hangar", true)):  # a parked line-up ship carries no craft (full by default)
			if cap.hangar != null:
				cap.hangar.empty()
			var complement: CarrierComplement = CarrierComplement.of(cap)
			if complement != null:
				complement.empty()
			WarshipRacks.empty_of(cap)
		elif cap.hangar != null:
			var fighters: int = HangarRules.chance_fighters(type, hash([_services.scenario_seed, label, entry["offset"]])) \
					if entry["fighters"] is String else int(entry["fighters"])
			if fighters != FleetData.ALL_FIGHTERS:
				cap.hangar.wings.keep_fighters(fighters)
		WarshipRacks.allow(cap, int(entry.get("out_at_once", 0)))
		cap.set_meta(&"line_up_type", type)
		JumpCalls.tell(cap, entry.get("jump_call"))
		cap.targetable.transponder_on = bool(entry.get("transponder", false))
		cap.cutscene_death = bool(entry.get("cutscene_death", false))
		scenario_capitals.append(cap)


## A respawn restarts the lessons: the ships leading a route are placed again. Wing ships and fighting ships stay in play.
func restart_lessons() -> void:
	var restarted: Array[Dictionary] = []
	for i: int in range(scenario_ships.size() - 1, -1, -1):
		if String(_scenario_entries[i]["route"]).is_empty():
			continue
		var placed: Combatant = scenario_ships[i]
		if placed.driver != null and placed.driver.brain == _scenario_brains[i]:  # not reused by the pool
			_services.ships.release(placed)
		restarted.push_front(_scenario_entries[i])
		scenario_ships.remove_at(i)
		_scenario_brains.remove_at(i)
		_scenario_entries.remove_at(i)
	if restarted.is_empty():
		return
	instructor = null
	instructor_path = null
	for entry: Dictionary in restarted:
		_place_spawn(entry)


# Takes one spawn's ship from the pool and gives it its brain, route and wing.
func _place_spawn(entry: Dictionary) -> void:
	var ships: ShipPool = _services.ships
	var world: WorldFrame = _services.world
	var scenario_seed: int = _services.scenario_seed
	var type: StringName = entry["type"]
	var anchor: UniversePos = _services.spawn_position if StringName(entry["anchor"]) == &"player" \
			else UniversePos.new(0.0, 0.0, 0.0, _services.system_id)
	var ship_name: String = String(entry["name"])
	if ship_name.is_empty():
		ship_name = ships.next_name(ShipPool.ALLY_NAME_PREFIX, ShipPool.ALLY_FIRST_NUMBER) if type == ShipPool.ALLY_TYPE \
				else ships.name_for(type, hash([scenario_seed, "spawn name", entry["offset"]]))
	var made: Dictionary = BrainFactory.from_behaviour(entry["behaviour"], anchor, hash([ship_name, scenario_seed]))
	if not bool(made["ok"]):
		push_warning("Main: spawn %s: %s" % [ship_name, made["error"]])
		return
	var brain: PilotBrain = made["brain"]
	var path: BehaviourFollowPath = null
	var route: Route = _services.scenario_route(String(entry["route"]))
	if route != null and brain is AiPilot:
		route.pace_id = _services.combatant.targetable.get_instance_id() if route.pace == Route.PACE_PLAYER else 0
		path = BehaviourFollowPath.attach(brain as AiPilot, route)
	var forward: Vector3 = entry.get("forward", Vector3.ZERO)
	var basis: Basis = _services.spawn_basis if forward.is_zero_approx() else ScenarioLoader.basis_facing(forward)
	var placed: Combatant = ships.acquire(ship_name, anchor.plus_local(entry["offset"]), basis,
			(entry["velocity"] as Vector3) + world.rest_velocity(), brain, type)  # against the place
	if placed == null:
		return
	if placed.cargo_pods != null:
		placed.cargo_pods.set_count(int(entry.get("cargo_pods", -1)))  # the spawn's pods, all by default
	placed.damageable.invulnerable = bool(entry["invulnerable"])
	if float(entry.get("beacon_m", 0.0)) > 0.0:  # a ship the mission is about is heard, and picked, from farther than its kind
		placed.targetable.broadcast_range_m = float(entry["beacon_m"])
	if bool(entry.get("home_set", false)):
		placed.home = entry["home"]  # the scenario's own word, even "none": no wing or launch changes it
		placed.home_assigned = true
		HomeLivery.paint(placed, String(placed.home), ship_name)  # a crew shuttle wears its home's colors
	scenario_ships.append(placed)
	_scenario_brains.append(brain)
	_scenario_entries.append(entry)
	if not String(entry.get("wing", "")).is_empty():
		_services.wings.join(String(entry["wing"]), placed)  # says so itself when the wing cannot take it
	if path != null and instructor == null and not ShipCatalog.is_civilian(type):  # a civilian's route is not a lesson
		instructor = placed
		instructor_path = path


## Whether an AI ship leads the player's wing (the dogfight's ALPHA), so the player leads none of its own.
func ai_leads_player_wing() -> bool:
	for d: Dictionary in wing_entries:
		if String(d["name"]).to_lower() == Wing.DEFAULT_NAME.to_lower() and String(d["leader"]) != "player":
			return true
	return false


## Whether a ship is leading a route right now (a pooled ship reused for something else is not).
func route_active() -> bool:
	if instructor_path == null or instructor == null or not instructor.damageable.is_active() or instructor.driver == null:
		return false
	var pilot := instructor.driver.brain as AiPilot
	return pilot != null and pilot.behaviour(&"follow_path") == instructor_path
