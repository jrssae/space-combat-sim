class_name Stealth
extends RefCounted
## The stealthy ships: a hostile one is seen like any other, but a ship has the lock on it only from close by, and until then
## its broadcast stays silent. The hulls, the distances and the hold time are in the capitals' data file (`stealth`); the native core keeps the
## locks (`native/src/stealth.rs`), its weapons and brains ask them, and this is what the rest of the game asks. A big ship's lock is shared: one friend close enough gives
## it to its whole side. Every other warship keeps only its transponder off for its enemies (`QUIET`): they may shoot at it as at any
## ship, and tell what it is from `TargetCategories.CAPITAL_IDENT_M`, a capital the player flies from farther (`set_sight`).

## A ship's level: none, a big ship's (its lock is shared), a small one's (each ship for itself), and none but silent to its enemies.
enum Level { NONE, SHARED, SMALL, QUIET }
## What a lock state holds, in order (`lock_state`).
enum Lock { NEEDED, LOCKED, GIVER, I_GIVE }
## Whether a ship's stealth still hides it (`spotted`).
enum Spotted { NO_STEALTH, HIDDEN, SPOTTED }

## How far a hostile stealthy ship is heard once it is locked, m: enough to name it, never past the sensors (the core's `NAMED_M`).
const NAMED_M: float = 1.0
## No lock needed: a friend's ship, one without stealth, or none at all.
const FREE: Array[int] = [0, 1, 0, 0]

## Wall-clock cost of the last tick's locks, us (a readout).
static var step_us: int = 0
# How long a side keeps a lock no one of it has any more, s (the data's `hold_s`).
static var _hold_s: float = 0.0
# The stealthy ships by body id, given again to each core that attaches.
static var _levels: Dictionary[int, int] = {}
# How near the ships with better eyes than a fighter's tell a silent hostile warship, m, by body id; likewise.
static var _sights: Dictionary[int, float] = {}


## The level hull `type_id` is built with.
static func level_for(type_id: StringName) -> Level:
	var hulls: Dictionary = CapitalData.table("stealth").get("hulls", {})
	return clampi(int(hulls.get(String(type_id), Level.NONE)), Level.NONE, Level.SMALL) as Level


## Gives body `body_id` stealth `level`, or takes it away.
static func set_level(body_id: int, level: Level) -> void:
	if level == Level.NONE:
		if not _levels.erase(body_id):
			return
	else:
		if not _levels.has(body_id):
			_forget_gone()
		_levels[body_id] = level
	var sim: SimCore = SimCore.current()
	if sim != null and sim.core != null:
		sim.core.set_stealth(body_id, level)


## Ship `body_id` tells what a silent hostile warship is from `range_m` (`TargetCategories.CAPITAL_IDENT_M` for any other); 0: no longer.
static func set_sight(body_id: int, range_m: float) -> void:
	if range_m > 0.0:
		_sights[body_id] = range_m
	else:
		_sights.erase(body_id)
	var core: Object = _core()
	if core != null:
		core.set_sight(body_id, range_m)


static func sight_of(body_id: int) -> float:
	return _sights.get(body_id, TargetCategories.CAPITAL_IDENT_M)


# Drops the ships that were freed since.
static func _forget_gone() -> void:
	var core: Object = _core()
	for body_id: int in _levels.keys():
		if not is_instance_id_valid(body_id):
			_levels.erase(body_id)
			if core != null:
				core.set_stealth(body_id, Level.NONE)


static func level_of(body_id: int) -> Level:
	return _levels.get(body_id, Level.NONE) as Level


## Whether body `body_id` is stealthy, so that a lock on it is needed.
static func hides(body_id: int) -> bool:
	return level_of(body_id) in [Level.SHARED, Level.SMALL]


## Whether any ship is stealthy, or silent to its enemies: with none the readers ask nothing more.
static func any() -> bool:
	return not _levels.is_empty()


## Gives a new core the rules and the ships that are still there.
static func attach(core: Object) -> void:
	var rule: Dictionary = CapitalData.table("stealth")
	var ranges: Dictionary = rule.get("ranges_m", {})
	var flat := PackedFloat64Array()
	for level: Level in [Level.SHARED, Level.SMALL]:
		for metres: Variant in ranges.get(str(level), [0.0, 0.0]) as Array:
			flat.append(float(metres))
	core.set_stealth_rules(flat, float(rule.get("missile_home_m", 0.0)), float(rule.get("close_share", 1.0)))
	_hold_s = float(rule.get("hold_s", 0.0))
	for body_id: int in _sights.keys():
		if is_instance_id_valid(body_id):
			core.set_sight(body_id, _sights[body_id])
		else:
			_sights.erase(body_id)
	for body_id: int in _levels.keys():
		if is_instance_id_valid(body_id):
			core.set_stealth(body_id, _levels[body_id])
		else:
			_levels.erase(body_id)


## The tick's shared locks, right after the core's first sync, before the brains or the HUD read them.
static func step(sim: SimCore) -> void:
	if _levels.is_empty():
		return
	var started: int = Time.get_ticks_usec()  # readout only
	sim.turrets.refresh_relations()  # a battle without turrets has none otherwise
	sim.core.step_locks(roundi(_hold_s * SimClock.ticks_per_second()))
	step_us = Time.get_ticks_usec() - started


## How far body `body_id`, whose broadcast reaches `reach_m`, is heard by ship `observer_id`: silent while it is stealthy and hostile
## to it, and `NAMED_M` once the observer has the lock; a warship without stealth the same until the observer is near enough to tell it.
static func reach_to(observer_id: int, body_id: int, reach_m: float) -> float:
	if not _levels.has(body_id):
		return reach_m
	var core: Object = _core()
	var heard: float = core.broadcast_to(observer_id, body_id) if core != null else -1.0
	return heard if heard >= 0.0 else reach_m


## The broadcasters ship `observer_id` does hear of those at `indices` of `body_ids`: no stealthy ship hostile to it. A silent warship
## stays: a pilot asks this list only for its own wing and for the ship it was sent at, and its orders say where that one is.
static func heard(indices: PackedInt32Array, body_ids: PackedInt64Array, observer_id: int) -> PackedInt32Array:
	if _levels.is_empty():
		return indices
	var out := PackedInt32Array()
	for i: int in indices:
		if not hides(body_ids[i]) or reach_to(observer_id, body_ids[i], INF) > NAMED_M:
			out.append(i)
	return out


## Ship `own_id`'s lock on the target with marker `target_id`, as `Lock` lists it: whether it takes one, whether the ship has it,
## the body of the ship it comes from (`own_id`, a friend's, or 0 while it only lasts out its time), and whether a friend
## near the target has it only through this ship.
static func lock_state(own_id: int, target_id: int) -> PackedInt64Array:
	var core: Object = _core()
	return core.lock_state(own_id, target_id) if core != null and any() else PackedInt64Array(FREE)


## Whether body `body_id`'s stealth still hides it.
static func spotted(body_id: int) -> Spotted:
	var core: Object = _core()
	return core.spotted(body_id) as Spotted if core != null and _levels.has(body_id) else Spotted.NO_STEALTH


static func _core() -> Object:
	var sim: SimCore = SimCore.current()
	return sim.core if sim != null else null
