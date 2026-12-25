class_name MissionArrivals
extends RefCounted
## How a mission's ships come into play and leave it, for `MissionStage`: spawned in place, out of a jump point or behind a
## carrier, out of the scene's jumpgate once it is open, and sent away through the gate or a held departure point.
##
## Pools: every ship a mission spawns comes from a pool its scenario declares. A spawn past a pool's size is a `push_error`
## (tests fail on it), never a new ship; `ShipPool` itself is unchanged.

## A ship sent out through the gate flies its run-in at this speed (the player's autopilot's run-in is 250 m/s).
const DEPART_CRUISE_MPS: float = 200.0

# The scene's parts, read through the stage's shared holder so they never go stale.
var world: WorldFrame:
	get: return _parts.world
var ships: ShipPool:
	get: return _parts.ships
var wings: WingDirector:
	get: return _parts.wings
var player: Combatant:
	get: return _parts.player
var jumps: JumpPointPool:
	get: return _parts.jumps
var gates: JumpgateHost:
	get: return _parts.gates
var seed_value: int:
	get: return _parts.seed_value
var system_id: StringName:
	get: return _parts.system_id
var _parts: MissionStageParts = null
var _register: Callable  # the stage learns a ship it placed
var _register_carrier: Callable  # the stage learns a raid's named carrier
# The gate's tickets this tick's spawns and departures share: a script's ships sent in one tick go as one group.
var _arriving: TrafficTicket = null
var _arriving_tick: int = -1
var _leaving: TrafficTicket = null
var _leaving_tick: int = -1


func _init(parts: MissionStageParts, register: Callable, register_carrier: Callable) -> void:
	_parts = parts
	_register = register
	_register_carrier = register_carrier


## Takes a ship from its pool for a parsed spawn (`ScenarioLoader.parse_spawn` plus `arrival` and `invulnerable`). Null, with
## an error, when its pool is spent or its brain cannot be built.
func spawn(entry: Dictionary) -> Combatant:
	var type: StringName = entry["type"]
	if ships.free_count(type) == 0:
		push_error("Mission: spawn %s: no free %s (pool of %d, %d in play); declare enough in the scenario's pools" % [
				entry["name"], type, ships.pool_size(type), ships.alive(type).size()])
		return null
	var anchor: UniversePos = _anchor(entry)
	var at: UniversePos = anchor.plus_local(entry["offset"])
	var ship_name: String = String(entry["name"])
	if ship_name.is_empty():
		ship_name = ships.next_name(ShipPool.ALLY_NAME_PREFIX, ShipPool.ALLY_FIRST_NUMBER) if type == ShipPool.ALLY_TYPE \
				else ships.name_for(type, hash([seed_value, "mission name", entry["offset"]]))
	var made: Dictionary = BrainFactory.from_behaviour(entry["behaviour"], anchor, hash([ship_name, seed_value]))
	if not bool(made["ok"]):
		push_error("Mission: spawn %s: %s" % [ship_name, made["error"]])
		return null
	var velocity: Vector3 = entry["velocity"]
	var at_local: Vector3 = world.universe_to_local(at)
	var player_local: Vector3 = player.ship.global_position if player != null else Vector3.ZERO
	# Nose along its drift, or toward the player when it starts at rest (as a wave's raiders).
	var heading: Vector3 = velocity if velocity.length() > 1.0 else player_local - at_local
	var basis: Basis = ScenarioLoader.basis_facing(heading if heading.length() > 1e-3 else Vector3.FORWARD)
	# The data's velocity is against the place; the local frame may be moving off it.
	var placed: Combatant = ships.acquire(ship_name, at, basis, velocity + world.rest_velocity(), made["brain"] as PilotBrain,
			type)
	if placed == null:
		push_error("Mission: spawn %s: the %s pool refused" % [ship_name, type])
		return null
	_register.call(placed)  # before it may dock on its carrier: a mission's ship stays out of the tier after its launch
	if StringName(entry.get("arrival", &"none")) == &"jump" and jumps != null:
		_jump_in(placed, entry, at, basis)
	placed.damageable.invulnerable = bool(entry.get("invulnerable", false))
	if not String(entry.get("wing", "")).is_empty():
		wings.join(String(entry["wing"]), placed)
	return placed


# Brings a ship just placed out of a jump point: behind a carrier when its spawn says `via: "carrier"`, else out of its own
# point, which only a jump-capable ship may open (any other is an error in the mission's data: it stays where it was placed).
func _jump_in(placed: Combatant, entry: Dictionary, at: UniversePos, basis: Basis) -> void:
	var transits: VortexTransits = VortexTransits.attach(world)
	if StringName(entry.get("via", MissionStage.VIA_OWN)) == MissionStage.VIA_CARRIER:
		var carriers: CarrierJumps = CarrierJumps.attach(world)
		var run: CarrierRun = carriers.run_for(jumps, at, -basis.z, placed.faction, entry.get("carrier", {}) as Dictionary) \
				if carriers != null else null
		if run != null:
			carriers.bring_through(run, placed.ship, placed.ship.linear_velocity)
			_register_carrier.call(run)
		return
	if not JumpCapability.can_open(placed.ship):
		push_error("Mission: spawn %s: a %s cannot open a jump point; say via \"gate\" or via \"carrier\"" % [
				placed.display_name, entry["type"]])
		return
	var by: Vector3 = JumpFields.room_for(placed.ship, placed.ship.global_position, -basis.z)
	if by != Vector3.ZERO:  # placed in an asteroid field: it comes out beside it
		placed.ship.global_position += by
		placed.ship.reset_physics_interpolation()
		at = world.to_universe(placed.ship.global_position)
	var point: JumpVortex = jumps.open_for(at, -basis.z, JumpCapability.widest_of(placed.ship), JumpVortex.Direction.ARRIVAL, true,
			placed.ship)
	if point != null and transits != null:
		transits.begin_arrival(placed.ship, point, placed.ship.global_position, placed.ship.linear_velocity)


