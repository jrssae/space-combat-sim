class_name TrafficFlow
extends RefCounted
## How the station's traffic starts its ships (`StationTraffic`): a civilian docking or undocking, a freighter for the cargo
## bay, a craft already in play joining the docking bay's queue, and the run.
##
## **The run**, while free-flight encounters are on with a pools file that asks for it (`station_run`;
## `data/station/traffic.json`): `lane_ships` civilians on their way between the gate and the station at all times, the run
## filled when traffic starts and one more started whenever one has docked or left (arriving through the gate, or undocking),
## each a hash of the session seed and its index. The encounters' traffic events join the run as arriving convoys
## (`lane_event`), and their raids on the station scramble the wings.

## What the run's own starts may be (raids at the station come with the encounters).
const KINDS: Array[StringName] = [&"dock", &"undock", &"freighter"]
## An encounter's convoy joins the run this far from the station, pushed toward the gate until it is past the player's radar.
const JOIN_RUN_M: Vector2 = Vector2(22000.0, 40000.0)
const JOIN_CLEAR_OF_PLAYER_M: float = 26000.0
const JOIN_STEP_M: float = 2000.0
const CONVOY_SPACING_M: float = 800.0
## Share of the run's arrivals that are a Saturn for the cargo bay, when no freighter is there or on its way.
const FREIGHTER_SHARE: float = 0.5
## Craft let out of a dark station lie this far apart, m.
const LET_OUT_GAP_M: float = 150.0

## Civilians the run keeps on their way at once, and the least time between two of its own starts.
var lane_ships: int = 5
var lane_spacing_s: float = 40.0
var weights: Dictionary = {}
var events: int = 0
## The run's arrivals asked of the gate and not out of its vortex yet.
var pending_flow: int = 0
## Every arrival asked of the gate (the run's and the console's) and not out of its vortex yet, for `status` and the replies.
var pending_gate: int = 0

var _services: GameServices = null
var _ships: TrafficShips = null
var _bay: TrafficBay = null
var _cargo: TrafficCargo = null
var _seeded: bool = false
var _last_flow_s: float = -INF


func _init(services: GameServices, ships: TrafficShips, bay: TrafficBay, cargo: TrafficCargo) -> void:
	_services = services
	_ships = ships
	_bay = bay
	_cargo = cargo


## A civilian flies into the main docking bay. `near` starts it on the lane's first point instead of far out or at the
## gate. Returns "" or why not.
func dock(type: StringName = &"", near: bool = false, extra: Dictionary = {}) -> String:
	var why: String = _ships.ready_plan()
	if not why.is_empty():
		return why
	var hull: StringName = _tunnel_type(type)
	if hull == &"":
		return "%s does not fit the docking tunnel (%s do)" % [type, ", ".join(DockingPlan.tunnel_types())]
	return _arrive(hull, &"dock", _ships.plan.dock_in, near, extra)


## A civilian comes out of the main docking bay and leaves. Returns "" or why not.
func undock(type: StringName = &"", extra: Dictionary = {}) -> String:
	var why: String = _ships.ready_plan()
	if not why.is_empty():
		return why
	var hull: StringName = _tunnel_type(type)
	if hull == &"":
		return "%s does not fit the docking tunnel (%s do)" % [type, ", ".join(DockingPlan.tunnel_types())]
	if not _ships.doors_shut():
		return "the docking bay's inner doors are not shut"
	var s: Station = _ships.station()
	var plan: DockingPlan = _ships.plan
	var at: Transform3D = TrafficPlaces.void_start(s, plan)
	var c: Combatant = _ships.take(hull, TrafficPlaces.void_wait(s, plan, _services.world), at.origin, at.basis,
			_services.world.rest_velocity(), &"undock", &"airlock", extra)
	if c == null:
		return "no %s is free in the ship pool" % hull
	var own: Array[Dictionary] = _ships.own
	c.ship.angular_velocity = _ships.station().global_basis * plan.spin  # it comes out turning with the drum
	_bay.fold_step(own[own.size() - 1], true)  # it waited inside folded
	_bay.shelter(own[own.size() - 1])  # inside the station from its first tick
	_ships.ask_doors(own[own.size() - 1])
	return ""


