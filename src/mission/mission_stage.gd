class_name MissionStage
extends RefCounted
## The game side of a mission (architecture §18 D51): what `MissionApi` and the triggers need of `Main`'s nodes. It knows actors
## by name (the player, the scenario's buoys and every pooled ship the pool hands out), refreshes the `MissionWorld` snapshot for
## the names the live triggers watch, spawns from the pools, sends pilots at objectives, and carries out forced triggers.
##
## Name lookups are dictionary reads kept up to date by `ShipPool.acquired`, never scans over every ship, so a tick's cost
## follows the live triggers, not the number of ships (D52).
##
## Arrivals and departures are `MissionArrivals`' (pools, D50); the AI pilots' orders and routes are `MissionPilots`'.

## How a spawned ship arrives: in place, out of an open jump point (a stand-alone vortex sized for it, `JumpPointPool`, Q12
## revised) or out of the scene's jumpgate (M6-T14: blue vortex, once it is open); either way it comes out of the funnel's black ring
## in a flash, shrunk, and grows to its whole size by the mouth (M6-T22, `VortexTransits`).
const ARRIVALS: Array[StringName] = [&"none", &"jump", &"gate"]
## Which way a `jump` arrival comes (M6-T23, `JumpCapability`): only a jump-capable ship opens its own point (`own`, the
## default); any other comes `via` the gate or behind a carrier (`CarrierJumps`: a strike carrier opens the point and it comes
## out with it). `arrival: "gate"` is the same as `via: "gate"`.
const VIA_OWN: StringName = &""
const VIA_GATE: StringName = &"gate"
const VIA_CARRIER: StringName = &"carrier"
const VIAS: Array[StringName] = [VIA_OWN, VIA_GATE, VIA_CARRIER]
## A ship that holds its route's end is sent back once it is further than this from it, m (`MissionPilots`).
const HOLD_END_M: float = MissionPilots.HOLD_END_M
# The parts below forward to `_parts`, which the helpers share.
var world: WorldFrame:
	get: return _parts.world
	set(value): _parts.world = value
var ships: ShipPool:
	get: return _parts.ships
	set(value): _parts.ships = value
var wings: WingDirector:
	get: return _parts.wings
	set(value): _parts.wings = value
var player: Combatant:
	get: return _parts.player
	set(value): _parts.player = value
var jumps: JumpPointPool:
	get: return _parts.jumps
	set(value): _parts.jumps = value
## The scene's jumpgates; null in a stage without a `Main`.
var gates: JumpgateHost:
	get: return _parts.gates
	set(value): _parts.gates = value
## Plays the mission's cinematics (D55).
var camera_rig: CameraRig = null
## Cobra-bay launches (M7-T08); null in a stage without a `Main`.
var launches: LaunchDirector = null
var system_id: StringName:
	get: return _parts.system_id
	set(value): _parts.system_id = value
## Mixed into spawned pilots' brain seeds (the scenario's seed: the same seed flies the same mission).
var seed_value: int:
	get: return _parts.seed_value
	set(value): _parts.seed_value = value

## The names (lower case) of the ships and buoys the scenario places, the player among them: what a checkpoint keeps.
var cast := PackedStringArray()
## The run's counted numbers (`MissionApi.fact`, M8 D79).
var facts: MissionFacts = null
var _services: GameServices = null
var _actors: Dictionary = {}  # MissionWorld.key -> Combatant, NavBuoy or a raid's named carrier (CapitalBody)
var _carrier_fates: Dictionary = {}  # a carrier's key -> true once it left play whole, false once destroyed
var _parts: MissionStageParts = MissionStageParts.new()
var _arrivals: MissionArrivals = null
var _pilots: MissionPilots = null


func _init() -> void:
	_arrivals = MissionArrivals.new(_parts, register, register_carrier)
	_pilots = MissionPilots.new(_parts)


