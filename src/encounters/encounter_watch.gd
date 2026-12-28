class_name EncounterWatch
extends RefCounted
## When a raid or a patrol is over, looked at once a second by `FreeFlightEvents`: every ship it sent is destroyed, home, adrift, or
## farther than `EncounterDirector.FLOWN_OFF_M` from what it came for, for `OUT_S`; or the civilian it was after is lost or safe.
## A ship still on its carrier's cradles or on its way in has not come yet; when none has after `COME_S`, none will.

## How long each kind may last, s.
const MOST_S: Dictionary[StringName, float] = {FreeFlightEvent.RAID: 420.0, FreeFlightEvent.STATION_RAID: 600.0, FreeFlightEvent.PATROL: 300.0}
const OUT_S: float = 10.0
const COME_S: float = 180.0

var _services: GameServices = null
# Returns the event's ships still in play, `Array[Combatant]`.
var _ships: Callable = Callable()
# Returns where what it came for is, World-local.
var _center: Callable = Callable()
var _civilian: Combatant = null
var _brain: PilotBrain = null
var _since_s: float = 0.0
var _came: bool = false
var _out_since_s: float = -1.0
var _lost: bool = false


## Of a raid on `civilian`, or with none of ships that come to the place `center` returns.
func _init(services: GameServices, ships: Callable, center: Callable, civilian: Combatant = null) -> void:
	_services = services
	_ships = ships
	_center = center
	_civilian = civilian
	_brain = civilian.driver.brain if civilian != null and civilian.driver != null else null
	_since_s = SimClock.now()
	if civilian != null:
		services.director.ship_destroyed.connect(_on_destroyed)


## `e`, which `director` has just started, is free flight's event in progress now; it came for `station`, for civilian `target` or, with
## neither, for the player.
static func begin(director: EncounterDirector, e: EncounterEvent, station: Station, target: Combatant) -> void:
	var services: GameServices = director.services
	var center := func() -> Vector3:
		if is_instance_valid(station):
			return station.global_position
		var about: Ship = target.ship if target != null and is_instance_valid(target.ship) else services.ship
		return TierDirector.flying_position(about)
	var watch := EncounterWatch.new(services, func() -> Array[Combatant]: return director.ships_of(e.index), center, target)
	var kind: StringName = FreeFlightEvent.PATROL if e.kind == &"patrol" else (FreeFlightEvent.STATION_RAID if station != null else FreeFlightEvent.RAID)
	var event: FreeFlightEvent = director.events.begin(kind, e.summary(), MOST_S[kind], func() -> StringName: return watch.step())
	event.subject = station.targetable if station != null else (target.targetable if target != null else null)


func step() -> StringName:
	if _civilian != null:
		if _lost or _services.stopped_ships != null and _services.stopped_ships.is_lost(_civilian.ship):
			return FreeFlightEvent.LOST
		if not is_instance_valid(_civilian.ship) or _civilian.driver == null or _civilian.driver.brain != _brain \
				or _civilian.ship.has_meta(CarrierDock.DOCKED_META):
			return FreeFlightEvent.SAFE
	var ships: Array[Combatant] = _ships.call()
	var center: Vector3 = _center.call()
	var active: bool = ships.any(func(c: Combatant) -> bool: return is_active(c, center))
	var now_s: float = SimClock.now()
	if active:
		_came = true
		_out_since_s = -1.0
		return &""
	if not _came and now_s - _since_s < COME_S:
		return &""
	if _out_since_s < 0.0:
		_out_since_s = now_s
	return FreeFlightEvent.WON if now_s - _out_since_s >= OUT_S else &""


## Whether `c` still flies about what it came for.
static func is_active(c: Combatant, center: Vector3) -> bool:
	return is_instance_valid(c.ship) and (c.damageable.is_active() or c.ship.has_meta(TierDirector.TIER_META)) and not c.ship.adrift \
			and not c.ship.has_meta(CarrierDock.DOCKED_META) and TierDirector.flying_position(c.ship).distance_to(center) <= EncounterDirector.FLOWN_OFF_M


func _on_destroyed(combatant: Combatant, _info: HitInfo) -> void:
	if combatant == _civilian:
		_lost = true