## A craft already in play (a liner's shuttle) joins the docking bay's queue as a docking ship flown by `brain`: to a waiting
## point off the lane, then in by the lane in its turn. Returns its entry.
func adopt_docking(c: Combatant, brain: PilotBrain, extra: Dictionary = {}) -> Dictionary:
	var entry: Dictionary = _ships.entry_of(c, brain, &"dock", &"transit", extra)
	_bay.requeue(entry)
	_ships.own.append(entry)
	_ships.last_event = "dock %s" % c.display_name
	return entry


## Sends a craft kept inside the station (`LinerTraffic.shuttle_inside`) out through the docking bay as an undocking ship.
func send_out(entry: Dictionary) -> void:
	var c: Combatant = entry["combatant"]
	var s: Station = _ships.station()
	var plan: DockingPlan = _ships.plan
	c.ship.reset_to(TrafficPlaces.void_start(s, plan))
	c.ship.linear_velocity = _services.world.rest_velocity()
	c.ship.angular_velocity = _ships.station().global_basis * plan.spin
	BehaviourFollowPath.attach(entry["brain"] as AiPilot, TrafficPlaces.void_wait(_ships.station(), plan, _services.world))
	entry["kind"] = &"undock"
	entry["state"] = &"airlock"
	entry.erase("through")
	_bay.shelter(entry)
	_ships.ask_doors(entry)


## Puts a craft kept inside a dark station back in play off its bow, at rest and facing away, farther out while another ship is there.
func let_out(entry: Dictionary) -> void:
	var ship: Ship = (entry["combatant"] as Combatant).ship
	var s: Station = _ships.station()
	var out: Vector3 = (s.global_basis * -TrafficPlaces.lane_axis(_ships.plan)).normalized()
	var at: Vector3 = s.global_transform * (_ships.plan.dock_in[0]["at"] as Vector3)
	while _taken(at, ship):
		at += out * LET_OUT_GAP_M
	ship.reset_to(Transform3D(Basis.looking_at(out, s.global_basis.y), at))
	ship.linear_velocity = _services.world.anchored_velocity()
	ship.inside_station = false
	entry["kind"] = &"undock"
	TrafficShips.spread(entry)


# Whether a ship other than `but` is near `at`.
func _taken(at: Vector3, but: Ship) -> bool:
	for c: Combatant in _services.ships.alive():
		if c.ship != but and is_instance_valid(c.ship) and c.ship.global_position.distance_to(at) < LET_OUT_GAP_M:
			return true
	return false


## A Saturn of `type` (any of `DockingPlan.freighter_types()`; "" picks one) flies the cargo bay's cycle, unloading or `loading`.
## `start`: "" out of the gate (or far out), `near` on the lane's first point, `hold` already holding at the bay, `show` backing in
## its last `SHOW_BACK_M` with the cargo pods already on their way and the player put beside the lane to watch. Returns "" or why not.
func freighter(type: StringName = &"", loading: bool = false, start: StringName = &"", extra: Dictionary = {}) -> String:
	var why: String = _ships.ready_plan()
	if not why.is_empty():
		return why
	var plan: DockingPlan = _ships.plan
	var hull: StringName = type
	if hull == &"":
		hull = DockingPlan.freighter_types()[_ships.spawned % DockingPlan.freighter_types().size()]
	if not DockingPlan.freighter_types().has(hull):
		return "%s does not come to the cargo bay (%s do)" % [type, ", ".join(DockingPlan.freighter_types())]
	if start == &"hold" or start == &"show":
		var xform: Transform3D = _ships.station().global_transform
		var lane: Array[Dictionary] = [plan.freighter[plan.freighter_hold_index], plan.freighter[plan.freighter.size() - 1]]
		var at: Vector3 = xform * (lane[0]["at"] as Vector3)
		var velocity: Vector3 = _services.world.rest_velocity()
		if start == &"show":
			at += xform.basis * plan.away * TrafficPlaces.SHOW_BACK_M
			velocity += xform.basis * -plan.away * TrafficPlaces.SHOW_BACK_MPS
		var c: Combatant = _ships.take(hull, TrafficPlaces.lane_route(_ships.station(), _services.world, &"freighter", lane), at,
				Basis.looking_at(xform.basis * plan.away, xform.basis.y), velocity, &"freighter", &"lane",
				{"loading": loading, "hold_index": 0})
		if c == null:
			return "no %s is free in the ship pool" % hull
		if start == &"show":
			_cargo.start(_ships.own[_ships.own.size() - 1], true)
			return TrafficPlaces.view_cargo_bay(_services, _ships.station(), _ships.plan)
		return ""
	var more: Dictionary = extra.duplicate()
	more["loading"] = loading
	return _arrive(hull, &"freighter", plan.freighter, start == &"near", more)