## Wires the stage to the services' nodes and learns the actors already in play.
func setup(services: GameServices, p_jumps: JumpPointPool) -> void:
	world = services.world
	ships = services.ships
	wings = services.wings
	player = services.combatant
	jumps = p_jumps
	gates = services.gates
	camera_rig = services.camera_rig
	launches = services.launches
	system_id = services.world.origin.system_id
	seed_value = services.scenario_seed
	_parts.routes = services.scenario_route
	_services = services
	facts = MissionFacts.new()
	facts.setup(services)
	if player != null:
		_actors["player"] = player
	var station: Station = services.far_props.station if services.far_props != null else null
	if station != null:
		_actors[MissionWorld.key(Station.DISPLAY_NAME)] = station  # an objective may lead to it
	for buoy: NavBuoy in services.buoys:
		_actors[MissionWorld.key(buoy.display_name)] = buoy
	if gates != null:
		for gate: Jumpgate in gates.gates:
			_actors[MissionWorld.key(gate.display_name)] = gate  # a waypoint and a place to fly to (M8 D79)
	for combatant: Combatant in ships.alive():
		register(combatant)
	for k: String in _actors:
		if _actors[k] is Combatant or _actors[k] is NavBuoy:
			cast.append(k)
	if not ships.acquired.is_connected(register):
		ships.acquired.connect(register)


## Drops the links into the scene (the runner leaves the tree).
func teardown() -> void:
	if ships != null and is_instance_valid(ships) and ships.acquired.is_connected(register):
		ships.acquired.disconnect(register)
	_actors.clear()
	_carrier_fates.clear()
	if _pilots != null:
		_pilots.clear()
	camera_rig = null
	_services = null


## Knows `combatant` by the name it flies under now, and keeps it out of the low-attention tier: a parked tier body would read
## as gone to the triggers (a civilian 15 km ahead of the player failed the escort).
func register(combatant: Combatant) -> void:
	if combatant != null and not combatant.display_name.is_empty():
		_actors[MissionWorld.key(combatant.display_name)] = combatant
		if combatant.ship != null:
			combatant.ship.tier_exempt = true


## Updates the snapshot for `names` (lower case): position, alive and route. One unit of work each.
func refresh(snapshot: MissionWorld, names: PackedStringArray) -> void:
	if facts != null:
		facts.refresh(snapshot)
		var capitals: int = 0
		for k: String in _actors:
			capitals += 1 if _actors[k] is CapitalBody and _node_of(k) != null else 0
		snapshot.set_fact(&"capitals_in_play", float(capitals))
	var selected: int = _selected_id()
	for actor: String in names:
		snapshot.work += 1
		var k: String = MissionWorld.key(actor)
		var node: Node3D = _node_of(k)
		snapshot.set_targeted(k, selected != 0 and node != null and target_id(k) == selected)
		if node == null:
			# A name the stage knows was in play once (load, a pool hand-out): gone, not "not arrived yet".
			if _carrier_left(k):
				snapshot.set_left(k)
			elif _actors.has(k):
				snapshot.set_gone(k)
			else:
				snapshot.set_alive(k, false)
			continue
		snapshot.set_actor(k, world.to_universe(node.global_position))
		_pilots.refresh_route(snapshot, k, _actors[k] as Combatant, node)


## A forced trigger moved `actor` to `at`: placed there, velocity and spin kept. A ship goes through `Ship.reset_to`, as D51
## says, so its tank is refilled and its assist starts afresh as well.
func place(actor: String, at: UniversePos) -> void:
	var node: Node3D = _node_of(MissionWorld.key(actor))
	if node == null or node is Station:
		return
	if node == world.focus:
		world.return_home()  # the player's mission places are measured on the home rail (M7-T71)
	var local: Vector3 = world.universe_to_local(at)
	var ship := node as Ship
	if ship != null:
		var velocity: Vector3 = ship.linear_velocity
		var spin: Vector3 = ship.angular_velocity
		ship.reset_to(Transform3D(ship.global_basis, local))
		ship.linear_velocity = velocity
		ship.angular_velocity = spin
		return
	node.global_position = local
	node.reset_physics_interpolation()


