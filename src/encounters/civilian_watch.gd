class_name CivilianWatch
extends RefCounted
## What becomes of a civilian ship that raiders are after, as `FreeFlightEvent` names it: lost (destroyed, or held by them too long), safe
## (docked, or gone from play in one piece), "" while neither. Looked at once a second.

## Unhurt for this long, a ship that called for help is safe.
const CALM_S: float = 30.0

var _services: GameServices = null
var _marker: Targetable = null
var _body: Node3D = null
var _combatant: Combatant = null
var _brain: PilotBrain = null
var _lost: bool = false
var _hull: float = 1.0
var _hit_s: float = 0.0


func _init(services: GameServices, marker: Targetable) -> void:
	_services = services
	_marker = marker
	_body = marker.get_parent() as Node3D
	_combatant = services.ships.combatant_of(_body) if _body is Ship else null
	_brain = _combatant.driver.brain if _combatant != null and _combatant.driver != null else null
	_hull = marker.get_hull_fraction()
	_hit_s = SimClock.now()
	services.director.ship_destroyed.connect(_on_destroyed)


## Whether raiders may be sent at civilian `c`: not at one they have crippled already.
static func is_prey(services: GameServices, c: Combatant) -> bool:
	return c.damageable.is_active() and not c.ship.adrift and (services.stopped_ships == null or not services.stopped_ships.is_lost(c.ship))


## How it ended for the ship itself.
func fate() -> StringName:
	if _lost or not is_instance_valid(_body):
		return FreeFlightEvent.LOST
	if _services.stopped_ships != null and _services.stopped_ships.is_lost(_body):
		return FreeFlightEvent.LOST
	if _combatant != null:
		var flies: bool = _combatant.driver != null and _combatant.driver.brain == _brain and not _combatant.ship.inside_station
		return &"" if flies else FreeFlightEvent.SAFE
	var cap := _body as CapitalShip
	if cap == null:
		return &""
	if JumpCapability.is_destroyed(cap):
		return FreeFlightEvent.LOST
	return &"" if FleetGroup.is_in_the_way(cap) else FreeFlightEvent.SAFE  # a disabled one still waits for help


## The same, and safe too when nobody has hurt it for a while and it can still fly.
func step() -> StringName:
	var how: StringName = fate()
	if not how.is_empty():
		return how
	var hull: float = _marker.get_hull_fraction()
	if hull < _hull or StoppedShips.cannot_move(_body):
		_hit_s = SimClock.now()
	_hull = hull
	return FreeFlightEvent.SAFE if SimClock.now() - _hit_s >= CALM_S else &""


## Its marker while it is in play.
func marker() -> Targetable:
	return _marker if fate().is_empty() else null


func _on_destroyed(combatant: Combatant, _info: HitInfo) -> void:
	if combatant == _combatant:
		_lost = true