## The run's own civilians on their way, and those asked of the gate.
func flow_count() -> int:
	var n: int = pending_flow
	for entry: Dictionary in _ships.own:
		n += 1 if bool(entry.get("flow", false)) else 0
	return n


## Starts an encounter's traffic event on the run: its ships come in one behind the other toward the station, joining the run
## past the player's radar where it can. A Saturn goes to the cargo bay when no freighter is there or on its way; every other hull,
## and any Saturn after that, flies to the docking bay in a hull that fits its tunnel (the Centauri shuttle and the Minbari Flyer
## as themselves); a `traffic_only` hull that does not dock here flies out to the gate instead. Whether any ship started.
func lane_event(e: EncounterEvent, seed_value: int) -> bool:
	if not _ships.ready_plan().is_empty() or _ships.gate() == null:
		return false
	var plan: DockingPlan = _ships.plan
	var along: float = _join_along(hash([seed_value, "traffic join", e.index]))
	var step: float = CONVOY_SPACING_M / maxf(TrafficPlaces.run_length(_ships.station(), _ships.gate(), plan.dock_in), 1.0)
	var freighter_taken: bool = _ships.alive_of(&"freighter") > 0
	var tunnel: Array[StringName] = tunnel_types()
	var placed: int = 0
	for k: int in e.count():
		var type: StringName = e.types[k]
		if ShipCatalog.data().is_traffic_only(type) and not tunnel.has(type):
			# A visitor that does not dock here is seen leaving for the gate.
			if join_outbound(type, along + step * float(k), {"encounter": true}) != null:
				placed += 1
			continue
		if DockingPlan.freighter_types().has(type) and not freighter_taken:
			freighter_taken = true
			type = free_hull(DockingPlan.freighter_types(), DockingPlan.freighter_types().find(type))
		elif ShipCatalog.data().is_traffic_only(type):
			type = free_hull(tunnel, tunnel.find(type))
		else:
			# The catalogue's own list, so these draws stay as they were before the visitors docked.
			var own: Array[StringName] = DockingPlan.tunnel_types()
			type = free_hull(own, own.find(type) if own.has(type) else e.index + k)
		if join_inbound(type, along + step * float(k), {"loading": _unit("load", e.index * 4 + k) < 0.5, "encounter": true}) != null:
			placed += 1
	return placed > 0


## Keeps `lane_ships` of the run's civilians on their way: the run filled once when traffic starts, then one more whenever one has
## docked or left, never two within `lane_spacing_s` of the traffic's clock `elapsed_s`.
func keep_flow(elapsed_s: float) -> void:
	if not _ships.ready_plan().is_empty():
		return
	if not _seeded:
		_seeded = true
		_seed_run(elapsed_s)
	if flow_count() < lane_ships and elapsed_s - _last_flow_s >= lane_spacing_s:
		_start_auto(elapsed_s)


## The hulls the run sends to the docking bay: the catalogue's, and the visitors this scenario's encounters pool.
func tunnel_types() -> Array[StringName]:
	return DockingPlan.tunnel_types(_services.encounter_director.pools if _services.encounter_director != null else {})


## A ship of `type` already on the run at `along`, flying in to its lane: a Saturn to the cargo bay, any other hull to the docking bay.
func join_inbound(type: StringName, along: float, extra: Dictionary) -> Combatant:
	var plan: DockingPlan = _ships.plan
	var freighter_hull: bool = DockingPlan.freighter_types().has(type)
	var lane: Array[Dictionary] = plan.freighter if freighter_hull else plan.dock_in
	var transit: Route = TrafficPlaces.transit_route(_ships.station(), _ships.gate(), _services.world, lane, false,
			_ships.queue_slot() if lane == plan.dock_in else 0)
	var at: Vector3 = TrafficPlaces.run_point(_ships.station(), _ships.gate(), lane, along, 1.0)
	var heading: Vector3 = (_services.world.universe_to_local(transit.waypoint(0).position) - at).normalized()
	return _ships.take(type, transit, at, Basis.looking_at(heading, Vector3.UP),
			_services.world.rest_velocity() + heading * TrafficPlaces.TRANSIT_CRUISE_MPS, &"freighter" if freighter_hull else &"dock",
			&"transit", extra)


