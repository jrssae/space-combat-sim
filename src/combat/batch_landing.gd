class_name BatchLanding
extends RefCounted
## Hits that land in native batches on the damage store, answered the same way for whoever found them: the capitals' beams
## (`CapitalBeams`), the far capitals' bolts (`FarCapitalFire`), and the blasts (`BlastResolver`). The native half ends a batch at each hit
## that raises an event, so it is answered before the next one lands: the batch's writes and events go onto the damage copies, each
## damaged ship hears of its hits in one summary (`Damageable.hits_landed`), and a kill is announced once.

## What a batch hands back, in this order. A blast's batch says whether it is done instead of the next hit, and has the first six alone.
enum Answer { NEXT, WRITES, EVENTS, SUMMARIES, KILL, LEFT, FOUND_OUT, HITS, DAMAGE }
## Whether a disguised ship is found out by its hit on a friend of the side it claims to be.
enum Shooter { FOUND_OUT, KEEPS_DISGUISE }

## Readouts since `reset_stats`: the hits `land` landed, their damage, and those GDScript had to land; the batches are the last call's.
var hits: int = 0
var damage_landed: float = 0.0
var deferred: int = 0
var batches_last: int = 0

var _cause: StringName
var _shooter: Shooter
var _names: Array = []  # the core's factions, read once a landing when a summary needs them


## For hits of `cause` (`HitInfo.CAUSE_*`).
func _init(cause: StringName, shooter: Shooter) -> void:
	_cause = cause
	_shooter = shooter


func reset_stats() -> void:
	hits = 0
	damage_landed = 0.0
	deferred = 0


## Lands a step's `count` hits, in its order. `next` is the native call that lands a batch from the hit it is given on; `info_of` makes the
## `HitInfo` of a hit the batch names (`{"hit": its place in the step, "target": its Damageable}`), without a shooter when that is gone.
func land(count: int, next: Callable, info_of: Callable) -> void:
	batches_last = 0
	if count == 0:
		return
	var sim: SimCore = SimCore.current()
	var friendly_fire: bool = bool(Settings.get_value(&"friendly_fire"))
	var god_mode: bool = DebugConsole.flags.invulnerable
	var now: float = SimClock.now()
	begin()
	var at: int = 0
	while at < count:
		var got: Array = next.call(at, now, friendly_fire, god_mode)
		if got.is_empty():
			return
		batches_last += 1
		answer(got, sim.core if sim != null else null, info_of)
		hits += int(got[Answer.HITS])
		damage_landed += float(got[Answer.DAMAGE])
		var left: Dictionary = got[Answer.LEFT]
		if not left.is_empty():
			deferred += 1
			_land_left(BlastResolver.hurtable(int(left["target"])), info_of.call(left), friendly_fire)
		at = int(got[Answer.NEXT])


## A new landing starts: the core may know other factions than at the last one.
func begin() -> void:
	_names = []


## Answers one batch, `got`, with the core `core` it ran on (null: none): everything but a hit it left.
func answer(got: Array, core: Object, info_of: Callable) -> void:
	if _shooter == Shooter.FOUND_OUT:
		for shooter_id: int in got[Answer.FOUND_OUT] as PackedInt64Array:
			var marker: Targetable = Targetable.of(instance_from_id(shooter_id) as Node) if is_instance_id_valid(shooter_id) else null
			if marker != null:
				marker.reveal()
	DamageStore.take_writes(got[Answer.WRITES])
	DamageStore.apply(got[Answer.EVENTS])
	var cols: Array = got[Answer.SUMMARIES]
	var targets: PackedInt64Array = cols[0]
	if not targets.is_empty() and _names.is_empty() and core != null:
		_names = core.factions()
	for k: int in targets.size():
		var hull: Damageable = hull_of(targets[k])
		if hull != null:
			var summary: HitSummary = HitSummary.from_columns(cols, k, _names)
			summary.cause = _cause
			hull.land_summary(summary)
	var kill: Dictionary = got[Answer.KILL]
	var killed: Damageable = hull_of(int(kill["target"])) if not kill.is_empty() else null
	if killed != null:
		var info: HitInfo = info_of.call(kill)
		info.applied = float(kill["applied"])
		killed.destroyed.emit(info)


## The `Damageable` with instance id `id`, null when it is gone.
static func hull_of(id: int) -> Damageable:
	return instance_from_id(id) as Damageable if is_instance_id_valid(id) else null


# A hit the batch left to GDScript (a hull it holds no landing for yet, a capital volume it cannot name, a raised shield): through its
# `Damageable` when a bolt of the shooter's side could hurt it.
func _land_left(hull: Damageable, info: HitInfo, friendly_fire: bool) -> void:
	if hull == null or info.shooter_id == 0:
		return
	hull.push_landing()  # the batch lands on it from now on
	if not hull.can_be_hit_by(info.faction, friendly_fire):
		return  # the shot stops on a hull its side may not hurt
	var sim: SimCore = SimCore.current()
	if sim != null:
		sim.note_hit(info.target_id, info.shooter_id)  # the turrets' memory of who attacked whom
	Transponder.note_hit(info.shooter_id, hull)
	hull.apply_hit(info)
	hits += 1
	damage_landed += info.damage
