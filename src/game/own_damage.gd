class_name OwnDamage
extends RefCounted
## The lines beside the own wireframe (`OwnDamageList`) for the ship flown, read again a few times a second: a capital has dozens of parts.

const EVERY_S: float = 0.2

var _lines: Array[Dictionary] = []
var _of: int = 0
var _at_s: float = -INF


func of(ship: Ship, combatant: Combatant) -> Array[Dictionary]:
	var now_s: float = SimClock.now()
	if ship.get_instance_id() == _of and absf(now_s - _at_s) < EVERY_S:
		return _lines
	_of = ship.get_instance_id()
	_at_s = now_s
	var seat := ship as FlownCapital
	if seat != null:
		_lines = OwnDamageList.of_capital(seat.capital.damage, seat.weapons)
	else:
		_lines = OwnDamageList.of_craft(combatant.damageable.zones.layout, combatant.damageable.zone_severities(), combatant.parts)
	return _lines
