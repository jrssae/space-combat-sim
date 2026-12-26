class_name LinerShuttles
extends RefCounted
## The shuttles of the station's Asimov liners (`LinerTraffic`): its hangar's own craft (`CapitalHangar.launch`, `recall`). Let
## go ahead of the bay they get a civilian pilot and become a docking ship of the traffic (`StationTraffic.adopt_docking`);
## behind the inner doors they are kept inside the station, hidden by its walls, then sent out as an undocking ship and flown
## home, twice a visit. The traffic's hooks come in as Callables; what else a step needs is given per call.

const CIVILIAN_AI: Dictionary = {"type": "ai", "profile": "civilian"}
## A shuttle this near its liner's bow is handed to the hangar, m.
const HAND_OVER_M: float = 400.0
## A shuttle kept inside the station lies this far behind the docking bay's void, in the hull, m.
const INSIDE_DEEP_M: float = 400.0
## A launch the bay has not finished after this long is called off when the liner's stay is over, s.
const LAUNCH_LIMIT_S: float = 90.0
## The second shuttle leaves this long after the first, s.
const STAGGER_S: float = 45.0

## How far ahead of its liner's bow a shuttle is handed over, m.
var home_ahead_m: float = 500.0
## How long a shuttle waits inside the station, and aboard between its trips, s (least, most).
var inside_s: Vector2 = Vector2(45.0, 90.0)
var aboard_s: Vector2 = Vector2(40.0, 80.0)
## Shuttle trips flown home.
var trips_flown: int = 0

var _visits: Array[LinerVisit] = []
var _adopt: Callable
var _send_out: Callable
var _forget: Callable


func _init(visits: Array[LinerVisit], adopt: Callable, send_out: Callable, forget: Callable) -> void:
	_visits = visits
	_adopt = adopt
	_send_out = send_out
	_forget = forget


## 0..1 from the session seed, what is drawn and its index.
static func unit(seed_value: int, what: String, index: int) -> float:
	return float(hash([seed_value, "liner " + what, index])) / 4294967296.0


## Whether the shuttle's ship still flies for us (a destroyed one went back to its pool).
static func flies(s: Dictionary) -> bool:
	var c: Combatant = s.get("combatant")
	return c != null and is_instance_valid(c.ship) and c.driver != null and c.driver.brain == s["brain"] \
			and not c.damageable.hull.destroyed


## A shuttle kept inside meets the world again.
static func restore(s: Dictionary) -> void:
	var kept: Dictionary = s.get("kept", {})
	var c: Combatant = s.get("combatant")
	if kept.is_empty() or c == null or not is_instance_valid(c.ship):
		return
	c.ship.collision_layer = int(kept["layer"])
	c.ship.collision_mask = int(kept["mask"])
	c.ship.custom_integrator = false
	c.ship.clamped = false
	s["kept"] = {}


## The liner called `liner_name`, or null.
func visit_named(liner_name: String) -> LinerVisit:
	for visit: LinerVisit in _visits:
		if visit.name == liner_name:
			return visit
	return null


## A new liner's hangar is driven from here: its launches, recoveries and refusals, and a record for each craft `aboard`.
func board(visit: LinerVisit, liner: CapitalShip, aboard: Dictionary, services: GameServices) -> void:
	liner.hangar.auto = false
	liner.hangar.launched.connect(_on_launched.bind(visit, services))
	liner.hangar.recovered.connect(_on_recovered.bind(visit, services))
	liner.hangar.gave_up.connect(_on_gave_up.bind(visit))
	var k: int = 0
	for type: Variant in aboard:
		for n: int in int(aboard[type]):
			visit.shuttles.append({"type": StringName(type), "leg": LinerVisit.ABOARD, "trip": 0, "wait_s": 10.0 + STAGGER_S * float(k),
					"visit": visit.name, "combatant": null, "brain": null, "entry": {}})
			k += 1


## Holds every shuttle that waits inside the station where it is kept.
func keep_all_inside(services: GameServices, station: Station, plan: DockingPlan) -> void:
	for visit: LinerVisit in _visits:
		for s: Dictionary in visit.shuttles:
			if s["leg"] == LinerVisit.INSIDE:
				_keep_inside(s, services, station, plan)


