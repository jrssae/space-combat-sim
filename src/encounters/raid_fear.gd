class_name RaidFear
extends Node
## Raiders know when they are outclassed. The pools file's `raiders_fear` names the hulls they keep away from and how near they let one
## come (from its middle, m): beyond the reach of its guns, with room to turn. Free flight only: the `EncounterDirector`'s child.
##
## No raid is sent at a player who flies such a hull. A raid on somebody else runs, all of it and for good, once one on the other side,
## whoever flies it, is that near to any of its ships, or once the player changes to one; the raid is over then, beaten off. Its raiders
## hold their fire. Those with a rack on their carrier and a way to her clear of its guns go home, and she leaves (`CarrierRun.rout`). The rest go
## back through the jumpgate where that way is clear, else straight away until they are out of play. One with a fighter behind him dodges
## on his way, not where he is: his way out stands in for the lead an evading wingman breaks toward (`AiContext.leash_m`).

const CHECK_S: float = 1.0
const RUN_MPS: float = 400.0
## They come home no faster than a carrier takes them in (`dock_kernels.rs`).
const HOME_MPS: float = 220.0
## The way home is set again once the carrier has moved this far, m.
const HOME_MOVED_M: float = 1000.0
## The speed an evading ship closes on its lead with (`evade.rs`), m/s.
const EVADE_CLOSE_MPS: float = 150.0
const AWAY_M: float = 60000.0
## Farther than this from the jumpgate they do not make for it.
const GATE_REACH_M: float = 25000.0
## A way out is clear while it stays outside this share of the distance they fear.
const CLEAR_SHARE: float = 0.8
## They keep this far off the station's box on the first of their way, and look for another way in steps this far apart.
const STATION_CLEAR_M: float = 1000.0
const STATION_LOOK_M: float = 20000.0
const TURNS: Array[float] = [30.0, 60.0, 90.0]
const ROLLS: int = 8

const HOME: StringName = &"home"
const GATE: StringName = &"gate"
const AWAY: StringName = &"away"

## How near raiders let a hull come, m, by its type.
var hulls: Dictionary = {}

var _director: EncounterDirector = null
var _check_in_s: float = 0.0
# The raids on the run: {event: EncounterEvent, told: {ship id -> {pilot, way, goal}}}, `way` HOME, GATE or AWAY and `goal` where it leads.
var _routs: Array[Dictionary] = []


static func create(director: EncounterDirector, p_hulls: Dictionary) -> RaidFear:
	var made := RaidFear.new()
	made.name = "RaidFear"
	made.hulls = p_hulls
	made._director = director
	director.add_child(made)
	return made


## The `raiders_fear` table of a pools file; a bad row is left out with a warning.
static func parse(raw: Variant, path: String) -> Dictionary:
	var out: Dictionary = {}
	if not raw is Dictionary:
		return out
	for key: Variant in raw:
		var hull := StringName(str(key))
		if ShipCatalog.is_capital(hull) and (raw[key] is float or raw[key] is int) and float(raw[key]) > 0.0:
			out[hull] = float(raw[key])
		else:
			push_warning("EncounterDirector: %s: raiders_fear.%s must be meters by a capital's type" % [path, key])
	return out


## The ship the player flies when it is one they fear, else null.
func flown() -> CapitalShip:
	var seat := _director.services.ship as FlownCapital
	return seat.capital if seat != null and is_instance_valid(seat.capital) and hulls.has(seat.capital.type_id) else null


## Raids on the run now.
func running() -> int:
	return _routs.size()


## The ship raid `e` runs from now, or null: the one the player has changed to since it was sent, or the nearest that is too near.
func scare_of(e: EncounterEvent) -> CapitalShip:
	if hulls.is_empty():
		return null
	var his: CapitalShip = flown() if _director.services.player_alive else null
	if his != null and not e.met_feared:
		return his
	var at: PackedVector3Array = _places(e)
	var found: CapitalShip = null
	var least: float = 1.0
	for cap: CapitalShip in _feared():
		var from: Vector3 = TierDirector.flying_position(cap)
		for place: Vector3 in at:
			var share: float = place.distance_to(from) / float(hulls[cap.type_id])
			if share < least:
				least = share
				found = cap
	return found


## The raiders flying that run now, by `Targetable` id: those of the raids on the run, and those their carrier has called home.
func running_ids() -> Dictionary[int, bool]:
	var out: Dictionary[int, bool] = {}
	for r: Dictionary in _routs:
		for c: Combatant in _director.ships_of((r["event"] as EncounterEvent).index):
			out[c.targetable.get_instance_id()] = true
	# Only asks: a world without carriers gets no node for them.
	var jumps := _director.services.world.get_node_or_null(NodePath(CarrierJumps.NODE_NAME)) as CarrierJumps
	for run: CarrierRun in jumps.runs() if jumps != null else ([] as Array[CarrierRun]):
		if run.recalled_at_s >= 0.0 and Factions.is_hostile(Factions.EARTH_ALLIANCE, run.faction):
			for ship: RigidBody3D in run.fighters:
				var marker: Targetable = Targetable.of(ship) if is_instance_valid(ship) else null
				if marker != null:
					out[marker.get_instance_id()] = true
	return out


