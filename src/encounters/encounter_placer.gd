class_name EncounterPlacer
extends RefCounted
## Puts one ship of an encounter event into the world: which hull it takes from the pools, its name, brain and route, then
## either straight into place (behind its raid's carrier when it jumps in) or out of the gate's vortex once that is open.
## An event's ships use the gate as one group: `place` and `arrive_at_gate` gather them and `ask_gate` asks the gate's traffic
## control once for the whole event. The director owns the ships in play; this reports each one through `on_placed` and the
## gate's waiting ships through `on_transit` (+1 queued, -1 arrived).

## Encounter civilians call out their position this far (a transponder), so a raid sent at one from 6-12 km finds it.
const TRANSPONDER_M: float = ShipPool.CIVILIAN_BROADCAST_RANGE_M
## Ships of one gate arrival come out this far apart, side by side, and a group wider than the mouth in rows above each other.
const GATE_SPREAD_M: float = 150.0
const GATE_ROW_MOST: int = 12
## Patrols and traffic out of the gate fly this far along its axis before their route ends.
const GATE_OUT_M: float = 15000.0
const PATROL_CALLSIGNS: Array[String] = ["BRAVO", "CHARLIE", "DELTA", "ECHO", "FOXTROT"]
## A civilian whose catalogue entry gives no `callsign` calls in under this.
const CIVILIAN_CALLSIGN: String = "CIVILIAN"
const RAIDER_AI: Dictionary = {"type": "ai", "profile": "raider"}
const STATION_RAIDER_AI: Dictionary = {"type": "ai", "profile": "raider", "orders": "attack", "objective": Station.DISPLAY_NAME}
const ALLY_AI: Dictionary = {"type": "ai", "profile": "ally_starfury", "orders": "engage"}
## Any other event placed near the station comes out at least this far beyond its hull's box.
const STATION_CLEAR_M: float = 2000.0
## It is moved out in steps of this much, and never farther than the most, metres.
const CLEAR_PUSH_STEP_M: float = 250.0
const CLEAR_PUSH_MAX_M: float = 30000.0

## The session seed, the director's jump points and its raids' carrier options: the director sets them before it places.
var seed_value: int = 0
var jumps: JumpPointPool = null
var carrier_options: Dictionary = {}
## Called with the entry of each ship placed: {combatant, brain, path, index, kind}.
var on_placed: Callable = Callable()
## Called with +1 when a ship starts waiting for the gate's vortex and -1 when it arrives.
var on_transit: Callable = Callable()
## Called with (combatant, brain) when a departing ship has gone through the gate.
var release_ship: Callable = Callable()

var _services: GameServices = null
var _arrivals: Array[Callable] = []  # the event's ships waiting to come out of the gate
var _leaving: Array[Node3D] = []  # the event's ships leaving through it, and each one's call once through
var _leaving_calls: Array = []


func _init(p_services: GameServices) -> void:
	_services = p_services


## Each ship's type with the pools as they are: raids and patrols need their own type free; a traffic hull whose pool is
## spent gives way to the next civilian hull with one free (from `pooled`'s traffic types). Empty when the event must wait.
func available_types(e: EncounterEvent, pooled: Dictionary) -> Array[StringName]:
	var free: Dictionary = {}
	var out: Array[StringName] = []
	for k: int in e.count():
		var type: StringName = e.types[k]
		if e.kind == &"traffic":
			type = _free_civilian(type, free, pooled)
		if type == &"" or _free_of(type, free) <= 0:
			return [] as Array[StringName]
		free[type] = _free_of(type, free) - 1
		out.append(type)
	return out