## A forced `destroyed` took `actor` out of play: a pooled ship leaves its wing and goes back to its pool, a buoy is hidden; no
## explosion, no kill credit. The player is never removed this way.
func release(actor: String) -> void:
	var k: String = MissionWorld.key(actor)
	if _node_of(k) == null:
		return
	var thing: Object = _actors[k]
	if thing == player:
		push_warning("Mission: a skip cannot destroy the player")
	elif thing is Combatant:
		var led: Array[Wing] = _leave_wings(thing as Combatant)
		ships.release(thing as Combatant)
		for wing: Wing in led:
			wings.refresh(wing)  # the next member takes the lead from the parked ship
	elif thing is NavBuoy:
		(thing as NavBuoy).set_destroyed(true)
	elif thing is CapitalBody:
		_carrier_fates[k] = true  # taken out whole: a skip earns no kill
		CarrierJumps.attach(world).dismiss(thing as CapitalBody)


## From now on the AI ship `ship_name` goes back to the end of the route it leads whenever it has flown it and is no longer
## there. False, with an error, when there is no such AI ship in play.
func hold_route_end(ship_name: String) -> bool:
	var k: String = MissionWorld.key(ship_name)
	return _pilots.hold_route_end(ship_name, k, _actors.get(k) as Combatant, _node_of(k) != null)


## Sends the AI ship `ship_name` on along the scenario's route `route_name` from its first waypoint. False, with an error,
## when there is no such ship or route.
func fly_route(ship_name: String, route_name: String) -> bool:
	var k: String = MissionWorld.key(ship_name)
	return _pilots.fly_route(ship_name, k, _actors.get(k) as Combatant, _node_of(k) != null, route_name)


## A forced `arrived` finished `actor`'s route: its follow-path behaviour is told it is at the end.
func finish_route(actor: String) -> void:
	_pilots.finish_route(_actors.get(MissionWorld.key(actor)) as Combatant)


## Takes a ship from its pool for a parsed spawn (`ScenarioLoader.parse_spawn` plus `arrival` and `invulnerable`). Null, with
## an error, when its pool is spent or its brain cannot be built.
func spawn(entry: Dictionary) -> Combatant:
	return _arrivals.spawn(entry)


## A spawn that comes out of the gate (`arrival: "gate"`) once its vortex is open. Returns the name it will fly under, or ""
## with an error.
func spawn_through_gate(entry: Dictionary) -> String:
	return _arrivals.spawn_through_gate(entry, func(placed: Combatant) -> void: register(placed))


## Sends the AI ship `ship_name` out through the gate, or a held departure point; once through it leaves play as a forced
## `destroyed` does. False, with an error, when there is no such ship or no way out.
func depart(ship_name: String) -> bool:
	var k: String = MissionWorld.key(ship_name)
	return _arrivals.depart(ship_name, _actors.get(k) as Combatant, _node_of(k) != null,
			func(_ship: Node3D) -> void: release(ship_name))


## Sets the pilot objective of the AI ship `ship_name` (D39): `target_name` ("none" or "" clears it). False, with an error, when
## there is no such AI ship in play.
func send(ship_name: String, target_name: String) -> bool:
	var k: String = MissionWorld.key(ship_name)
	return _pilots.send(ship_name, _actors.get(k) as Combatant, _node_of(k) != null, target_name)


## Starts the player's launch from wing `wing`'s door `door`, wingmen on the arm's other racks (M7-T08); "" or why not.
func launch_from(wing: String, door: int) -> String:
	if launches == null or not is_instance_valid(launches):
		return "no launch director in this scene"
	return launches.launch_player(wing, door)