## Which way each of raid `e`'s raiders told so far is going, once it runs (the console, the tests).
func ways(e: EncounterEvent) -> Array:
	for r: Dictionary in _routs:
		if r["event"] == e:
			return (r["told"] as Dictionary).values().map(func(his: Dictionary) -> StringName: return his["way"])
	return []


## Raid `e` runs from now on.
func rout(e: EncounterEvent) -> void:
	if _routs.any(func(r: Dictionary) -> bool: return r["event"] == e):
		return
	_routs.append({"event": e, "told": {}})
	step()


func _physics_process(delta: float) -> void:
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	step()


## Keeps every raid on the run on its way out.
func step() -> void:
	for i: int in range(_routs.size() - 1, -1, -1):
		var left: Array[Combatant] = _director.ships_of((_routs[i]["event"] as EncounterEvent).index)
		if left.is_empty() and _director.ships.in_transit == 0:
			_routs.remove_at(i)
		else:
			_step(_routs[i], left)


func _step(r: Dictionary, left: Array[Combatant]) -> void:
	var zones: Array = _zones()
	var runs: Array[CarrierRun] = _carriers(r["event"], left)
	for run: CarrierRun in runs:
		run.rout(zones[0], zones[1])
	var told: Dictionary = r["told"]
	var gate: Jumpgate = _director.services.gates.gate() if _director.services.gates != null else null
	var leaving: Array[Combatant] = []
	var racks: Dictionary = _racks_left(runs, told, left)
	for c: Combatant in left:
		var pilot := c.driver.brain as AiPilot
		var id: int = c.ship.get_instance_id()
		if pilot == null or c.ship.has_meta(CarrierDock.DOCKED_META):
			continue
		var at: Vector3 = TierDirector.flying_position(c.ship)
		if pilot.context.carrier_wing:
			continue  # on his way out after the carrier
		if not told.has(id) or told[id]["pilot"] != pilot or pilot.context.order != AiContext.Order.FORM_HOLD_FIRE:
			told[id] = {"pilot": pilot, "way": &"", "goal": null}
			pilot.context.order = AiContext.Order.FORM_HOLD_FIRE  # nobody to form on: he attacks nothing and holds his fire
			pilot.context.objective_name = ""
		var his: Dictionary = told[id]
		var home: CarrierRun = _home_of(c.ship, runs)
		var was: StringName = his["way"]
		if was == AWAY or was == GATE and _is_clear(gate, at, zones):
			continue
		if was == GATE:
			gate.traffic.cancel(c.ship)
		if was != GATE and home != null and home.takes_home(at) and (was == HOME or int(racks[home]) > 0):
			racks[home] = int(racks[home]) - (0 if was == HOME else 1)
			_send_home(pilot, home.carrier, his)
		elif was != GATE and _is_clear(gate, at, zones):
			his["way"] = GATE
			leaving.append(c)
		else:
			his["way"] = AWAY
			_send_away(c, pilot, at, zones)
	if not leaving.is_empty():
		_send_through(gate, leaving, "raid %d" % (r["event"] as EncounterEvent).index)


# How many more raiders each of `runs`' carriers has a rack for than are on their way to her: a run -> a count.
func _racks_left(runs: Array[CarrierRun], told: Dictionary, left: Array[Combatant]) -> Dictionary:
	var out: Dictionary = {}
	for run: CarrierRun in runs:
		out[run] = run.carrier.pads.free_count() if run.carrier.pads != null else 0
		for c: Combatant in left:
			var his: Dictionary = told.get(c.ship.get_instance_id(), {})
			if his.get("way", &"") == HOME and run.fighters.has(c.ship) and not c.ship.has_meta(CarrierDock.DOCKED_META) \
					and not run.carrier.pads.is_handling(c.ship):
				out[run] = int(out[run]) - 1
	return out


# The run whose carrier `ship` belongs to while she is still there to come home to, or null.
static func _home_of(ship: Ship, runs: Array[CarrierRun]) -> CarrierRun:
	for run: CarrierRun in runs:
		if run.fighters.has(ship) and run.state != CarrierRun.State.LEAVING and not run.carrier.is_hulk():
			return run
	return null


# The ships raiders fear on the other side, in play and in working order.
func _feared() -> Array[CapitalShip]:
	var out: Array[CapitalShip] = []
	for node: Node in get_tree().get_nodes_in_group(CapitalShip.GROUP):
		var cap := node as CapitalShip
		if cap != null and hulls.has(cap.type_id) and Factions.is_hostile(Factions.RAIDERS, cap.faction) and not cap.is_hulk() \
				and not JumpCapability.is_destroyed(cap) and (cap.visible or cap.has_meta(TierDirector.TIER_META)):
			out.append(cap)
	return out


# Where they are and how far off raiders keep, as `[centers, radii]`.
func _zones() -> Array:
	var centers := PackedVector3Array()
	var radii := PackedFloat32Array()
	for cap: CapitalShip in _feared():
		centers.append(TierDirector.flying_position(cap))
		radii.append(float(hulls[cap.type_id]))
	return [centers, radii]