func place(e: EncounterEvent, k: int, type: StringName, anchor: UniversePos, anchor_velocity: Vector3,
		target_name: String, depart_by: Jumpgate = null) -> void:
	var ships: ShipPool = _services.ships
	var ship_name: String = _name_for(e, k, type)
	var behaviour: Dictionary = _behaviour_for(e, type, target_name)
	var at: UniversePos = anchor.plus_local(e.positions[k])
	var made: Dictionary = BrainFactory.from_behaviour(behaviour, at, hash([seed_value, e.index, k + e.sent_before]))
	if not bool(made["ok"]):
		push_error("EncounterDirector: %s: %s" % [ship_name, made["error"]])
		return
	var brain: PilotBrain = made["brain"]
	var path: BehaviourFollowPath = null
	if not e.routes[k].is_empty() and brain is AiPilot:
		var route: Route = depart_by.departure_route(_services.world, e.cruise_mps) if depart_by != null else _route(e, k, anchor)
		path = BehaviourFollowPath.attach(brain as AiPilot, route)
	var velocity: Vector3 = e.velocities[k] + anchor_velocity
	var basis: Basis = ScenarioLoader.basis_facing(velocity if velocity.length() > 1.0 else -e.positions[k])
	var placed: Combatant = ships.acquire(ship_name, at, basis, velocity, brain, type)
	if placed == null:
		return
	if e.jumps and jumps != null:
		# Raiders cannot open a point: they come in behind their raid's carrier.
		var carriers: CarrierJumps = CarrierJumps.attach(_services.world)
		var run: CarrierRun = carriers.run_for(jumps, at, -basis.z, placed.faction, carrier_options) if carriers != null else null
		if run != null:
			carriers.bring_through(run, placed.ship, placed.ship.linear_velocity)
			e.carrier_run = run
	if placed.cargo_pods != null and e.cargo_pods[k] >= 0:
		placed.cargo_pods.set_count(e.cargo_pods[k])
	if ShipCatalog.is_civilian(type):
		placed.targetable.broadcast_range_m = TRANSPONDER_M
	on_placed.call({"combatant": placed, "brain": brain, "path": path, "index": e.index, "kind": e.kind})
	if depart_by != null and path != null:
		_leaving.append(placed.ship)
		_leaving_calls.append({"on_through": func(_ship: Node3D) -> void: release_ship.call(placed, brain)})


## Takes raider `k` of `e` from its pool where `carrier` is, to go on one of its racks; null when none is free.
func place_at(e: EncounterEvent, k: int, carrier: CapitalBody, target_name: String) -> Combatant:
	var at: UniversePos = _services.world.to_universe(carrier.global_position)
	var made: Dictionary = BrainFactory.from_behaviour(_behaviour_for(e, e.types[k], target_name), at, hash([seed_value, e.index, k + e.sent_before]))
	if not bool(made["ok"]):
		return null
	var placed: Combatant = _services.ships.acquire(_name_for(e, k, e.types[k]), at, carrier.global_basis, carrier.linear_velocity, made["brain"], e.types[k])
	if placed != null:
		on_placed.call({"combatant": placed, "brain": made["brain"], "path": null, "index": e.index, "kind": e.kind})
	return placed


## Asks `gate`'s traffic control for the event's ships gathered since the last call: those leaving as one group, those coming
## out of it as one arrival.
func ask_gate(e: EncounterEvent, gate: Jumpgate) -> void:
	var label: String = "%s %d" % [e.kind, e.index]
	if gate != null and not _leaving.is_empty():
		gate.traffic.ask_departure(_leaving.duplicate(), Callable(), {"per_ship": _leaving_calls.duplicate()}, label)
	if gate != null and not _arrivals.is_empty():
		gate.traffic.ask_arrivals(_arrivals.duplicate(), false, label)
	_leaving.clear()
	_leaving_calls.clear()
	_arrivals.clear()


## Where ship `k` of `count` comes out, in the gate's frame off the middle of its mouth.
static func gate_place(k: int, count: int) -> Vector3:
	var rows: int = ceili(float(count) / float(GATE_ROW_MOST))
	var a_row: int = ceili(float(count) / float(rows))
	var row: int = floori(float(k) / float(a_row))
	var in_row: int = mini(a_row, count - row * a_row)
	return Vector3(float(k - row * a_row) - float(in_row - 1) * 0.5, float(row) - float(rows - 1) * 0.5, 0.0) * GATE_SPREAD_M


# One ship of an event that comes out of the gate: taken from its pool once the blue vortex is open, beside the others of its
# event, flying out along the gate's axis; a raider goes for its target, a patrol or traffic flies on along the axis. It is named as it
# comes out: a name counts as taken only once its ship flies.
func arrive_at_gate(e: EncounterEvent, k: int, type: StringName, target_name: String, gate: Jumpgate) -> void:
	var behaviour: Dictionary = _behaviour_for(e, type, target_name)
	var offset: Vector3 = gate_place(k, e.count())
	var made: Dictionary = BrainFactory.from_behaviour(behaviour, _services.world.to_universe(gate.global_position),
			hash([seed_value, e.index, k + e.sent_before]))
	if not bool(made["ok"]):
		push_error("EncounterDirector: %s %d: %s" % [type, k, made["error"]])
		return
	on_transit.call(1)
	_arrivals.append(func() -> void:
		on_transit.call(-1)
		var brain: PilotBrain = made["brain"]
		var xform: Transform3D = gate.arrival_transform(offset)
		var path: BehaviourFollowPath = null
		if e.kind != &"raid" and brain is AiPilot:
			var route := Route.new()
			route.name = "ENCOUNTER %d" % e.index
			route.pace = Route.PACE_NONE
			route.yield_to_attack = e.kind == &"patrol"
			route.cruise_mps = e.cruise_mps
			route.add(_services.world.to_universe(xform.origin + gate.arrival_velocity().normalized() * GATE_OUT_M))
			path = BehaviourFollowPath.attach(brain as AiPilot, route)
		var placed: Combatant = _services.ships.acquire(_name_for(e, k, type), _services.world.to_universe(xform.origin), xform.basis,
				gate.arrival_velocity() + _services.world.rest_velocity(), brain, type)
		if placed == null:
			return
		gate.bring_through(placed.ship)
		if ShipCatalog.is_civilian(type):
			placed.targetable.broadcast_range_m = TRANSPONDER_M
		on_placed.call({"combatant": placed, "brain": brain, "path": path, "index": e.index, "kind": e.kind}))