## A shuttle of ours is through the station's inner doors and they have shut: it waits inside, out of everyone's way.
func shuttle_inside(entry: Dictionary, services: GameServices, station: Station, plan: DockingPlan) -> void:
	var s: Dictionary = _shuttle_of(entry)
	if s.is_empty():
		entry.erase("liner")
		return
	var ship: Ship = (s["combatant"] as Combatant).ship
	s["kept"] = {"layer": ship.collision_layer, "mask": ship.collision_mask}
	ship.collision_layer = 0
	ship.collision_mask = 0
	ship.custom_integrator = true
	ship.clamped = true
	ship.inside_station = true
	entry["kind"] = &"shuttle"
	entry["state"] = &"inside"
	s["leg"] = LinerVisit.INSIDE
	s["wait_s"] = lerpf(inside_s.x, inside_s.y, unit(_seed(services), "inside " + String(s["type"]), hash([s["visit"], s["trip"]])))
	_keep_inside(s, services, station, plan)


## A shuttle of ours is clear of the station's lane: it flies home to its liner instead of leaving. False when it has no
## liner to go to (it leaves as any civilian does).
func take_home(entry: Dictionary, world: WorldFrame) -> bool:
	var s: Dictionary = _shuttle_of(entry)
	var visit: LinerVisit = visit_named(str(entry.get("liner", "")))
	if s.is_empty() or visit == null or not LinerTraffic.liner_fit(visit):
		entry.erase("liner")
		return false
	entry["kind"] = &"shuttle"
	entry["state"] = &"home"
	s["leg"] = LinerVisit.HOME
	var c: Combatant = s["combatant"]
	var route := Route.new()
	route.name = "TO %s" % visit.name.to_upper()
	route.pace = Route.PACE_NONE
	route.lane = true
	route.cruise_mps = TrafficPlaces.TRANSIT_CRUISE_MPS
	route.add_lane(world.to_universe(c.ship.global_position))
	route.add_lane(world.to_universe(_home_point(visit)), 1.0e9)
	BehaviourFollowPath.attach(s["brain"] as AiPilot, route)
	return true


## One shuttle, twice a second: its waits run down, it is launched for its next trip, sent out of the station when the bay
## is free, and handed to the hangar once it is back at its liner's bow. `lanes_ready` and `lane_taken` ask the traffic.
func step(visit: LinerVisit, s: Dictionary, dt: float, services: GameServices, sheltering: bool, lanes_ready: Callable,
		lane_taken: Callable) -> void:
	var leg: StringName = s["leg"]
	if leg == LinerVisit.DONE or leg == LinerVisit.LOST:
		return
	var c: Combatant = s.get("combatant")
	if c != null and not flies(s):
		_lose(s)
		return
	s["wait_s"] = maxf(float(s["wait_s"]) - dt, 0.0)
	match leg:
		LinerVisit.ABOARD:
			# No trip starts once the stay is over, while Control shelters the civilians or the station takes nobody.
			if float(s["wait_s"]) <= 0.0 and visit.held_s < visit.stay_s and not sheltering and lanes_ready.call():
				services.ensure_free(s["type"], 1)
				if visit.ship.hangar.launch(s["type"], 1) > 0:
					s["leg"] = LinerVisit.LAUNCHING
					s["wait_s"] = LAUNCH_LIMIT_S
		LinerVisit.LAUNCHING:
			if not visit.ship.hangar.is_launching():
				s["leg"] = LinerVisit.ABOARD  # the bay sent nothing (no craft free in the pool): asked again
				s["wait_s"] = 10.0
			elif float(s["wait_s"]) <= 0.0 and visit.held_s >= visit.stay_s:
				# The bay never let it go (a lost bay, a jammed door) and the liner is due out: it stays aboard.
				visit.ship.hangar.empty()
				s["leg"] = LinerVisit.ABOARD
		LinerVisit.INSIDE:
			var dark: bool = not services.far_props.station.has_power()  # let out off the bow: neither its wait nor the lane matters
			if dark or (float(s["wait_s"]) <= 0.0 and not sheltering and not lane_taken.call()):
				restore(s)
				s["leg"] = LinerVisit.FROM_STATION
				_send_out.call(s["entry"])
		LinerVisit.HOME:
			if c.ship.global_position.distance_to(_home_point(visit)) < HAND_OVER_M \
					and visit.ship.hangar.recall(c.ship, s["type"]):
				c.targetable.broadcast_range_m = 0.0
				s["leg"] = LinerVisit.BERTHING


## The traffic entry of shuttle `s`, flying home to a liner that has lost the bay for it: from here on it is a civilian like any other,
## and the liner no longer waits for it. Empty for every other shuttle.
func strand(visit: LinerVisit, s: Dictionary) -> Dictionary:
	if s["leg"] != LinerVisit.HOME or not flies(s) or visit.ship.hangar.takes_home(s["type"]):
		return {}
	var entry: Dictionary = s["entry"]
	entry.erase("liner")
	_close(s)
	return entry


