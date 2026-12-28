class_name GunPods
extends RefCounted
## A freighter's cargo pods that hide turrets (EAS Jack-in-the-Box): two in each, stowed behind their doors until the ship is ordered to
## open its pods. Shut, the ship is a freighter to whoever looks for prey and its other turrets answer attackers as any freighter's do;
## open, it is a warship and every turret goes for the hostiles in reach. Its interceptors work either way.
##
## A pod takes hits of its own: a shot that lands on it takes its points off the pod and `subsystem_hull_share` of them off the hull, as
## `CraftParts` has it. At 0 it is shot off, with its two turrets, open or shut; the pods are never cargo (`FreighterCargo.hides_guns`).

## A pod went off the ship, by its chunk's name.
signal pod_lost(pod: String)

enum State { SHUT = 0, OPENING = 1, OPEN = 2, SHUTTING = 3 }
const STATE_NAMES: Dictionary[State, String] = {State.SHUT: "shut", State.OPENING: "opening", State.OPEN: "open", State.SHUTTING: "shutting"}
const WEAPON_DIR: String = "res://assets/weapons"
## A shot this near a pod's box is on it, m.
const SKIN_M: float = 1.5
## How big the blast is that takes a pod off, m.
const BLAST_M: float = 22.0

## Whether the pods are ordered open.
var ordered_open: bool = false
## Each pod's points by its chunk's name; 0 for one shot off.
var hp: Dictionary[String, float] = {}
var pod_max: float = 0.0

var _ship: Ship = null
var _hull: Damageable = null
# An AI freighter's other parts, null for the player's.
var _parts: CraftParts = null
var _outside := PackedVector3Array()  # the turrets on the hull itself
var _mounts: Array[TurretMount] = []  # the turrets in the pods
var _boxes: Dictionary[String, AABB] = {}
# What takes the hits that land on no pod: the hull's own rule, or none.
var _next: Callable = Callable()
var _hull_share: float = 0.5
# The turrets' orders: hold their fire. Whether they hunt follows from the pods.
var _hold: bool = false


## Gives `combatant` its pods, shut; null for a ship that hides no guns.
static func join(combatant: Combatant) -> GunPods:
	var hidden: Array[TurretMount] = combatant.turrets.filter(func(m: TurretMount) -> bool: return not m.pod.is_empty())
	if hidden.is_empty():
		return null
	var made := GunPods.new()
	made._wire(combatant, hidden)
	return made


## The turret of a `Hardpoints.turrets` entry that has a model of its own (`rig`), firing the weapon of the same name for `faction`: stowed
## when it hides in a cargo pod, a battery that guards its ship when its shots are pulses. Null for a plain entry.
static func rigged(entry: Dictionary, faction: StringName) -> TurretMount:
	var model: String = String(entry.get("rig", ""))
	if model.is_empty():
		return null
	var weapon := load(WEAPON_DIR.path_join("%s.tres" % model)) as WeaponSpec
	var battery: bool = weapon != null and weapon.role == &"pd"
	var mount: TurretMount = StationGrid.rigged_mount(String(entry["name"]), StationGrid.Kind.INTERCEPTOR if battery else StationGrid.Kind.LIGHT, model,
			weapon, entry["position"], entry["up"], Vector3.ZERO, faction, 0.0)
	if mount == null:
		return null
	mount.name = "Turret_%s" % mount.mount_name
	mount.grid_kind = TurretMount.SHIP_BATTERY if battery else 0
	mount.arc_deg = float(entry["arc_deg"])
	if FreighterCargo.is_cargo(String(entry.get("chunk", ""))):
		mount.pod = String(entry["chunk"])
		mount.starts_deployed = false
	else:
		mount.rig.pose(1.0, 0.0)
	return mount


## Opens the pods or shuts them: only an order does. False when none is left.
func order_open(open: bool) -> bool:
	if left() == 0:
		return false
	ordered_open = open
	for mount: TurretMount in _mounts:
		mount.starts_deployed = open
		mount.set_deployed(open)
	_show_as()
	push()
	return true


## Whether every gun holds its fire but at what the pilot points it at; the interceptors never do.
func hold_fire(on: bool) -> void:
	_hold = on
	push()


## Tells the core the turrets' orders; told again each tick by whoever flies the ship, since a core may be new.
func push() -> void:
	var sim: SimCore = SimCore.current()
	if sim != null and sim.core != null:
		sim.core.set_ship_turret_orders(_ship.get_instance_id(), _hold, hunts())


## Whether the turrets go for any hostile in reach.
func hunts() -> bool:
	return ordered_open and left() > 0


func state() -> State:
	var share: float = 1.0 if ordered_open else 0.0
	for mount: TurretMount in _mounts:
		if not mount.knocked_out:
			var out: float = float(mount.rig_state().get("deploy", share))
			if not is_equal_approx(out, share):
				return State.OPENING if ordered_open else State.SHUTTING
	return State.OPEN if ordered_open else State.SHUT


