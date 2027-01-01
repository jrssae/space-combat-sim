class_name LaunchStop
extends RefCounted
## Whether a jump stops the launches of one carrier, its hangar's (`CapitalHangar`) or its racks' (`WarshipRacks`), and which wings it
## stopped: those still waiting stay aboard, ready, and no more are queued. A craft already on its way out goes on.

## The pilot who flies the ship is jumping, with it or from it (`JumpLaunchStop`).
var held: bool = false

var _wings: Array[int] = []  # whose launch was called off or refused since `take`


## The launch stop of `ship`'s hangar or racks, null for a ship with neither.
static func of(ship: CapitalShip) -> LaunchStop:
	if ship == null:
		return null
	var racks: WarshipRacks = WarshipRacks.of(ship)
	return racks.stop if racks != null else ship.hangar.stop if ship.hangar != null else null


## Calls off all of `ship` that still waits to launch.
static func clear(ship: CapitalShip) -> void:
	if WarshipRacks.of(ship) != null:
		WarshipRacks.of(ship).call_off_launches()
	elif ship.hangar != null:
		ship.hangar.stop.call_off(ship.hangar)


## Whether `ship` launches nobody now. `jumping`: its own captain is about to leave; with a pilot aboard only the pilot's jump counts, so
## one that is called off frees the launches while the point stands open.
func holds(ship: CapitalShip, jumping: bool) -> bool:
	return held if ship.pilot != null else jumping


## Whether an order to launch `count` of `wing` is refused; that is noted.
func turns_away(ship: CapitalShip, jumping: bool, wing: int, count: int = 1) -> bool:
	if count <= 0 or not holds(ship, jumping):
		return false
	note(wing)
	return true


## `hangar`'s launches still waiting go back aboard.
func call_off(hangar: CapitalHangar) -> void:
	for wing: int in hangar.wing_count():
		var waiting: int = hangar.rules.waiting_of(wing)
		note(wing, waiting)
		if waiting > 0 and hangar._wings_gone.has(wing) and hangar.wings.list[wing].crew.is_empty():
			hangar._wings_gone.erase(wing)  # none of it left: it is whole and aboard
			hangar.wings_out -= 1
	hangar._clear_queues()


## `count` of `wing` were to launch, and stay aboard.
func note(wing: int, count: int = 1) -> void:
	if count > 0 and not _wings.has(wing):
		_wings.append(wing)


## The wings noted since it was last asked.
func take() -> Array[int]:
	var out: Array[int] = _wings
	_wings = []
	return out