# The hangar let a craft go ahead of the bay: it gets a civilian pilot and joins the docking bay's queue, as a civilian on its
# own when its liner was lost meanwhile.
func _on_launched(craft: Ship, visit: LinerVisit, services: GameServices) -> void:
	if not is_instance_valid(visit.ship):
		return
	for out: Dictionary in visit.ship.hangar.craft_out():
		if out["ship"] != craft:
			continue
		for s: Dictionary in visit.shuttles:
			if s["leg"] == LinerVisit.LAUNCHING and s["type"] == out["type"]:
				_send_to_station(visit, s, out["combatant"] as Combatant, services)
				if not visit.in_play():
					(s["entry"] as Dictionary).erase("liner")
				return


func _send_to_station(visit: LinerVisit, s: Dictionary, c: Combatant, services: GameServices) -> void:
	var world: WorldFrame = services.world
	var made: Dictionary = BrainFactory.from_behaviour(CIVILIAN_AI, world.to_universe(c.ship.global_position),
			hash([_seed(services), "liner shuttle", visit.name, s["type"], s["trip"]]))
	if not bool(made.get("ok", false)) or c.driver == null:
		push_error("LinerTraffic: no pilot for %s: %s" % [c.display_name, made.get("error", "no driver")])
		_lose(s)
		return
	c.driver.brain = made["brain"] as PilotBrain
	c.ship.tier_exempt = true
	c.targetable.broadcast_range_m = ShipPool.CIVILIAN_BROADCAST_RANGE_M
	s["combatant"] = c
	s["brain"] = made["brain"]
	s["leg"] = LinerVisit.TO_STATION
	s["entry"] = _adopt.call(c, made["brain"] as PilotBrain, {"liner": visit.name})


# The hangar took a shuttle back into the bay: one trip flown; it waits aboard for the next, or is finished.
func _on_recovered(_craft: Ship, type: StringName, visit: LinerVisit, services: GameServices) -> void:
	for s: Dictionary in visit.shuttles:
		if s["leg"] == LinerVisit.BERTHING and s["type"] == type:
			_forget.call(s["entry"])
			s["combatant"] = null
			s["brain"] = null
			s["entry"] = {}
			s["trip"] = int(s["trip"]) + 1
			trips_flown += 1
			s["leg"] = LinerVisit.DONE if int(s["trip"]) >= LinerVisit.TRIPS.size() else LinerVisit.ABOARD
			s["wait_s"] = lerpf(aboard_s.x, aboard_s.y, unit(_seed(services), "aboard " + String(type), hash([visit.name, s["trip"]])))
			return


# The hangar could not take it in: it is asked again from the bow.
func _on_gave_up(craft: Ship, visit: LinerVisit) -> void:
	for s: Dictionary in visit.shuttles:
		var c: Combatant = s.get("combatant")
		if s["leg"] == LinerVisit.BERTHING and c != null and c.ship == craft:
			s["leg"] = LinerVisit.HOME


func _lose(s: Dictionary) -> void:
	_forget.call(s["entry"])
	_close(s)


# The visit has done with shuttle `s`.
func _close(s: Dictionary) -> void:
	s["leg"] = LinerVisit.LOST
	s["combatant"] = null
	s["brain"] = null
	s["entry"] = {}


# Holds a shuttle that waits inside the station where nothing sees or meets it: in the hull, behind the bay's void.
func _keep_inside(s: Dictionary, services: GameServices, station: Station, plan: DockingPlan) -> void:
	var c: Combatant = s.get("combatant")
	if station == null or plan == null or c == null or not is_instance_valid(c.ship):
		return
	var inward: Vector3 = (plan.airlock - plan.mouth).normalized()
	c.ship.global_transform = Transform3D(station.global_basis.orthonormalized(),
			station.global_transform * (plan.airlock + inward * INSIDE_DEEP_M))
	c.ship.linear_velocity = services.world.anchored_velocity()
	c.ship.angular_velocity = Vector3.ZERO
	c.ship.inside_station = true


func _shuttle_of(entry: Dictionary) -> Dictionary:
	var visit: LinerVisit = visit_named(str(entry.get("liner", "")))
	if visit == null:
		return {}
	for s: Dictionary in visit.shuttles:
		if is_same(s["entry"], entry):
			return s
	return {}


# Where a shuttle coming home is handed to the hangar: ahead of the liner's bow, on its axis.
func _home_point(visit: LinerVisit) -> Vector3:
	return visit.ship.global_transform * Vector3(0.0, 0.0, -(visit.ship.half_extents().z + home_ahead_m))


static func _seed(services: GameServices) -> int:
	return services.scenario_seed if services != null else 0