## Sends `count` raiders at the station, its wings scrambled when `scramble` (M7-T10); "" or why not.
func raid_station(count: int, scramble: bool) -> String:
	var traffic: StationTraffic = launches.services.traffic if launches != null and is_instance_valid(launches) and launches.services != null else null
	if traffic == null:
		return "no station traffic in this scene"
	return traffic.raid(count, scramble)


## Lays a minefield from a mission's entry (M10-T15): its `anchor` ("origin" or "player") and `at` metres from it, the rest the
## `MineFieldPlan` entry; "" or why not.
func lay_minefield(entry: Dictionary) -> String:
	if world == null:
		return "no world in this scene"
	var plan_entry: Dictionary = entry.duplicate()
	plan_entry["centre"] = [0, 0, 0]
	var problem: String = MineFieldPlan.problem(plan_entry)
	if not problem.is_empty():
		return problem
	var where: Variant = plan_entry.get("at", [0, 0, 0])
	if not (where is Array) or (where as Array).size() != 3:
		return "at must be [x, y, z]"
	var anchor := UniversePos.new(0.0, 0.0, 0.0, system_id)
	if str(entry.get("anchor", "origin")) == "player" and player != null and player.ship != null:
		anchor = world.to_universe(player.ship.global_position)
	var at: UniversePos = anchor.plus_local(Vector3(float(where[0]), float(where[1]), float(where[2])))
	var made: MineFieldPlan = MineFieldPlan.place(plan_entry)
	var field: MineField = MineField.spawn_in(world, at, true)
	field.build(made.rows)
	return ""


## The player is still on its rack or rail.
func launching() -> bool:
	return launches != null and is_instance_valid(launches) and launches.locks_controls()


## Starts the squadron-launch cinematic from wing `wing`'s arm, the player last from door `door` (M8-T03; empty and 0 for the
## data's); "" or why not.
func launch_squadron(wing: String = "", door: int = 0, flights: int = 0) -> String:
	if launches == null or not is_instance_valid(launches):
		return "no launch director in this scene"
	return launches.launch_squadron(wing, door, flights)


## Plays the station tour's stop `stop` ("" for the whole tour, M7-T12), with or without its caption; "" or why not.
func tour(stop: String, captions: bool = true) -> String:
	if _services == null or _services.tours == null:
		return "no tour in this scene"
	_services.tours.captions = captions
	return _services.tours.start(stop)


func touring() -> bool:
	return _services != null and _services.tours != null and _services.tours.playing


func stop_tour() -> void:
	if touring():
		_services.tours.stop()


## Keeps the station's run of civilians going between the gate and the bays, or lets it run out (M7-T56); "" or why not.
func traffic(on: bool) -> String:
	if _services == null or _services.traffic == null or not _services.traffic.lanes_ready():
		return "no station traffic in this scene"
	_services.traffic.auto_forced = true
	_services.traffic.auto = on
	return ""


## Launches `count` more Starfuries of the station's wing `wing` from its Cobra arm (the places not flown, at most); "" or why not.
func scramble(wing: String, count: int) -> String:
	if _services == null or _services.traffic == null:
		return "no station traffic in this scene"
	return _services.traffic.scramble(wing, count)


## Sends the AI ship `ship_name` along `points` (metres from the scenario's origin) at `cruise_mps`, waiting for the player when
## `paced`; a point may name a demo to show there. "" or why not.
func fly(ship_name: String, points: Array, cruise_mps: float, paced: bool, demo: StringName = &"") -> String:
	var k: String = MissionWorld.key(ship_name)
	return _pilots.fly(ship_name, _actors.get(k) as Combatant, _node_of(k) != null, points, cruise_mps, paced, demo)


## The place `ahead_m` out of the scene's jumpgate along the way its arrivals fly, or null with no gate.
func gate_point(ahead_m: float) -> UniversePos:
	var gate: Jumpgate = gates.gate() if gates != null else null
	if gate == null:
		return null
	return world.to_universe(gate.global_position + (gate.global_basis * gate.arrival_forward).normalized() * ahead_m)