## A spawn that comes out of the gate (`arrival: "gate"`): the blue vortex opens now and the ship is taken from its pool once it
## is fully open, at the gate's arrival point, its `offset` read in the gate's frame (x right, y up) so a group comes out side by
## side, flying out at `Jumpgate.ARRIVAL_SPEED_MPS`. Its anchor and velocity are not used. `register` learns the ship once it
## comes through. Returns the name it will fly under (it is not in play until then), or "" with an error.
func spawn_through_gate(entry: Dictionary, register: Callable) -> String:
	var gate: Jumpgate = gates.gate() if gates != null else null
	if gate == null:
		push_error("Mission: spawn %s: arrival \"gate\" needs a jumpgate in the scenario's props" % entry["name"])
		return ""
	var type: StringName = entry["type"]
	if ships.free_count(type) == 0:
		push_error("Mission: spawn %s: no free %s (pool of %d, %d in play); declare enough in the scenario's pools" % [
				entry["name"], type, ships.pool_size(type), ships.alive(type).size()])
		return ""
	var ship_name: String = String(entry["name"])
	if ship_name.is_empty():
		ship_name = ships.next_name(ShipPool.ALLY_NAME_PREFIX, ShipPool.ALLY_FIRST_NUMBER) if type == ShipPool.ALLY_TYPE \
				else ships.name_for(type, hash([seed_value, "mission name", entry["offset"]]))
	var made: Dictionary = BrainFactory.from_behaviour(entry["behaviour"], world.to_universe(gate.global_position),
			hash([ship_name, seed_value]))
	if not bool(made["ok"]):
		push_error("Mission: spawn %s: %s" % [ship_name, made["error"]])
		return ""
	var offset: Vector3 = entry["offset"]
	var place: Callable = func() -> void:
		var xform: Transform3D = gate.arrival_transform(offset)
		var placed: Combatant = ships.acquire(ship_name, world.to_universe(xform.origin), xform.basis,
				gate.arrival_velocity() + world.rest_velocity(), made["brain"] as PilotBrain, type)
		if placed == null:
			push_error("Mission: spawn %s: the %s pool refused at the gate" % [ship_name, type])
			return
		placed.damageable.invulnerable = bool(entry.get("invulnerable", false))
		gate.bring_through(placed.ship)
		register.call(placed)
		if not String(entry.get("wing", "")).is_empty():
			wings.join(String(entry["wing"]), placed)
	var tick: int = Engine.get_physics_frames()
	if _arriving != null and _arriving_tick == tick and gate.traffic.arrivals().has(_arriving):
		gate.traffic.join_arrival(_arriving, [place] as Array[Callable])  # spawned together: one group, one opening
	else:
		_arriving = gate.traffic.ask_arrival(place, false, "mission")
		_arriving_tick = tick
	return ship_name


## Sends the AI ship `ship_name` (`combatant`, `in_play` when the stage sees it live) out through the gate: it flies the gate's
## departure route, the orange vortex opens as it nears, and once through `done` takes it out of play. Its objective is dropped
## so it does not turn back to fight. With no gate it leaves through the nearest open departure point a jump-capable ship holds
## (it cannot open its own). False, with an error, when there is no such ship or no way out.
func depart(ship_name: String, combatant: Combatant, in_play: bool, done: Callable) -> bool:
	var gate: Jumpgate = gates.gate() if gates != null else null
	var point: JumpVortex = _held_departure_near(combatant.ship) if gate == null and combatant != null else null
	if gate == null and point == null:
		push_error("Mission: depart %s: no jumpgate in the scenario's props and no capable ship's departure point open" % ship_name)
		return false
	if combatant == null or not in_play or combatant == player:
		push_error("Mission: depart: no AI ship '%s' in play" % ship_name)
		return false
	var pilot := combatant.driver.brain as AiPilot if combatant.driver != null else null
	if pilot == null:
		push_error("Mission: depart: %s flies no AI pilot" % ship_name)
		return false
	pilot.context.objective_name = ""
	if gate == null:
		BehaviourFollowPath.attach(pilot, PointRoute.into(point, world, DEPART_CRUISE_MPS))
		CarrierJumps.attach(world).send_through_point(combatant.ship, point, done)
		return true
	BehaviourFollowPath.attach(pilot, gate.departure_route(world, DEPART_CRUISE_MPS))
	var group: Array[Node3D] = [combatant.ship]
	var tick: int = Engine.get_physics_frames()
	if _leaving != null and _leaving_tick == tick and gate.traffic.tickets.has(_leaving) and _leaving.through_s < 0.0:
		gate.traffic.join(_leaving, group, done)  # sent together: one group
	else:
		_leaving = gate.traffic.ask_departure(group, done, {}, "mission")
		_leaving_tick = tick
	return true


# The open departure point nearest `ship` that a jump-capable ship holds, or null.
func _held_departure_near(ship: Node3D) -> JumpVortex:
	var carriers: CarrierJumps = CarrierJumps.attach(world) if world != null else null
	if carriers == null or ship == null:
		return null
	var best: JumpVortex = null
	for point: JumpVortex in carriers.held_departures():
		if best == null or ship.global_position.distance_to(point.global_position) \
				< ship.global_position.distance_to(best.global_position):
			best = point
	return best


func _anchor(entry: Dictionary) -> UniversePos:
	if StringName(entry["anchor"]) == &"player" and player != null and player.ship.is_inside_tree():
		return world.to_universe(player.ship.global_position)
	return UniversePos.new(0.0, 0.0, 0.0, system_id)
