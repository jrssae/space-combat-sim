class_name CraftParts
extends RefCounted
## The parts of a small civilian craft (a freighter, a transport, a shuttle): one drive, hit at any of its main nozzles, and
## each of its turrets. The rule is the big ships' (`section_damage`): a shot that lands within reach of a part takes its
## points off the part and `subsystem_hull_share` of them off the hull; any other shot goes to the hull whole. A part shot out
## still shields the hull so: bolts on their way as the drive dies do no more than those before. What a heavy round has over the
## part's points goes on into the hull whole. A turret at 0 is silent;
## with its drive at 0 the craft is adrift (`Ship.adrift`): it goes on as it was going, and nobody aboard can do anything about it. One
## whose crew is lost is adrift too, its drive mended or not, but while a tender has its helm. Only bolts look for parts: a ram, a blast or
## the console hurts the whole hull.
##
## The core is told which parts work whenever that changes, so raiders pick what to shoot at (`native/src/prey.rs`).

## A part's points as shares of the hull's (a pod with guns inside is `GunPods`') and how near it a shot must land, m, when the data has none.
const DEFAULTS: Dictionary = {"engine_share": 0.25, "gun_share": 0.05, "reach_m": 15.0, "pod_share": 0.2}
## A part reaches no farther than this share of the way from a nozzle to the craft's middle, so a small shuttle is not all drive.
const INBOARD_SHARE: float = 0.75

## The points left in the drive, and in each turret, in `turrets`' order.
var engine_hp: float = 0.0
var gun_hp := PackedFloat64Array()
## Nobody is left aboard to fly it; and a tender flies it meanwhile.
var crew_lost: bool = false:
	set(value):
		crew_lost = value
		_tell()
var led: bool = false:
	set(value):
		if led != value:
			led = value
			_tell()
var engine_max: float = 0.0
var gun_max: float = 0.0

var _ship: Ship = null
var _hull: Damageable = null
var _turrets: Array[TurretMount] = []
var _nozzles := PackedVector3Array()
var _guns := PackedVector3Array()
var _reach_m: float = 0.0
var _hull_share: float = 0.5


## Gives `combatant` its parts; null, and nothing changed, for a craft with no main engine to shoot at.
static func join(combatant: Combatant) -> CraftParts:
	var nozzles: PackedVector3Array = main_nozzles(combatant.ship)
	if nozzles.is_empty():
		return null
	var made := CraftParts.new()
	made._nozzles = nozzles
	made._wire(combatant)
	return made


## Where `ship`'s main engines' nozzles are, in its frame.
static func main_nozzles(ship: Ship) -> PackedVector3Array:
	var out := PackedVector3Array()
	var layout: ThrusterLayout = ship.get_layout()
	if layout != null:
		for i: int in layout.nozzle_count():
			if ThrusterLayout.is_main_group(layout.nozzle_groups[i]):
				out.append(layout.nozzle_positions[i])
	return out


## Rule `key` (`DEFAULTS` lists them), the file's `section_damage.craft` value where it has one.
static func rule(key: String) -> float:
	var table: Variant = CapitalData.table("section_damage").get("craft")
	return float((table as Dictionary).get(key, DEFAULTS[key]) if table is Dictionary else DEFAULTS[key])


func is_adrift() -> bool:
	return engine_hp <= 0.0


## The drive runs again at `share` of its points, the turrets as they are.
func mend_engines(share: float) -> void:
	engine_hp = maxf(engine_hp, clampf(share, 0.0, 1.0) * engine_max)
	_tell()


func is_whole() -> bool:
	return engine_hp >= engine_max and Array(gun_hp).all(func(hp: float) -> bool: return hp >= gun_max)


## Every part whole.
func restore() -> void:
	engine_hp = engine_max
	gun_hp.fill(gun_max)
	for mount: TurretMount in _turrets:
		mount.knocked_out = false
	_tell()


func _wire(combatant: Combatant) -> void:
	_ship = combatant.ship
	_hull = combatant.damageable
	_turrets = combatant.turrets.filter(func(m: TurretMount) -> bool: return m.pod.is_empty())  # a pod's guns go with it (`GunPods`)
	for mount: TurretMount in _turrets:
		_guns.append(mount.position)
	var most: float = _hull.hull.max_hp
	engine_max = rule("engine_share") * most
	gun_max = rule("gun_share") * most
	engine_hp = engine_max
	gun_hp.resize(_guns.size())
	gun_hp.fill(gun_max)
	_hull_share = CapitalData.section_rule("subsystem_hull_share")
	_reach_m = rule("reach_m")
	for nozzle: Vector3 in _nozzles:
		_reach_m = minf(_reach_m, INBOARD_SHARE * nozzle.length())
	_hull.hit_router = _route
	_hull.restored.connect(restore)
	_tell()


# Takes hit `info` by what it struck; returns the hull points it removed.
func _route(info: HitInfo) -> float:
	var struck: int = _part_at(info.point) if info.cause == HitInfo.CAUSE_BOLT else NONE
	if struck == NONE:
		return _hull.hull.apply(info.damage)
	var before: float = engine_hp if struck == DRIVE else gun_hp[struck]
	var left: float = maxf(before - info.damage, 0.0)
	if struck == DRIVE:
		engine_hp = left
	else:
		gun_hp[struck] = left
	if before > 0.0 and left <= 0.0:
		if struck != DRIVE:
			_turrets[struck].knocked_out = true
		_tell()
	var shielded: float = minf(info.damage, engine_max if struck == DRIVE else gun_max)
	return _hull.hull.apply(shielded * _hull_share + info.damage - shielded)


const NONE: int = -2
const DRIVE: int = -1


# The part nearest World-local `point` and within reach of it: `DRIVE`, a turret's index, or `NONE`.
func _part_at(point: Vector3) -> int:
	var pose: Array = TierDirector.row_pose(_ship) if _ship.has_meta(TierDirector.TIER_META) else []
	var at: Vector3 = (_ship.global_transform if pose.is_empty() else pose[0] as Transform3D).affine_inverse() * point
	var best: int = NONE
	var best_m: float = _reach_m
	for nozzle: Vector3 in _nozzles:
		if nozzle.distance_to(at) <= best_m:
			best_m = nozzle.distance_to(at)
			best = DRIVE
	for i: int in _guns.size():
		if _guns[i].distance_to(at) < best_m:
			best_m = _guns[i].distance_to(at)
			best = i
	return best


## Tells the core which parts work again, after it was told something else of this craft.
func tell() -> void:
	_tell()


# The ship and the core know which parts work.
func _tell() -> void:
	_ship.set_adrift(is_adrift() or crew_lost and not led)
	var guns := PackedVector3Array()
	for i: int in _guns.size():
		if gun_hp[i] > 0.0:
			guns.append(_guns[i])
	SimCore.set_craft_parts(_ship.get_instance_id(), PackedVector3Array() if _ship.adrift else _nozzles, guns, _reach_m)
