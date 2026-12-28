class_name StandingMaydays
extends RefCounted
## Which civilian ship under fire calls for help now. Pure: `PlayerStanding` gives the civilians in his hearing once a second. A ship
## is under fire when its hull has lost points since the last look with an enemy of its about. The radio carries one such call each
## `gap_s`, and none from the same ship again within `ship_gap_s`; the ship that lost most calls.

## `marker`'s ship has called, or will as soon as the radio is free.
signal calls_out(marker: Targetable)

## A civilian ship in play as this reads it.
class Civilian extends RefCounted:
	var marker: Targetable = null
	var id: int = 0
	## Its hull, 0 to 1.
	var hull: float = 1.0
	## Whether an enemy of its is in reach of it.
	var hunted: bool = false

	func _init(p_marker: Targetable, p_id: int, p_hull: float, p_hunted: bool) -> void:
		marker = p_marker
		id = p_id
		hull = p_hull
		hunted = p_hunted

## Less of a hull than this is no hit.
const HULL_EPS: float = 1e-5

var _hulls: Dictionary[int, float] = {}
var _called_s: Dictionary[int, float] = {}
var _last_s: float = -INF


## The ship that calls now, or null. It has not called until `called` says so: the radio may have no room.
func step(ships: Array[Civilian], gap_s: float, ship_gap_s: float, now_s: float) -> Civilian:
	var best: Civilian = null
	var most: float = HULL_EPS
	var hulls: Dictionary[int, float] = {}
	for ship: Civilian in ships:
		hulls[ship.id] = ship.hull
		var lost: float = float(_hulls.get(ship.id, ship.hull)) - ship.hull
		if lost > most and ship.hunted and ship.hull > 0.0 and now_s - float(_called_s.get(ship.id, -INF)) >= ship_gap_s:
			best = ship
			most = lost
	_hulls = hulls
	return best if now_s - _last_s >= gap_s else null


func called(ship: Civilian, now_s: float) -> void:
	_called_s[ship.id] = now_s
	_last_s = now_s
	calls_out.emit(ship.marker)


## Another ship flies the body of `id` now.
func forget_ship(id: int) -> void:
	_hulls.erase(id)
	_called_s.erase(id)


func forget() -> void:
	_hulls.clear()
	_called_s.clear()
	_last_s = -INF
