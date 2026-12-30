class_name RaidDefense
extends Node
## Leads the wings Babylon 5 has scrambled to a raid on it. The station is so long that a wing at its bays does not see raiders at the other
## end, so once a second its fighters' guard post is moved to the raider nearest the station, until the raid is over. The wing the player
## leads is his.
##
## `FreeFlightEvents`' child.

const CHECK_S: float = 1.0
## A raider farther from the station than this is still on its way: the wing waits for it at home.
const REACH_M: float = 12000.0
## They attack what is this near the post.
const POST_RADIUS_M: float = 6000.0

var services: GameServices = null
var events: FreeFlightEvents = null

var _check_in_s: float = 0.0
var _led: Array[AiContext] = []


static func create(p_services: GameServices, p_events: FreeFlightEvents) -> RaidDefense:
	var made := RaidDefense.new()
	made.name = "RaidDefense"
	made.services = p_services
	made.events = p_events
	p_events.add_child(made)
	return made


func _physics_process(delta: float) -> void:
	_check_in_s -= delta
	if _check_in_s > 0.0:
		return
	_check_in_s = CHECK_S
	step()


## Moves the defenders' post to the raid, or lets them go when there is none.
func step() -> void:
	for context: AiContext in _led:
		context.guard_post = null
	_led.clear()
	var station: Station = services.traffic.station() if services.traffic != null else null
	if station == null or services.wings == null:
		return
	var post: UniversePos = _nearest_raider(station)
	if post == null:
		return
	for wing_name: String in services.traffic.scramble_wings:
		for flight: Wing in services.wings.flights_of(wing_name):
			for c: Combatant in ([flight.leader] as Array[Combatant]) + flight.members():
				_send(c, post)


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
	var driver: AiPilotDriver = c.driver as AiPilotDriver if c != null and not c.is_player else null
	if driver == null or not driver.brain is AiPilot:
		return
	var pilot := driver.brain as AiPilot
	BehaviourGuard.attach(pilot, post, "", Vector3.ZERO, POST_RADIUS_M)
	_led.append(pilot.context)