## Gives the AI ship `ship_name` a pilot of `profile` (`AiProfile.PATHS`), or with "" its own pilot back. "" or why not.
func pilot(ship_name: String, profile: String) -> String:
	var k: String = MissionWorld.key(ship_name)
	return _pilots.pilot(ship_name, k, _actors.get(k) as Combatant, _node_of(k) != null, profile)


## Puts the AI ship `ship_name` in the player's flight (a free slot of it), or takes it out again; "" or why not.
func join_flight(ship_name: String, join: bool) -> String:
	var k: String = MissionWorld.key(ship_name)
	var combatant := _actors.get(k) as Combatant
	var flight: Wing = wings.player_wing() if wings != null else null
	if combatant == null or _node_of(k) == null:
		return "no ship %s in play" % ship_name
	if flight == null:
		return "the player leads no flight"
	if not join:
		wings.remove_member(flight, combatant)
		wings.refresh(flight)
		return ""
	if flight.slot_of(combatant) > 0:
		return ""
	return "" if wings.join(flight.name, combatant) == flight else "%s could not join %s" % [ship_name, flight.name]


## Puts the ship `ship_name` at `at`, nose along `facing`, at rest against the station's frame: a cut between scenes, for use
## as a cinematic ends or with the controls held (M8-T33: the tutorial's lessons start at rest in clear space). A shot still
## filming the player is ended, since it would follow the ship across the cut. "" or why not.
func put(ship_name: String, at: UniversePos, facing: Vector3) -> String:
	var k: String = MissionWorld.key(ship_name)
	var ship := _node_of(k) as Ship
	if ship == null:
		return "no ship %s in play" % ship_name
	if ship == world.focus:
		world.return_home()
		if camera_rig != null and camera_rig.playing_shot() != null:
			camera_rig.stop_shot()
		if launches != null and is_instance_valid(launches):
			launches.skip()  # a launch's burn would carry the ship on from where it is put
	var up: Vector3 = Vector3.UP if absf(facing.normalized().dot(Vector3.UP)) < 0.99 else Vector3.BACK
	ship.reset_to(Transform3D(Basis.looking_at(facing, up), world.universe_to_local(at)))
	return ""


## Selects the actor `actor` as the player's target (a skipped `targeted` trigger).
func select(actor: String) -> void:
	if player != null and player.ship != null and player.ship.targeting != null and _node_of(MissionWorld.key(actor)) != null:
		player.ship.targeting.select_by_name(actor.to_upper())


## The name of the player's selected target, "" for none.
func player_target() -> String:
	var targeting: TargetingController = player.ship.targeting if player != null and player.ship != null else null
	return targeting.selected_name() if targeting != null and _selected_id() != 0 else ""


func _selected_id() -> int:
	var targeting: TargetingController = player.ship.targeting if player != null and player.ship != null \
			and is_instance_valid(player.ship) else null
	return targeting.selected_id() if targeting != null else 0


## Sends an AI craft to a ship's docking collar (M10-T53, `ShipDocks.dock_ship`). False, with an error, when it cannot go.
func dock_at(craft_name: String, ship_name: String, port_name: String) -> bool:
	var why: String = _services.ship_docks.dock_ship(craft_name, ship_name, port_name) if _services != null and _services.ship_docks != null \
			else "no docks in this scene"
	if not why.is_empty():
		push_error("Mission: dock_at %s: %s" % [craft_name, why])
	return why.is_empty()


## Sends a craft mated on a ship's collar on its way (M10-T53). False, with an error, when it is not docked.
func undock(craft_name: String) -> bool:
	var why: String = _services.ship_docks.undock_ship(craft_name) if _services != null and _services.ship_docks != null \
			else "no docks in this scene"
	if not why.is_empty():
		push_error("Mission: undock %s: %s" % [craft_name, why])
	return why.is_empty()


## Control's docking offer is the mission's to say: the HUD line stays off (M8-T06).
func own_dock_offer() -> void:
	if _services != null and _services.docking != null:
		_services.docking.offer_line = false


