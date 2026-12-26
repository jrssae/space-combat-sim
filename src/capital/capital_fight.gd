class_name CapitalFight
extends RefCounted
## Whether a capital is in a fight: its brain engages, its pilot fires or it was hit, until `calm_s` after the last of them
## (`capitals.json`, `poses`). Its parts with two poses close for it (`CapitalPoses`), and its dock lets craft go without waiting
## (`DockCollars`).

const DEFAULT_CALM_S: float = 10.0

var _ship: CapitalShip = null
var _calm_s: float = DEFAULT_CALM_S
var _last_s: float = -INF  # the last sign of it, sim time


func _init(ship: CapitalShip) -> void:
	_ship = ship
	_calm_s = float(CapitalData.table("poses").get("calm_s", DEFAULT_CALM_S))
	ship.damageable.hit_taken.connect(func(_info: HitInfo) -> void: _last_s = SimClock.now())
	ship.damageable.hits_landed.connect(func(_summary: HitSummary) -> void: _last_s = SimClock.now())


## Looks at its brain, in `state`, and at its pilot's trigger.
func look(state: StringName) -> void:
	if state == &"engage" or (_ship.pilot != null and _ship.pilot.weapons != null and _ship.pilot.weapons.held):
		_last_s = SimClock.now()


func is_on() -> bool:
	return SimClock.now() - _last_s < _calm_s


func reset() -> void:
	_last_s = -INF
