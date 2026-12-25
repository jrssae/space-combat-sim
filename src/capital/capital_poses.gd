class_name CapitalPoses
extends RefCounted
## When a capital's parts with two poses (`CapitalPosedPart`) close: they stand open, and close while anyone holds them closed. The
## ship itself does while it fights (`COMBAT`) and while a craft docks with it (`DOCKING`), looked at twice a second (`CapitalBrains`), near
## and in the low-attention tier alike; a mission, or whatever docks the ship itself, asks with `hold_closed`.
##
## A fight is its brain engaging, its pilot firing or a hit on it, until `calm_s` after the last of them (`capitals.json`, `poses`). A ship
## with no power leaves its parts as they are. They open at once when the ship goes back to its pool or is put back whole (`reset`).

const COMBAT: StringName = &"combat"
const DOCKING: StringName = &"docking"
const DEFAULT_CALM_S: float = 10.0

var parts: Array[CapitalPosedPart] = []

var _ship: CapitalShip = null
var _holders: Dictionary[StringName, bool] = {}
var _calm_s: float = DEFAULT_CALM_S
var _fought_s: float = -INF  # the last sign of a fight, sim time


## What moves `ship`'s parts; null for a hull that has none.
static func make(ship: CapitalShip) -> CapitalPoses:
	var out := CapitalPoses.new()
	for rotor: CapitalRotor in ship.rotors:
		if rotor is CapitalPosedPart:
			out.parts.append(rotor as CapitalPosedPart)
	if out.parts.is_empty():
		return null
	out._ship = ship
	out._calm_s = float(CapitalData.table("poses").get("calm_s", DEFAULT_CALM_S))
	ship.damageable.hit_taken.connect(func(_info: HitInfo) -> void: out._fought_s = SimClock.now())
	ship.damageable.hits_landed.connect(func(_summary: HitSummary) -> void: out._fought_s = SimClock.now())
	return out


## Looks at every one of `ships` that has such parts. `state_of(ship)` is `CapitalBrains.brain_state`.
static func step_all(ships: Array[CapitalShip], state_of: Callable) -> void:
	for ship: CapitalShip in ships:
		if ship.poses != null:
			ship.poses.look(StringName((state_of.call(ship) as Dictionary).get("state", &"")))


## Holds the parts closed for `who`, or lets go; they open once nobody does.
func hold_closed(who: StringName, on: bool) -> void:
	if on:
		_holders[who] = true
	else:
		_holders.erase(who)
	_tell()


## Whether they are closed or closing.
func is_shut() -> bool:
	return parts[0].shut


## Whether every part stands in the pose it was told.
func is_settled() -> bool:
	return parts.all(func(part: CapitalPosedPart) -> bool: return part.closed_share() == (1.0 if part.shut else 0.0))


## Whether the ship fights or has a craft docking, its brain in `state`: its parts go with it.
func look(state: StringName) -> void:
	var now: float = SimClock.now()
	if state == &"engage" or (_ship.pilot != null and _ship.pilot.weapons != null and _ship.pilot.weapons.held):
		_fought_s = now
	_set_holder(COMBAT, now - _fought_s < _calm_s)
	_set_holder(DOCKING, _ship.dock != null and _ship.dock.is_busy())
	_tell()


## Open at once, held by nobody.
func reset() -> void:
	_holders.clear()
	_fought_s = -INF
	for part: CapitalPosedPart in parts:
		part.put(false)


func describe() -> String:
	var share: float = parts[0].closed_share()
	var stands: String = ("closed" if is_shut() else "open") if is_settled() else "%s, %.0f %% closed" % ["closing" if is_shut() else "opening", 100.0 * share]
	return "%d parts %s%s" % [parts.size(), stands, "" if _holders.is_empty() else " (%s)" % ", ".join(PackedStringArray(_holders.keys()))]


func _set_holder(who: StringName, on: bool) -> void:
	if on:
		_holders[who] = true
	else:
		_holders.erase(who)


# Sends the parts to the pose they are asked for, when that changed.
func _tell() -> void:
	var shut: bool = not _holders.is_empty()
	if shut == is_shut() or not _ship.damage.has_power():
		return
	for part: CapitalPosedPart in parts:
		part.shut = shut
	var core: Object = _ship.surfaces.core
	if core != null and is_instance_valid(core):
		core.capital_close_parts(_ship.get_instance_id(), shut)