## A ship of `type` already on the run at `along`, on its way out through the gate.
func join_outbound(type: StringName, along: float, extra: Dictionary) -> Combatant:
	var gate: Jumpgate = _ships.gate()
	var at: Vector3 = TrafficPlaces.run_point(_ships.station(), _ships.gate(), _ships.plan.dock_in, along, -1.0)
	var route: Route = TrafficPlaces.departure_route(_ships.station(), gate, _services.world, at)
	var heading: Vector3 = (_services.world.universe_to_local(route.waypoint(0).position) - at).normalized()
	var c: Combatant = _ships.take(type, route, at, Basis.looking_at(heading, Vector3.UP),
			_services.world.rest_velocity() + heading * TrafficPlaces.TRANSIT_CRUISE_MPS, &"undock", &"leave", extra)
	if c != null:
		# As fast as it can take the turn onto the gate's axis with the load it came with.
		route.cruise_mps = TrafficPlaces.outbound_mps(_ships.station(), gate, at, c.ship.capability())
		c.ship.linear_velocity = _services.world.rest_velocity() + heading * route.cruise_mps
		_ships.watch_departure(_ships.own[_ships.own.size() - 1], gate)
	return c


## The first of `types` from `start` on with a ship free in its pool (so a start never builds one mid-flight); `start`'s own when none is.
func free_hull(types: Array[StringName], start: int) -> StringName:
	var first: int = absi(start) % types.size()
	for step: int in types.size():
		var type: StringName = types[(first + step) % types.size()]
		if _services.ships.free_count(type) > 0:
			return type
	return types[first]


func _tunnel_type(type: StringName) -> StringName:
	if type == &"":
		return DockingPlan.tunnel_types()[_ships.spawned % DockingPlan.tunnel_types().size()]
	return type if DockingPlan.fits_tunnel(type) else &""


# A ship of `type` on its way to `lane`: out of the gate and across to the lane's first point, or with no gate (or `near`)
# straight onto the lane from a little way out.
func _arrive(type: StringName, kind: StringName, lane: Array[Dictionary], near: bool, extra: Dictionary = {}) -> String:
	var s: Station = _ships.station()
	var xform: Transform3D = s.global_transform
	_ships.ensure_free(type, 1)
	if _services.ships.free_count(type) < 1:
		return "no %s is free in the ship pool" % type
	var gate: Jumpgate = null if near else _ships.gate()
	if gate != null:
		var transit: Route = TrafficPlaces.transit_route(_ships.station(), _ships.gate(), _services.world, lane, true,
				_ships.queue_slot() if lane == _ships.plan.dock_in else 0)
		var flow: bool = bool(extra.get("flow", false))
		pending_flow += 1 if flow else 0
		pending_gate += 1
		_ships.last_event = "%s waiting for the gate" % kind
		gate.traffic.ask_arrival(func() -> void:
			pending_flow -= 1 if flow else 0
			pending_gate -= 1
			var at: Transform3D = gate.arrival_transform()
			var c: Combatant = _ships.take(type, transit, at.origin, at.basis, gate.arrival_velocity() + _services.world.rest_velocity(),
					kind, &"transit", extra)
			if c != null:
				gate.bring_through(c.ship), false, "%s %s" % [kind, type])
		return ""
	var inward: Vector3 = ((lane[1]["at"] as Vector3) - (lane[0]["at"] as Vector3)).normalized()
	var start: Vector3 = xform * ((lane[0]["at"] as Vector3) - inward * (0.0 if near else TrafficPlaces.START_OUT_M))
	var heading: Vector3 = xform.basis * inward
	var route: Route = TrafficPlaces.lane_route(_ships.station(), _services.world, kind, lane)
	var c: Combatant = _ships.take(type, route, start, Basis.looking_at(heading, xform.basis.y),
			_services.world.rest_velocity() + heading * route.cruise_mps, kind, &"lane", extra)
	return "" if c != null else "no %s is free in the ship pool" % type


