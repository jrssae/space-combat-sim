class_name CapitalLeavers
extends RefCounted
## Fleets of capital encounters that are on their way out while the next one is in play already (`CapitalEncounters`): each leaves by its own
## way once its bow is clear, and what is gone, far from the player or here for too long is freed. Looked at once a second.

## Whoever has not found a way out by then is let go once the player is this far off, s and m.
const LEAVING_S: float = 300.0
const FAR_M: float = 20000.0
## Ships still here this long after their event was over are stuck: they are let go wherever the player is, s.
const LEAVING_MOST_S: float = 900.0

var _services: GameServices = null
var _parties: Array[Party] = []


## The fleets of one event, with what they do and say to the end.
class Party extends RefCounted:
	var groups: Array[FleetGroup] = []
	var acts: CapitalEventActs = null
	var story: CapitalEventStory = null
	var for_s: float = 0.0


func _init(services: GameServices) -> void:
	_services = services


func count() -> int:
	return _parties.size()


## The fleets `groups` of an event leave from now on.
func take(groups: Array[FleetGroup], acts: CapitalEventActs, story: CapitalEventStory) -> void:
	var party := Party.new()
	party.groups = groups
	party.acts = acts
	party.story = story
	_parties.append(party)


## `elapsed_s` after the last look. Returns the wrecks of the fleets that are gone.
func step(elapsed_s: float) -> Array[CapitalShip]:
	var wrecks: Array[CapitalShip] = []
	for party: Party in _parties.duplicate():
		party.for_s += elapsed_s
		party.story.step()
		var here: Array[FleetGroup] = called_in(party.groups).filter(func(g: FleetGroup) -> bool:
			return g.state == FleetGroup.State.HERE and not g.leaving)
		if not here.is_empty() and party.acts.ready_to_leave():
			for group: FleetGroup in here:
				FleetSpawner.attach(_services).leave(group)
		party.acts.wait_to_leave()
		if is_over(_services, party.groups, party.for_s):
			_parties.erase(party)
			wrecks.append_array(take_back(_services, party.groups))
	return wrecks


## Frees them all now. Returns their wrecks.
func clear() -> Array[CapitalShip]:
	var wrecks: Array[CapitalShip] = []
	for party: Party in _parties:
		wrecks.append_array(take_back(_services, party.groups))
	_parties.clear()
	return wrecks


## Whether nothing keeps `groups`, `for_s` after they were told to leave: they are gone, far from the player or stuck.
static func is_over(services: GameServices, groups: Array[FleetGroup], for_s: float) -> bool:
	var transits: VortexTransits = VortexTransits.of(services.world)
	return called_in(groups).all(func(g: FleetGroup) -> bool: return FleetRelease.is_gone(g, transits)) \
			or nearest_m(services, groups) > (FAR_M if for_s > LEAVING_S else EncounterShips.RELEASE_M) or for_s > LEAVING_MOST_S


## Those of `groups` that were called in: one that joins when the player is near may never be.
static func called_in(groups: Array[FleetGroup]) -> Array[FleetGroup]:
	return groups.filter(func(g: FleetGroup) -> bool: return not g.is_parked())


## How near the nearest ship of `groups` is to the player, m: 0 while one is on its way in, INF with none in play.
static func nearest_m(services: GameServices, groups: Array[FleetGroup]) -> float:
	var out: float = INF
	var at: Vector3 = services.ship.global_position
	for group: FleetGroup in called_in(groups):
		if group.state != FleetGroup.State.HERE:
			return 0.0
		for ship: CapitalShip in group.live_capitals():
			out = minf(out, TierDirector.flying_position(ship).distance_to(at))
		for c: Combatant in group.live_craft():
			out = minf(out, TierDirector.flying_position(c.ship).distance_to(at))
	return out


## Frees all of `groups` but their wrecks, which it returns.
static func take_back(services: GameServices, groups: Array[FleetGroup]) -> Array[CapitalShip]:
	var wrecks: Array[CapitalShip] = []
	for group: FleetGroup in groups:
		wrecks.append_array(FleetRelease.hulks(group))
		FleetRelease.take_back(FleetSpawner.attach(services), group)
	return wrecks
