class_name CapitalPoses
extends RefCounted
## When a capital's parts with two poses (`CapitalPosedPart`) open and close, looked at twice a second (`CapitalBrains`), near and in the
## low-attention tier alike.
##
## - Parts built open stand open, and close while anyone holds them closed. The ship itself does while it fights (`COMBAT`) and while a
##   craft docks with it (`DOCKING`); a mission, or whatever docks the ship itself, asks with `hold_closed`.
## - Parts built closed (a mining ship's hold) stand closed, and open only by order (`order_open`), once the ship lies still. The same
##   holders close them again, and so does a brain that sends the ship anywhere (`LEAVING`). Until such parts are shut the ship can
##   neither fly nor jump (`stands_open`), it holds still.
##
## A fight is its brain engaging, its pilot firing or a hit on it, until `calm_s` after the last of them (`capitals.json`, `poses`). A ship
## with no power leaves its parts as they are. They go back to how they were built at once when the ship goes back to its pool or is put back
## whole (`reset`).

const COMBAT: StringName = &"combat"
const DOCKING: StringName = &"docking"
const LEAVING: StringName = &"leaving"
const DEFAULT_CALM_S: float = 10.0
## A ship slower than this against its frame lies still enough to open, m/s.
const DEFAULT_STILL_MPS: float = 2.0
## The brain's states in which a ship stays where it is.
const STAYING: Array[StringName] = [&"", &"idle", &"hold"]

var parts: Array[CapitalPosedPart] = []

var _ship: CapitalShip = null
var _holders: Dictionary[StringName, bool] = {}
var _calm_s: float = DEFAULT_CALM_S
var _still_mps: float = DEFAULT_STILL_MPS
var _fought_s: float = -INF  # the last sign of a fight, sim time
var _built_shut: bool = false
var _ordered_open: bool = false
var _keeps_still: bool = false  # the helm has orders to lie still, its brain waiting
var _runs: Array[bool] = [false, false]  # what turns in the hold: whether it goes, and whether the hold stands open


## What moves `ship`'s parts; null for a hull that has none.
static func make(ship: CapitalShip) -> CapitalPoses:
	var out := CapitalPoses.new()
	for rotor: CapitalRotor in ship.rotors:
		if rotor is CapitalPosedPart:
			out.parts.append(rotor as CapitalPosedPart)
	if out.parts.is_empty():
		return null
	out._ship = ship
	out._built_shut = out.parts[0].is_built_shut()
	var rules: Dictionary = CapitalData.table("poses")
	out._calm_s = float(rules.get("calm_s", DEFAULT_CALM_S))
	out._still_mps = float(rules.get("still_mps", DEFAULT_STILL_MPS))
	for rotor: CapitalRotor in ship.rotors:
		rotor.run(false, false)
	ship.damageable.hit_taken.connect(func(_info: HitInfo) -> void: out._fought_s = SimClock.now())
	ship.damageable.hits_landed.connect(func(_summary: HitSummary) -> void: out._fought_s = SimClock.now())
	return out


## Looks at every one of `ships` that has such parts. `state_of(ship)` is `CapitalBrains.brain_state`.
static func step_all(ships: Array[CapitalShip], state_of: Callable) -> void:
	for ship: CapitalShip in ships:
		if ship.poses != null:
			var brain: Dictionary = state_of.call(ship)
			ship.poses.look(&"withdraw" if bool(brain.get("withdraw_asked", false)) else StringName(brain.get("state", &"")))


## Holds the parts closed for `who`, or lets go; they open once nobody does.
func hold_closed(who: StringName, on: bool) -> void:
	_set_holder(who, on)
	_tell()


## Orders a ship whose parts stand closed to open them where it lies, or to close them; it stops first. False when its parts do not go
## by order.
func order_open(on: bool) -> bool:
	if not _built_shut:
		return false
	_ordered_open = on
	_tell()
	return true


## Whether they are ordered open (`order_open`), however they stand.
func is_ordered_open() -> bool:
	return _ordered_open


## Whether they are closed or closing.
func is_shut() -> bool:
	return parts[0].shut


## Whether every part stands in the pose it was told.
func is_settled() -> bool:
	return parts.all(func(part: CapitalPosedPart) -> bool: return part.closed_share() == (1.0 if part.shut else 0.0))


## Whether the ship is one that flies closed and is not closed: it can neither fly nor jump.
func stands_open() -> bool:
	return _built_shut and not (is_shut() and is_settled())


## Whether the ship fights or has a craft docking, its brain in `state`: its parts go with it.
func look(state: StringName) -> void:
	var now: float = SimClock.now()
	if state == &"engage" or (_ship.pilot != null and _ship.pilot.weapons != null and _ship.pilot.weapons.held):
		_fought_s = now
	_set_holder(COMBAT, now - _fought_s < _calm_s)
	_set_holder(DOCKING, _ship.dock != null and _ship.dock.is_busy())
	_set_holder(LEAVING, _built_shut and state not in STAYING)
	_tell()


## As they were built at once, held and ordered by nobody.
func reset() -> void:
	_holders.clear()
	_ordered_open = false
	_keeps_still = false
	_fought_s = -INF
	for part: CapitalPosedPart in parts:
		part.put(_built_shut)
	_run()


func describe() -> String:
	var share: float = parts[0].closed_share()
	var stands: String = ("closed" if is_shut() else "open") if is_settled() else "%s, %.0f %% closed" % ["closing" if is_shut() else "opening", 100.0 * share]
	var why: PackedStringArray = PackedStringArray(_holders.keys())
	if _ordered_open:
		why.append("ordered open" if _holders.is_empty() and (not is_shut() or _lies_still()) else "ordered open, waits")
	return "%d parts %s%s" % [parts.size(), stands, "" if why.is_empty() else " (%s)" % ", ".join(why)]


func _set_holder(who: StringName, on: bool) -> void:
	if on:
		_holders[who] = true
	else:
		_holders.erase(who)


# Whether nothing keeps them closed; a ship that opens by order lies still first.
func _may_open() -> bool:
	return _holders.is_empty() and (not _built_shut or _ordered_open and (not is_shut() or _lies_still()))


func _lies_still() -> bool:
	return (TierDirector.flying_velocity(_ship) - _rest()).length() < _still_mps


func _rest() -> Vector3:
	return _ship.world.rest_velocity() if _ship.world != null else Vector3.ZERO


# Sends the parts to the pose they are asked for, when that changed, and sets what turns in the hold going.
func _tell() -> void:
	var shut: bool = not _may_open()
	if shut != is_shut() and _ship.damage.has_power():
		for part: CapitalPosedPart in parts:
			part.shut = shut
		var core: Object = _ship.surfaces.core
		if core != null and is_instance_valid(core):
			core.capital_close_parts(_ship.get_instance_id(), shut)
	_keep_still(stands_open() or _ordered_open and _holders.is_empty())
	_run()


# Has the ship's helm lie still, near and in the tier alike, or gives it back to its brain; a pilot steers alone.
func _keep_still(on: bool) -> void:
	if on == _keeps_still or _ship.pilot != null:
		return
	_keeps_still = on
	if on:
		_ship.set_course(Vector3.ZERO, _rest())
	else:
		_ship.release_helm()


# What runs only while the ship stands open: the gears in its hold and the work lights there.
func _run() -> void:
	var open: bool = stands_open()
	var now: Array[bool] = [open and _ship.damage.has_power(), open]
	if now == _runs:
		return
	_runs = now
	for rotor: CapitalRotor in _ship.rotors:
		rotor.run(now[0], open)
	if _ship.bay_lamps != null:
		_ship.bay_lamps.set_hold_lit(now[0])