## Jumps the player's launch to the hand-off (a skipped step).
func skip_launch() -> void:
	if launches != null and is_instance_valid(launches):
		launches.skip()


## Plays `shot` on the camera rig (D55): its actors are found by name every frame, its origin points from the scenario's origin.
func play_cinematic(shot: CinematicShot) -> void:
	if camera_rig != null and is_instance_valid(camera_rig):
		camera_rig.play_shot(shot, actor_pose, origin_to_local)


## `shot` is still on screen.
func cinematic_playing(shot: CinematicShot) -> bool:
	return camera_rig != null and is_instance_valid(camera_rig) and camera_rig.playing_shot() == shot


## Cuts `shot` if it is still on screen.
func stop_cinematic(shot: CinematicShot) -> void:
	if cinematic_playing(shot):
		camera_rig.stop_shot()


## The pose the renderer draws `actor` at this frame, World-local, or null when it is not in play (a shot's actor points).
func actor_pose(actor: String) -> Variant:
	var node: Node3D = _node_of(MissionWorld.key(actor))
	return node.get_global_transform_interpolated() if node != null else null


## The World-local position of a point `offset` metres (64-bit) from the scenario's origin (a shot's origin points).
func origin_to_local(offset: PackedFloat64Array) -> Vector3:
	return world.universe_to_local(UniversePos.new(offset[0], offset[1], offset[2], system_id))


## The World-local position of the actor `actor` this frame, or null when it is not in play (the HUD's waypoint).
func local_position(actor: String) -> Variant:
	var node: Node3D = _node_of(MissionWorld.key(actor))
	return node.global_position if node != null else null


## Where the actor `actor` is and how it is turned, World-local, or null when it is not in play.
func pose_of(actor: String) -> Variant:
	var node: Node3D = _node_of(MissionWorld.key(actor))
	return node.global_transform if node != null else null


## Whether an autopilot has the ship `actor` now: the player's (`GameServices.autopilot_has_ship`, a launch's burn), or a docking's.
func on_autopilot(actor: String) -> bool:
	if _services == null:
		return false
	if MissionWorld.key(actor) == "player":
		return _services.autopilot_has_ship() or (launches != null and launches.flies_player())
	var c: Combatant = combatant_of(actor)
	return c != null and _services.docking != null and _services.docking.visit_of(c.display_name) != null


## The ship `actor`, in play or not; null for a name that is no ship.
func combatant_of(actor: String) -> Combatant:
	return _actors.get(MissionWorld.key(actor)) as Combatant


## How far the ship `actor` is from being lost (`ShipLife`), 0..1, for the HUD's bar (M7-T54); 0 once it is lost or out of play.
func hull_fraction(actor: String) -> float:
	var k: String = MissionWorld.key(actor)
	var c := _actors.get(k) as Combatant
	if c == null or _node_of(k) == null:
		return 0.0
	var life: ShipLife = ShipLife.of(c.ship.flown_body())
	return life.share if life != null else 0.0


## The hold of the mining ship `actor` (`CapitalPoses.hold_room`), its middle a place in the universe; {} for a ship with none.
func hold_of(actor: String) -> Dictionary:
	var node: Node3D = _node_of(MissionWorld.key(actor))
	var cap := ((node as Ship).flown_body() if node is Ship else node) as CapitalShip
	var room: Dictionary = cap.poses.hold_room() if cap != null and cap.poses != null else {}
	if not room.is_empty():
		room["at"] = cap.world.to_universe(room["at"])
	return room


## Whether the capital named `ship_name` dies as in a cutscene (`CapitalShip.cutscene_death`), a scenario's or a fleet's too, which are no
## actors. False when none in play has the name.
func set_cutscene_death(ship_name: String, on: bool) -> bool:
	var found: bool = false
	for node: Node in world.get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var cap := node as CapitalShip
		if cap != null and not cap.damageable.hull.destroyed and MissionWorld.key(cap.targetable.display_name) == MissionWorld.key(ship_name):
			cap.cutscene_death = on
			found = true
	return found