# The run as the player finds it: civilians already on their way, spread from the station to the gate, arriving and leaving by
# turns, so the traffic is there from the start.
func _seed_run(elapsed_s: float) -> void:
	if _ships.gate() == null:
		return
	for k: int in lane_ships:
		var along: float = (float(k) + 0.25 + 0.5 * _unit("seed", k)) / float(maxi(lane_ships, 1))
		if k % 2 == 0:
			join_inbound(_arrival_hull(k), along, {"flow": true, "loading": _unit("load", k) < 0.5})
		else:
			join_outbound(free_hull(_traffic_types(), hash([_services.scenario_seed, "traffic out", k])), along, {"flow": true})
	_last_flow_s = elapsed_s


# The hulls the run's departures draw from: the encounters' own list when they are on, so both fly the same traffic.
func _traffic_types() -> Array[StringName]:
	return _services.encounter_director.traffic_types() if _services.encounter_director != null else ShipCatalog.civilian_types()


# Where on the run (0..1) a convoy joins: `JOIN_RUN_M` from the station by its draw, moved toward the gate until it is past the
# player's radar or the run ends.
func _join_along(draw: int) -> float:
	var dock_in: Array[Dictionary] = _ships.plan.dock_in
	var length: float = maxf(TrafficPlaces.run_length(_ships.station(), _ships.gate(), dock_in), 1.0)
	var d: float = lerpf(JOIN_RUN_M.x, JOIN_RUN_M.y, float(draw) / 4294967296.0)
	while d < length - TrafficPlaces.RUN_END_M and TrafficPlaces.run_point(_ships.station(), _ships.gate(), dock_in, d / length,
			1.0).distance_to(_services.ship.global_position) < JOIN_CLEAR_OF_PLAYER_M:
		d += JOIN_STEP_M
	return clampf(d / length, 0.0, 1.0)


# The run's next arrival: a Saturn for the cargo bay by its share while none is there or on its way, else a hull for the tunnel.
func _arrival_hull(index: int) -> StringName:
	if _ships.alive_of(&"freighter") == 0 and pending_flow == 0 and _unit("freighter", index) < FREIGHTER_SHARE:
		return free_hull(DockingPlan.freighter_types(), hash([_services.scenario_seed, "traffic freighter", index]))
	return free_hull(tunnel_types(), hash([_services.scenario_seed, "traffic hull", index]))


# One more of the run's civilians: arriving through the gate (to the docking bay, or a Saturn to the cargo bay) or undocking.
func _start_auto(elapsed_s: float) -> void:
	var index: int = events
	events += 1
	_last_flow_s = elapsed_s
	var kind: StringName = _draw_kind(index)
	if kind == &"freighter" and (_ships.alive_of(&"freighter") > 0 or pending_flow > 0 or _ships.player_at_cargo_bay()):
		kind = &"dock"  # one freighter at the cargo bay at a time, the player's own included
	if kind == &"undock" and (_ships.lane_busy() or not _ships.doors_shut()):
		kind = &"dock"
	var flow: Dictionary = {"flow": true}
	var why: String = ""
	match kind:
		&"dock":
			why = dock(free_hull(tunnel_types(), hash([_services.scenario_seed, "traffic hull", index])), false, flow)
		&"undock":
			why = undock(free_hull(tunnel_types(), hash([_services.scenario_seed, "traffic hull", index])), flow)
		&"freighter":
			var hull: StringName = free_hull(DockingPlan.freighter_types(), hash([_services.scenario_seed, "traffic freighter", index]))
			why = freighter(hull, _unit("load", index) < 0.5, &"", flow)
	_ships.last_event = "%s (auto)%s" % [kind, "" if why.is_empty() else ": " + why]


func _draw_kind(index: int) -> StringName:
	var total: float = 0.0
	for kind: StringName in KINDS:
		total += maxf(float(weights.get(kind, 0.0)), 0.0)
	var pick: float = _unit("kind", index) * total
	for kind: StringName in KINDS:
		var w: float = maxf(float(weights.get(kind, 0.0)), 0.0)
		if pick < w:
			return kind
		pick -= w
	return KINDS[0]


# 0..1 from the session seed, what is drawn and its index.
func _unit(what: String, index: int) -> float:
	return float(hash([_services.scenario_seed, "traffic " + what, index])) / 4294967296.0