## Pods still on the ship, and those it was built with.
func left() -> int:
	return hp.size() - hp.values().count(0.0)


func count() -> int:
	return hp.size()


## Every pod back on the ship, whole and shut.
func restore() -> void:
	var lost: bool = left() < count()
	for pod: String in hp:
		hp[pod] = pod_max
	for mount: TurretMount in _mounts:
		mount.knocked_out = false
		mount.visible = true
	_hold = false
	order_open(false)
	if lost:
		FreighterCargo.show_gun_pods(_ship, PackedStringArray(hp.keys()))


## Takes `damage` off pod `pod`, and the pod off the ship once it has no points left (the console, the tests).
func hurt(pod: String, damage: float) -> void:
	if not hp.has(pod) or hp[pod] <= 0.0:
		return
	hp[pod] = maxf(hp[pod] - damage, 0.0)
	if hp[pod] <= 0.0:
		_lose(pod)


func _wire(combatant: Combatant, hidden: Array[TurretMount]) -> void:
	_ship = combatant.ship
	_hull = combatant.damageable
	_parts = combatant.parts
	_mounts = hidden
	for mount: TurretMount in combatant.turrets:
		if mount.pod.is_empty():
			_outside.append(mount.position)
	pod_max = CraftParts.rule("pod_share") * _hull.hull.max_hp
	_hull_share = CapitalData.section_rule("subsystem_hull_share")
	for entry: Dictionary in FreighterCargo.chunk_boxes(combatant.ship):
		var chunk: String = String(entry["name"])
		if hidden.any(func(m: TurretMount) -> bool: return m.pod == chunk):
			hp[chunk] = pod_max
			_boxes[chunk] = (entry["box"] as AABB).grow(SKIN_M)
	_next = _hull.hit_router
	_hull.hit_router = _route
	_hull.restored.connect(restore)
	_show_as()


# Takes hit `info` by the pod it struck, or hands it to the hull's own rule; returns the hull points it removed.
func _route(info: HitInfo) -> float:
	var pod: String = _pod_at(info.point) if info.cause in [HitInfo.CAUSE_BOLT, HitInfo.CAUSE_BEAM] else ""
	if pod.is_empty():
		return float(_next.call(info)) if _next.is_valid() else _hull.hull.apply(info.damage)
	# What a heavy round has over the pod's points goes on into the hull whole.
	var taken: float = minf(info.damage, hp[pod])
	hurt(pod, info.damage)
	return _hull.hull.apply(taken * _hull_share + info.damage - taken)


# The pod still on the ship that World-local `point` lies on, "" for none.
func _pod_at(point: Vector3) -> String:
	var at: Vector3 = _ship.global_transform.affine_inverse() * point
	for pod: String in _boxes:
		if hp[pod] > 0.0 and _boxes[pod].has_point(at):
			return pod
	return ""


# Pod `pod` is shot off with its turrets. The hull changes its shape once the tick's hits have all landed.
func _lose(pod: String) -> void:
	for mount: TurretMount in _mounts:
		if mount.pod == pod:
			mount.knocked_out = true
			mount.visible = false
	if left() == 0:
		ordered_open = false
		_show_as()
	push()
	_shed.call_deferred(pod)
	pod_lost.emit(pod)


func _shed(pod: String) -> void:
	if not is_instance_valid(_ship) or not _ship.is_inside_tree() or hp[pod] > 0.0:
		return
	var on := PackedStringArray(hp.keys().filter(func(each: String) -> bool: return hp[each] > 0.0))
	FreighterCargo.show_gun_pods(_ship, on)
	var director: DestructionDirector = DestructionDirector.current()
	var chunks: Array[Dictionary] = _ship.get_hardpoints().chunks.filter(func(c: Dictionary) -> bool: return String(c["name"]) == pod)
	if director == null or chunks.is_empty() or _hull.hull.destroyed:
		return
	var at: Vector3 = _ship.global_transform * (chunks[0]["offset"] as Vector3)
	director.draw_explosion(BLAST_M, at, _ship.linear_velocity, 0.0, false)
	if director.debris != null and is_instance_valid(director.debris):
		director.debris.burst(StringName(_ship.spec.asset_id), chunks, _ship.global_transform, _ship.linear_velocity, _ship.angular_velocity,
				hash([_ship.get_instance_id(), pod]), _ship.livery, false)


# Raiders and their like take the ship for a freighter to stop while its pods are shut, and for a warship once they open.
func _show_as() -> void:
	var body: int = _ship.get_instance_id()
	var freighter: bool = not ordered_open
	SimCore.set_civilian(body, freighter)
	if not freighter:
		SimCore.clear_craft_parts(body)
	elif _parts != null:
		_parts.tell()
	else:
		SimCore.set_craft_parts(body, CraftParts.main_nozzles(_ship), _outside, CraftParts.rule("reach_m"))
