class_name RaidDefense
extends Node
## Where Babylon 5's fighters fight raiders in free flight, looked at once a second; a fighter's guard post says it to its pilot.
##
## - **During a raid on the station** the wings it scrambled are led to it. The station is so long that a wing at its bays does not see
##   raiders at the other end, so their post is moved to the raider nearest the station until the raid is over.
## - **Raiders that run** (`RaidFear.running_ids`) are chased only so far (`chase_m`, the pools file's `defenders_chase_m`) from the
##   station, the gate, and the traffic's run between them. Farther out a fighter turns back: one of a wing to a place of its own off the
##   station, where it waits for the next raid, one of a patrol to its route. One that is hit out there fights back first.
##
## The wing the player leads is his: none of this is for it. `FreeFlightEvents`' child.

const NODE_NAME: String = "RaidDefense"
const CHECK_S: float = 1.0
## A raider farther from the station than this is still on its way: the wing waits for it at home.
const REACH_M: float = 12000.0
## They attack what is this near the post.
const POST_RADIUS_M: float = 6000.0
## A patrol that turned back goes for raiders again only this much nearer than it may chase them.
const CHASE_MARGIN_M: float = 2000.0
## One that turned back and is hit fights this long after the last hit, s: it dodges for the first few.
const DEFEND_S: float = 15.0
## Back this near its place, a fighter of a wing is free again.
const HOME_M: float = 1500.0
## The places of a wing off the station: how far from its hull, how far apart, and how many to a row.
const PLACE_OFF_M: float = 2500.0
const PLACE_GAP_M: float = 200.0
const PLACES_A_ROW: int = 4

var services: GameServices = null
var events: FreeFlightEvents = null
## How far from the station, the gate, and the run between them raiders that run are chased, m (0: no limit).
var chase_m: float = 0.0

var _check_in_s: float = 0.0
var _led: Array[AiContext] = []
# Those that turned back: a pilot -> its place (`UniversePos`), or null for one of a patrol, which has its route.
var _back: Dictionary[AiPilot, UniversePos] = {}


static func create(p_services: GameServices, p_events: FreeFlightEvents) -> RaidDefense:
	var made := RaidDefense.new()
	made.name = NODE_NAME
	made.services = p_services
	made.events = p_events
	p_events.add_child(made)
	return made


## How far `at` is from the run between the station at `station_at` and the gate at `gate_at` (the station's place without one), both
## ends included, m.
static func off_run_m(at: Vector3, station_at: Vector3, gate_at: Vector3) -> float:
	return at.distance_to(Geometry3D.get_closest_point_to_segment(at, station_at, gate_at))


## Fighters on their way back from a chase now.
func turned_back() -> int:
	return _back.size()


func _physics_process(delta: float) -> void:
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	step()


## Moves the defenders' post to the raid, or lets them go when there is none; then turns back whoever has chased too far.
func step() -> void:
	for context: AiContext in _led:
		context.guard_post = null
	_led.clear()
	var station: Station = services.traffic.station() if services.traffic != null else null
	if station == null or services.wings == null:
		_back.clear()
		return
	var post: UniversePos = _nearest_raider(station)
	if post != null:
		for wing_name: String in services.traffic.scramble_wings:
			for flight: Wing in services.wings.flights_of(wing_name):
				for c: Combatant in ([flight.leader] as Array[Combatant]) + flight.members():
					_send(c, post)
	if chase_m > 0.0:
		_limit_chases(station)


# Where the raider nearest `station` is; null for none within reach.
func _nearest_raider(station: Station) -> UniversePos:
	var nearest: UniversePos = null
	var nearest_m: float = REACH_M
	for event: FreeFlightEvent in events.open:
		if event.kind != FreeFlightEvent.STATION_RAID:
			continue
		for c: Combatant in event.raiders():
			var at: Vector3 = TierDirector.flying_position(c.ship)
			if at.distance_to(station.global_position) < nearest_m:
				nearest_m = at.distance_to(station.global_position)
				nearest = services.world.to_universe(at)
	return nearest


func _send(c: Combatant, post: UniversePos) -> void:
	var pilot: AiPilot = _pilot_of(c)
	if pilot == null:
		return
	_back.erase(pilot)  # the raid needs it
	BehaviourGuard.attach(pilot, post, "", Vector3.ZERO, POST_RADIUS_M)
	_led.append(pilot.context)