# Where raid `e`'s ships are, its carrier too.
func _places(e: EncounterEvent) -> PackedVector3Array:
	var out := PackedVector3Array()
	var left: Array[Combatant] = _director.ships_of(e.index)
	for c: Combatant in left:
		if not c.ship.has_meta(CarrierDock.DOCKED_META):
			out.append(TierDirector.flying_position(c.ship))
	for run: CarrierRun in _carriers(e, left):
		out.append(TierDirector.flying_position(run.carrier))
	return out


# The carriers at work for raid `e`, whose raiders in play are `left`.
func _carriers(e: EncounterEvent, left: Array[Combatant]) -> Array[CarrierRun]:
	var out: Array[CarrierRun] = []
	for run: CarrierRun in CarrierJumps.attach(_director.services.world).runs():
		if is_instance_valid(run.carrier) and (run == e.carrier_run or left.any(func(c: Combatant) -> bool: return run.fighters.has(c.ship))):
			out.append(run)
	return out


# Whether raiders at `at` can leave by `gate` without going near a ship they fear.
func _is_clear(gate: Jumpgate, at: Vector3, zones: Array) -> bool:
	if gate == null or gate.vortex == null or gate.global_position.distance_to(at) > GATE_REACH_M:
		return false
	return CarrierTactics.is_clear(at, gate.global_transform * gate.departure_point, zones[0], zones[1], CLEAR_SHARE) \
			and CarrierTactics.is_clear(at, gate.global_position, zones[0], zones[1], CLEAR_SHARE)


func _send_home(pilot: AiPilot, carrier: CapitalBody, his: Dictionary) -> void:
	var goal: Vector3 = carrier.global_position
	var world: WorldFrame = _director.services.world
	if his["way"] == HOME and goal.distance_to(world.universe_to_local(his["goal"])) < HOME_MOVED_M:
		return
	his["way"] = HOME
	his["goal"] = world.to_universe(goal)
	BehaviourFollowPath.attach(pilot, _route(goal, HOME_MPS))
	_dodge_toward(pilot, goal, WorldFrame.against_rest(world, carrier.linear_velocity))


func _send_through(gate: Jumpgate, leaving: Array[Combatant], label: String) -> void:
	var bodies: Array[Node3D] = []
	var calls: Array = []
	for c: Combatant in leaving:
		var pilot := c.driver.brain as AiPilot
		BehaviourFollowPath.attach(pilot, gate.departure_route(_director.services.world, RUN_MPS))
		_dodge_toward(pilot, gate.global_transform * gate.departure_point, Vector3.ZERO)
		bodies.append(c.ship)
		calls.append({"on_through": func(_ship: Node3D) -> void: _director.ships.release_ship(c, pilot)})
	gate.traffic.ask_departure(bodies, Callable(), {"per_ship": calls}, label)


func _send_away(c: Combatant, pilot: AiPilot, at: Vector3, zones: Array) -> void:
	var way: Vector3 = _way_out(at, zones)
	_director.ships.set_path(c, BehaviourFollowPath.attach(pilot, _route(at + way * AWAY_M, RUN_MPS)))
	_dodge_toward(pilot, at + way * AWAY_M, way * (RUN_MPS - EVADE_CLOSE_MPS))


# Straight to `goal` (World), whoever is in sight.
func _route(goal: Vector3, speed_mps: float) -> Route:
	var route := Route.new()
	route.name = "RUN"
	route.pace = Route.PACE_NONE
	route.yield_to_attack = false
	route.cruise_mps = speed_mps
	route.add(_director.services.world.to_universe(goal))
	return route


# While he evades he still makes for `goal`, which moves at `velocity` against the World's rest.
func _dodge_toward(pilot: AiPilot, goal: Vector3, velocity: Vector3) -> void:
	pilot.context.leader_link_position = _director.services.world.to_universe(goal)
	pilot.context.leader_link_velocity = velocity
	pilot.context.leash_m = 1.0


# Which way a raider at `at` runs: from those it fears, the nearest most, and round Babylon 5.
func _way_out(at: Vector3, zones: Array) -> Vector3:
	var way := Vector3.ZERO
	for center: Vector3 in zones[0]:
		way += (at - center) / maxf((at - center).length_squared(), 1.0)
	way = way.normalized() if not way.is_zero_approx() else Vector3.UP
	var station: Station = _director.services.traffic.station() if _director.services.traffic != null else null
	if station == null or _misses(station, at, way):
		return way
	var side: Vector3 = way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT).normalized()
	for turn: float in TURNS:
		for k: int in ROLLS:
			var bent: Vector3 = way.rotated(side.rotated(way, TAU * float(k) / float(ROLLS)), deg_to_rad(turn))
			if _misses(station, at, bent):
				return bent
	return way


static func _misses(station: Station, at: Vector3, way: Vector3) -> bool:
	var box := AABB(-station.half_extent, station.half_extent * 2.0).grow(STATION_CLEAR_M)
	var into: Transform3D = station.global_transform.affine_inverse()
	return box.has_point(into * at) or box.intersects_segment(into * at, into * (at + way * STATION_LOOK_M)) == null
