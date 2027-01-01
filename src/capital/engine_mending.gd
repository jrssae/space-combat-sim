class_name EngineMending
extends RefCounted
## A tender's welder on a big ship's sections (`WeldWork`): their hull points, and on a civilian ship also the engines that were shot off a
## section that still stands. A warship's engines are gone for good, and so is a section that was destroyed.


## Puts `share` of section `section`'s points back, and as much of the engines shot off it. The hull points regained.
static func mend(ship: CapitalShip, section: String, share: float) -> float:
	for engine: CapitalPart in _dead_engines(ship, section):
		engine.hp = minf(engine.hp + share * engine.max_hp, engine.max_hp)
		if engine.hp >= engine.max_hp:
			engine.alive = true
			ship.damage.drive_changed.emit()
	return ship.damage.mend(section, share, ship.damageable.hull)


## Whether `mend` on section `section` still gets anything back.
static func mendable(ship: CapitalShip, section: String) -> bool:
	return ship.damage.mendable(section) or not _dead_engines(ship, section).is_empty()


## How much of section `section` is there, 0 to 1: its hull until that is whole, then an engine shot off it, then the whole ship's hull.
static func share_of(ship: CapitalShip, section: String) -> float:
	var s: CapitalSection = ship.damage.sections.get(section)
	if s != null and s.hp < s.max_hp:
		return s.fraction()
	var engines: Array[CapitalPart] = _dead_engines(ship, section)
	return ship.damage.hull_fraction() if engines.is_empty() else engines[0].fraction()


## Whether every engine that can be brought back runs, and any does.
static func all_run(ship: CapitalShip) -> bool:
	return ship.damage.engine_share() > 0.0 \
			and ship.damage.sections.keys().all(func(section: String) -> bool: return _dead_engines(ship, section).is_empty())


# The engines shot off section `section` that a welder brings back.
static func _dead_engines(ship: CapitalShip, section: String) -> Array[CapitalPart]:
	var out: Array[CapitalPart] = []
	if ship.civilian and ship.damage.section_stands(section):
		for engine: CapitalPart in ship.damage.engines.values():
			if not engine.alive and engine.section == section:
				out.append(engine)
	return out
