extends Node
## Watches how near big ships and small ones pass each other: for every warship in play, the least room between its box and the
## bounding sphere of every other ship, and every ram. Looked at every `LOOK_S` (three times a second even at the test's speed-up).

const LOOK_S: float = 0.25

var world: WorldFrame = null
var ships: ShipPool = null
## Only these warships are watched when it is set (the encounter's own); else all in play.
var only: Array[CapitalShip] = []
## The nearest pass of each pair: "ship / other" -> {gap_m, at_s, mps}.
var nearest: Dictionary[String, Dictionary] = {}
## Every ram that did damage, a line each.
var rams: PackedStringArray = []

var _due_s: float = 0.0
var _start_s: float = 0.0


static func attach(parent: Node, services: GameServices) -> Node:
	var meter: Node = (load("res://tests/fixtures/hull_passes.gd") as GDScript).new()
	meter.set("world", services.world)
	meter.set("ships", services.ships)
	parent.add_child(meter)
	return meter


func _ready() -> void:
	_start_s = SimClock.now()
	if RamResolver.current() != null:
		RamResolver.current().ram_resolved.connect(_on_ram)


func _on_ram(info: HitInfo) -> void:
	rams.append("%.0f s: %s" % [SimClock.now() - _start_s, _describe(info)])


static func _describe(info: HitInfo) -> String:
	return "%s by %s, %.0f m/s, %.0f damage" % [_name_of(info.target_id), _name_of(info.shooter_id), info.relative_speed_mps, info.damage]


static func _name_of(id: int) -> String:
	var node := instance_from_id(id) as Node if is_instance_id_valid(id) else null
	if node is Damageable:
		node = node.get_parent()
	var known: Targetable = Targetable.of(node) if node != null else null
	return "?" if node == null else known.display_name if known != null else String(node.name)


## The least gap of any pair, m, INF with none.
func least_m() -> float:
	var out: float = INF
	for pair: String in nearest:
		out = minf(out, float(nearest[pair]["gap_m"]))
	return out


## The `n` nearest passes, a line each.
func lines(n: int = 12) -> PackedStringArray:
	var pairs: Array = nearest.keys()
	pairs.sort_custom(func(a: String, b: String) -> bool: return nearest[a]["gap_m"] < nearest[b]["gap_m"])
	var out := PackedStringArray()
	for pair: String in pairs.slice(0, n):
		out.append("%6.0f m  %s  at %.0f s, %.0f m/s" % [nearest[pair]["gap_m"], pair, nearest[pair]["at_s"], nearest[pair]["mps"]])
	return out


func _physics_process(delta: float) -> void:
	_due_s -= delta
	if _due_s > 0.0:
		return
	_due_s = LOOK_S
	var capitals: Array[CapitalShip] = []
	for ship: CapitalShip in CapitalFlight.attach(world).ships():
		if FleetGroup.is_in_play(ship):
			capitals.append(ship)
	var transits: VortexTransits = VortexTransits.of(world)
	for ship: CapitalShip in capitals:
		if not only.is_empty() and not only.has(ship):
			continue
		var pose: Transform3D = _pose(ship)
		for other: CapitalShip in capitals:
			if other != ship and not (only.has(other) and other.get_instance_id() > ship.get_instance_id()):
				_note(ship, pose, other.targetable.display_name, other, minf(other.half_extents().x, other.half_extents().y))
		for c: Combatant in ships.alive():
			if is_instance_valid(c.ship) and c.ship.visible and not c.ship.has_meta(CarrierDock.DOCKED_META) and not _is_own_craft(ship, c) \
					and not (transits != null and transits.is_passing(c.ship) and transits.is_passing(ship)):
				_note(ship, pose, c.display_name, c.ship, c.damageable.bounding_radius)


# A fighter of the ship's own hangar comes as near as it likes.
static func _is_own_craft(ship: CapitalShip, c: Combatant) -> bool:
	return c.faction == ship.faction and HangarCraft.is_fighter(ShipPool.for_tree(ship.get_tree()).type_of(c))


func _note(ship: CapitalShip, pose: Transform3D, other_name: String, other: RigidBody3D, radius: float) -> void:
	var there: Vector3 = pose.affine_inverse() * _pose(other).origin
	if there.length() > 6000.0:
		return
	var half: Vector3 = ship.half_extents()
	var gap: float = (there.abs() - half).max(Vector3.ZERO).length() - radius
	var pair: String = "%s / %s" % [ship.targetable.display_name, other_name]
	if gap < float(nearest.get(pair, {"gap_m": INF})["gap_m"]):
		nearest[pair] = {"gap_m": gap, "at_s": SimClock.now() - _start_s,
				"mps": (TierDirector.flying_velocity(ship) - TierDirector.flying_velocity(other)).length()}


static func _pose(body: RigidBody3D) -> Transform3D:
	var row: Array = TierDirector.row_pose(body) if body.has_meta(TierDirector.TIER_META) else []
	return row[0] if not row.is_empty() else body.global_transform
