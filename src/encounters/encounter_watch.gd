class_name EncounterWatch
extends RefCounted
## When a raid is over, looked at once a second by `FreeFlightEvents`: every ship it sent is destroyed, home, adrift, or
## farther than `EncounterShips.FLOWN_OFF_M` from what it came for, for `OUT_S`; or the civilian it was after is lost or safe. A raid
## on the player goes on when it has destroyed his ship, for the raiders come after the next one, which may start far from them: it is
## over once they are down, home, or released, and lost.
## One whose raiders run from a ship they fear (`RaidFear`) is over at once, beaten off.
## A ship still on its carrier's cradles or on its way in has not come yet; when none has after `COME_S`, none will.

## How long each kind may last, s.
const MOST_S: Dictionary[StringName, float] = {FreeFlightEvent.RAID: 420.0, FreeFlightEvent.STATION_RAID: 600.0}
const OUT_S: float = 10.0
const COME_S: float = 180.0
## Raiders need this long after they come to see what waits for them, s: Control has called the raid by then, and its objective shows.
const NOTICE_S: float = 8.0

var _services: GameServices = null
# Returns the event's ships still in play, `Array[Combatant]`.
var _ships: Callable = Callable()
# Returns where what it came for is, World-local.
var _center: Callable = Callable()
var _civilian: CivilianWatch = null
var _station: Station = null
var _since_s: float = 0.0
var _seen: bool = false  # any of them in play, near or not
var _came: bool = false
var _out_since_s: float = -1.0
var _player_lost: bool = false
var _event: WeakRef = null  # the raid as free flight's event, which holds this watch
var _on_the_way: Callable = Callable()  # whether ships of a raid wait to come out of the gate
var _scare: Callable = Callable()  # sends the raid running when it must; returns the ship it runs from, or null
var _reinforce: Callable = Callable()  # brings the rest of a raid once the player flies a hull that larger ones come for


## Of a raid on `civilian` or `station`, or with neither of ships that come to the place `center` returns.
func _init(services: GameServices, ships: Callable, center: Callable, civilian: Combatant = null, station: Station = null) -> void:
	_services = services
	_ships = ships
	_center = center
	_civilian = CivilianWatch.new(services, civilian.targetable) if civilian != null else null
	_station = station
	_since_s = SimClock.now()


## `e`, which `director` has just started, is free flight's event in progress now; it came for `station`, for civilian `target` or, with
## neither, for the player.
static func begin(director: EncounterDirector, e: EncounterEvent, station: Station, target: Combatant) -> void:
	var services: GameServices = director.services
	var center := func() -> Vector3:
		if is_instance_valid(station):
			return station.global_position
		var about: Ship = target.ship if target != null and is_instance_valid(target.ship) else services.ship
		return TierDirector.flying_position(about)
	var watch := EncounterWatch.new(services, func() -> Array[Combatant]: return director.ships_of(e.index), center, target, station)
	var kind: StringName = FreeFlightEvent.STATION_RAID if station != null else FreeFlightEvent.RAID
	var event := FreeFlightEvent.new(kind, e.summary(), MOST_S[kind], func() -> StringName: return watch.step())
	event.subject = station.targetable if station != null else (target.targetable if target != null else null)
	event.entry = e.entry
	event.by_gate = e.by_gate
	event.attackers = func() -> Array[Combatant]: return director.ships_of(e.index)
	watch._on_the_way = func() -> bool: return director.ships.in_transit > 0
	watch._event = weakref(event)
	watch._scare = func() -> CapitalShip:
		var from: CapitalShip = director.fear.scare_of(e)
		if from != null:
			director.fear.rout(e)
		return from
	watch._reinforce = func() -> StringName: return director.raids.reinforce(e, station, target)
	if kind == FreeFlightEvent.RAID and target == null:
		event.hunts = Factions.RAIDERS
		services.player_died.connect(watch.lose_player)
	director.events.begin_event(event)


## The raid's prey was the player, and his ship is destroyed: they have their full time again for the next one.
func lose_player() -> void:
	var event: FreeFlightEvent = _event.get_ref()
	if event != null and event.how.is_empty():
		_player_lost = true
		event.most_s = event.age_s() + float(MOST_S[event.kind])


func step() -> StringName:
	var fate: StringName = _civilian.fate() if _civilian != null else &""
	if not fate.is_empty():
		if fate == FreeFlightEvent.LOST:
			_let_go()
		return fate
	if _station != null and (not is_instance_valid(_station) or not _station.has_power()):
		return FreeFlightEvent.LOST
	if _scare.is_valid() and SimClock.now() - _since_s >= NOTICE_S and _runs():
		return FreeFlightEvent.LOST if _player_lost else FreeFlightEvent.WON
	if _reinforce.is_valid() and _services.ship is FlownCapital and _services.player_alive:
		_bring_more()
	var ships: Array[Combatant] = _ships.call()
	var center: Vector3 = _center.call()
	var reach_m: float = INF if _player_lost else EncounterShips.FLOWN_OFF_M
	var active: bool = ships.any(func(c: Combatant) -> bool: return is_active(c, center, reach_m)) or (_on_the_way.is_valid() and _on_the_way.call())
	var now_s: float = SimClock.now()
	if active:
		_came = true
		_out_since_s = -1.0
		return &""
	_seen = _seen or not ships.is_empty()
	var none_left: bool = _seen and ships.is_empty()  # shot down on their way
	if not _came and not none_left and now_s - _since_s < COME_S:
		return &""
	if _out_since_s < 0.0:
		_out_since_s = now_s
	if now_s - _out_since_s < OUT_S:
		return &""
	return FreeFlightEvent.LOST if _player_lost else FreeFlightEvent.WON


# Raiders whose prey is lost have what they came for: they stay with it no longer.
func _let_go() -> void:
	for c: Combatant in _ships.call():
		var pilot := c.driver.brain as AiPilot
		if pilot != null:
			pilot.context.objective_name = ""


# Whether the raid runs from a ship its raiders fear; the event then says from which.
func _runs() -> bool:
	var from: CapitalShip = _scare.call()
	if from == null:
		return false
	var event: FreeFlightEvent = _event.get_ref()
	var seat := _services.ship as FlownCapital
	event.ran_from = from.targetable.display_name
	event.ran_from_him = seat != null and seat.capital == from
	return true


# The raid grows, as the one event it is: it has its full time again and is not over before the new ones are here.
func _bring_more() -> void:
	var how: StringName = _reinforce.call()
	if how == &"":
		return
	_came = false
	_seen = false
	_out_since_s = -1.0
	_since_s = SimClock.now()
	var event: FreeFlightEvent = _event.get_ref()
	event.most_s += event.age_s()
	FreeFlightEvents.of(_services).grew.emit(event, how)


## Whether `c` still flies, at most `reach_m` from what it came for.
static func is_active(c: Combatant, center: Vector3, reach_m: float) -> bool:
	return is_instance_valid(c.ship) and (c.damageable.is_active() or c.ship.has_meta(TierDirector.TIER_META)) and not c.ship.adrift \
			and not c.ship.has_meta(CarrierDock.DOCKED_META) and TierDirector.flying_position(c.ship).distance_to(center) <= reach_m