func _limit_chases(station: Station) -> void:
	var running: Dictionary[int, bool] = services.encounter_director.fear.running_ids()
	if running.is_empty() and _back.is_empty():
		return
	var gate: Jumpgate = services.gates.gate() if services.gates != null else null
	var gate_at: Vector3 = gate.global_position if gate != null else station.global_position
	var seen: Dictionary[AiPilot, bool] = {}
	for wing_name: String in LaunchDirector.WINGS:
		if services.launches == null or services.launches.wings.led_by_player(wing_name.to_upper()) != null:
			continue
		var k: int = 0
		for flight: Wing in services.wings.flights_of(wing_name):
			for c: Combatant in ([flight.leader] as Array[Combatant]) + flight.members():
				var pilot: AiPilot = _pilot_of(c)
				if pilot != null and flight.order == AiContext.Order.ENGAGE_AT_WILL and not pilot.context in _led:
					seen[pilot] = true
					_limit(c, pilot, running, off_run_m(TierDirector.flying_position(c.ship), station.global_position, gate_at), station, k)
				k += 1
	for c: Combatant in services.encounter_director.ships.patrols():
		var pilot: AiPilot = _pilot_of(c)
		if pilot != null:
			seen[pilot] = true
			_limit(c, pilot, running, off_run_m(TierDirector.flying_position(c.ship), station.global_position, gate_at), station, -1)
	for pilot: AiPilot in _back.keys():
		if not seen.has(pilot):
			_let_go(pilot)  # lost, docking, gone, or under other orders


# Turns `c`, `off_m` from the run, back or lets it go again; `place` is its number in its wing, negative for one of a patrol.
func _limit(c: Combatant, pilot: AiPilot, running: Dictionary[int, bool], off_m: float, station: Station, place: int) -> void:
	var driver := c.driver as AiPilotDriver
	var is_hit: bool = SimClock.now() - driver.last_hit_s <= DEFEND_S
	if not _back.has(pilot):
		var target: int = c.ship.targeting.selected_id()
		if off_m <= chase_m or is_hit or not (running.has(target) or target == 0 and place >= 0):
			return
		_back[pilot] = services.world.to_universe(_place_of(TierDirector.flying_position(c.ship), station, place)) if place >= 0 else null
	var home: UniversePos = _back[pilot]
	var is_back: bool = off_m <= chase_m - CHASE_MARGIN_M or running.is_empty()
	if home != null:
		is_back = TierDirector.flying_position(c.ship).distance_to(services.world.universe_to_local(home)) <= HOME_M
	if is_hit or is_back:
		_let_go(pilot)
	else:
		BehaviourGuard.attach(pilot, home if home != null else services.world.to_universe(station.global_position), "", Vector3.ZERO, POST_RADIUS_M)


func _let_go(pilot: AiPilot) -> void:
	_back.erase(pilot)
	pilot.context.guard_post = null


# Where number `k` of a wing that comes home from `from` waits (World): off the station's hull on that side, above the lanes.
static func _place_of(from: Vector3, station: Station, k: int) -> Vector3:
	var up: Vector3 = station.global_basis.y.normalized()
	var way: Vector3 = ((from - station.global_position).normalized() + up).normalized()
	var side: Vector3 = way.cross(station.global_basis.z).normalized()
	var beside: float = float(k % PLACES_A_ROW) - 0.5 * float(PLACES_A_ROW - 1)
	return station.global_position + way * (station.clear_reach(way) + PLACE_OFF_M + PLACE_GAP_M * floorf(float(k) / float(PLACES_A_ROW))) \
			+ side * beside * PLACE_GAP_M


# The pilot of `c` that takes a post, or null: none for the player, nor for one that the docking flies.
static func _pilot_of(c: Combatant) -> AiPilot:
	var driver: AiPilotDriver = c.driver as AiPilotDriver if c != null and not c.is_player and is_instance_valid(c.ship) else null
	var pilot: AiPilot = driver.brain as AiPilot if driver != null else null
	return pilot if pilot != null and not pilot.context.carrier_wing else null