## The `Targetable` id of the actor `actor` (its radar contact), or 0 when it is not in play or has no marker (M5-T25).
func target_id(actor: String) -> int:
	var node: Node3D = _node_of(MissionWorld.key(actor))
	var marker := node.get_node_or_null(^"Targetable") as Targetable if node != null else null
	return marker.get_instance_id() if marker != null else 0


## A raid's carrier is an actor under the name its raid gives it (M8-T08), so an objective can ask for it destroyed.
func register_carrier(run: CarrierRun) -> void:
	var cap: CapitalBody = run.carrier
	var k: String = MissionWorld.key(cap.targetable.display_name) if is_instance_valid(cap) else ""
	if k.is_empty() or str(run.options.get("name", "")).is_empty() or (_actors.get(k) == cap and not _carrier_fates.has(k)):
		return
	_actors[k] = cap
	_carrier_fates.erase(k)


# Whether the carrier `k` left play whole (it jumped out, or went through a gate) instead of being destroyed or left a hulk
# (a kill too). Its fate is kept from the first look: its pool restores a destroyed hull for a later raid.
func _carrier_left(k: String) -> bool:
	var cap := _actors.get(k) as CapitalBody
	if cap == null or not is_instance_valid(cap):
		return false
	if not _carrier_fates.has(k):
		_carrier_fates[k] = not cap.damageable.hull.destroyed and not cap.is_hulk()
	return bool(_carrier_fates[k])


# A stopped ship raiders have held too long is out of play, as a destroyed one is.
func _left_to_raiders(body: Node) -> bool:
	return _services != null and _services.stopped_ships != null and _services.stopped_ships.is_lost(body)


# The node of a live actor (the ship's body or the buoy), or null when it is unknown, parked, destroyed or flying another name.
# A fighter riding in on its carrier's cradle is live, though it is out of play until its launch (M8-T08).
func _node_of(k: String) -> Node3D:
	var thing: Object = _actors.get(k)
	if thing == null or not is_instance_valid(thing):
		return null
	if thing is CapitalBody:
		var cap := thing as CapitalBody
		var in_play: bool = cap.is_inside_tree() and cap.visible and cap.process_mode != Node.PROCESS_MODE_DISABLED \
				and not cap.damageable.hull.destroyed and not cap.is_hulk() and not _left_to_raiders(cap) and MissionWorld.key(cap.targetable.display_name) == k
		return cap if in_play and not _carrier_fates.has(k) else null
	if thing is Combatant:
		var c := thing as Combatant
		var hidden: bool = not c.ship.visible or c.ship.process_mode == Node.PROCESS_MODE_DISABLED if c.ship != null else true
		if c.ship == null or not c.ship.is_inside_tree() or c.damageable.hull.destroyed or _left_to_raiders(c.ship) \
				or (hidden and not c.ship.has_meta(CarrierJumps.RIDING_META)):
			return null
		if c != player and MissionWorld.key(c.targetable.display_name) != k:
			return null  # the pool gave this ship to someone else
		return c.ship
	if thing is Jumpgate:
		return thing as Jumpgate
	if thing is Station:
		return null if (thing as Station).is_destroyed() else thing as Station
	if thing is NavBuoy:
		var buoy := thing as NavBuoy
		return buoy if buoy.is_inside_tree() and buoy.visible and not buoy.is_destroyed() else null
	return null


# Takes a ship out of every wing slot it holds (not marked lost: it was not shot down) and returns the wings it led.
func _leave_wings(combatant: Combatant) -> Array[Wing]:
	var led: Array[Wing] = []
	if wings == null:
		return led
	for wing: Wing in wings.wings:
		if wing.slot_of(combatant) >= 1:
			wings.remove_member(wing, combatant)
		if wing.leader == combatant:
			led.append(wing)
	return led