func _name_for(e: EncounterEvent, k: int, type: StringName) -> String:
	match e.kind:
		&"raid":
			return _services.ships.next_name()
		&"patrol":
			return _services.ships.next_name(PATROL_CALLSIGNS[e.index % PATROL_CALLSIGNS.size()], 1)
	return _services.ships.name_for(type, hash([seed_value, "encounter name", e.index, k]), civilian_callsign(type))


## The callsign a civilian of `type` with no name list calls in under: its catalogue `callsign`.
static func civilian_callsign(type: StringName) -> String:
	var callsign: String = ShipCatalog.entry_text(type, "callsign")
	return callsign if not callsign.is_empty() else CIVILIAN_CALLSIGN


func _behaviour_for(e: EncounterEvent, type: StringName, target_name: String) -> Dictionary:
	match e.kind:
		&"raid":
			if target_name == Station.DISPLAY_NAME:
				return STATION_RAIDER_AI.duplicate()
			var behaviour: Dictionary = RAIDER_AI.duplicate()
			behaviour["objective"] = target_name
			return behaviour
		&"patrol":
			return ALLY_AI.duplicate()
	return ShipCatalog.civilian_behaviour(type)


func _free_of(type: StringName, taken: Dictionary) -> int:
	return int(taken[type]) if taken.has(type) else _services.ships.free_count(type)


func _free_civilian(wanted: StringName, taken: Dictionary, pooled: Dictionary) -> StringName:
	var types: Array[StringName] = ShipCatalog.traffic_types(pooled)
	var start: int = maxi(types.find(wanted), 0)
	for step: int in types.size():
		var type: StringName = types[(start + step) % types.size()]
		if _free_of(type, taken) > 0:
			return type
	return &""


# A straight route that ends where it ends: a patrol stands aside to fight what it meets, traffic keeps going.
func _route(e: EncounterEvent, k: int, anchor: UniversePos) -> Route:
	var route := Route.new()
	route.name = "ENCOUNTER %d" % e.index
	route.pace = Route.PACE_NONE
	route.loop = false
	route.yield_to_attack = e.kind == &"patrol"
	route.cruise_mps = e.cruise_mps
	for point: Vector3 in e.routes[k]:
		route.add(anchor.plus_local(point))
	return route


## Moves an event that would come out in or beside the station's hull straight out from the station, in steps, until each ship
## starts `STATION_CLEAR_M` beyond the hull's box (a raid at a player near a 20 km station could otherwise drop its carrier on it).
func clear_of_station(e: EncounterEvent, anchor: UniversePos) -> void:
	var station: Station = _services.far_props.station if _services.far_props != null else null
	if station == null or e.positions.is_empty():
		return
	var box := AABB(-station.half_extent, station.half_extent * 2.0).grow(STATION_CLEAR_M)
	var into: Basis = station.global_basis.inverse()
	var from: Vector3 = _services.world.universe_to_local(anchor) - station.global_position
	var middle := Vector3.ZERO
	for p: Vector3 in e.positions:
		middle += p / float(e.positions.size())
	var out: Vector3 = (from + middle).normalized()
	var push: float = 0.0
	while push < CLEAR_PUSH_MAX_M and _any_in(box, into, e.positions, from + out * push):
		push += CLEAR_PUSH_STEP_M
	for k: int in e.positions.size():
		e.positions[k] += out * push


static func _any_in(box: AABB, into: Basis, positions: PackedVector3Array, shift: Vector3) -> bool:
	for p: Vector3 in positions:
		if box.has_point(into * (p + shift)):
			return true
	return false
