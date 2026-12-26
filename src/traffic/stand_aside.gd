class_name StandAside
extends TrafficRules
## Moves civilians out of a big ship's way: whoever flies one asks for each it would run into (`ask`), or for all near it
## (`keep_clear`), and the civilian is told to fly to a place beside the big ship's way and wait there. It goes on with its own route once the
## ship has passed. One control per World, made on first use; `atc` lists it as "clear way".
##
## Not moved: a ship that a gate or a bay already flies, one inside the station or on its lanes, and one in a hurry of its own because it
## is under fire.

const NODE_NAME: StringName = &"ClearWay"
## It waits this much farther off than it was asked to be, m, and is let go once nobody has asked for it this long, s.
const SPARE_M: float = 250.0
const KEEP_S: float = 8.0
## Asked at most this often for a ship, s.
const ASK_S: float = 1.0
## Within this of the station's hull its own lanes move them; with an enemy within this of it a civilian looks after itself, m.
const LANES_M: float = 6000.0
const DANGER_M: float = 5000.0

var _control: TrafficControl = null


## The World's control for ships standing aside, or null outside a World.
static func attach(node: Node) -> StandAside:
	var world: WorldFrame = GateTraffic.world_of(node)
	if world == null:
		return null
	var found := world.get_node_or_null(NodePath(NODE_NAME)) as TrafficControl
	if found == null:
		found = TrafficControl.new(StandAside.new(), "clear way")
		found.name = NODE_NAME
		(found.rules as StandAside)._control = found
		world.add_child(found)
	return found.rules as StandAside


## `body`, a civilian, is in the way of `big`: it is to keep `clear_m` from its middle's way.
static func ask(body: Node3D, big: CapitalShip, clear_m: float) -> void:
	var aside: StandAside = attach(big)
	if aside != null:
		aside._ask(body, big, clear_m)


## Every civilian within `clear_m` of `big` makes room.
static func keep_clear(big: CapitalShip, clear_m: float) -> void:
	var pool: ShipPool = ShipPool.for_tree(big.get_tree())
	for c: Combatant in pool.alive() if pool != null else ([] as Array[Combatant]):
		if is_instance_valid(c.ship) and ShipCatalog.is_civilian(pool.type_of(c)) and Jumpgate.pilot_of(c.ship) != null \
				and TierDirector.flying_position(c.ship).distance_to(TierDirector.flying_position(big)) < clear_m:
			ask(c.ship, big, clear_m)


## How many stand aside now.
static func count(node: Node) -> int:
	var aside: StandAside = attach(node)
	return aside._control.tickets.size() if aside != null else 0


func step(control: TrafficControl) -> void:
	for entry: Dictionary in control.departures():
		var body: Variant = entry["body"]
		if not is_instance_valid(body) or not (body as Node3D).is_inside_tree() or not (body as Node3D).is_visible_in_tree() \
				or SimClock.now() > float(entry["until_s"]) or _is_flown(body as Ship):
			control.drop_entry(entry)


func let_go(_place: TrafficControl, entry: Dictionary) -> void:
	if is_instance_valid(entry["body"]):
		(entry["body"] as Ship).tier_exempt = bool(entry["tier_was"])


func _ask(body: Node3D, big: CapitalShip, clear_m: float) -> void:
	var small := body as Ship
	if small == null or _is_flown(small):
		return
	var entry: Dictionary = _control.entry_of(small)
	var now: float = SimClock.now()
	if entry.is_empty():
		var was: bool = small.tier_exempt
		small.tier_exempt = true  # parked in the low-attention tier it would not hear the order
		if small.has_meta(TierDirector.TIER_META) and TierDirector.current() != null:
			TierDirector.current().promote_body(small.get_instance_id())
		entry = _control.ask_departure([small] as Array[Node3D], Callable(), {"until_s": now + KEEP_S, "asked_s": -INF, "tier_was": was},
				String(small.name)).entries[0]
	entry["until_s"] = now + KEEP_S
	if now - float(entry["asked_s"]) < ASK_S:
		return
	entry["asked_s"] = now
	if _in_danger(small):
		_control.drop_entry(entry)
		return
	var world: WorldFrame = GateTraffic.world_of(big)
	var rest: Vector3 = world.rest_velocity()
	entry["order"] = LaneOrder.hold(world, place(small.global_position, small.linear_velocity - rest, TierDirector.flying_position(big),
			_way_of(big, rest), clear_m + SPARE_M), -small.global_basis.z, rest)
	entry["instruction"] = TrafficControl.HOLD


## Where a ship at `at`, moving at `moves`, stands clear of a big one at `big_at` going along `way` (unit, or zero at rest): straight out from the way, `clear_m`
## off it, on the side it is on or drifts to.
static func place(at: Vector3, moves: Vector3, big_at: Vector3, way: Vector3, clear_m: float) -> Vector3:
	var off: Vector3 = (at - big_at).slide(way) if way != Vector3.ZERO else at - big_at
	var drift: Vector3 = moves.slide(way) if way != Vector3.ZERO else moves
	var out: Vector3 = off + drift * 2.0 if off.length() < 0.5 * clear_m else off
	if out.length() < 1.0:
		out = way.cross(Vector3.UP if absf(way.y) < 0.9 else Vector3.RIGHT) if way != Vector3.ZERO else Vector3.UP
	return at - off + out.normalized() * maxf(off.length(), clear_m)


static func _way_of(big: CapitalShip, rest: Vector3) -> Vector3:
	var moving: Vector3 = TierDirector.flying_velocity(big) - rest
	return moving.normalized() if moving.length() > 3.0 else -big.global_basis.z.normalized()


# Whether somebody else flies `small` now: a gate that has it in line, or the station's lanes.
func _is_flown(small: Ship) -> bool:
	if small == null or small.inside_station or Jumpgate.pilot_of(small) == null:
		return true
	for control: TrafficControl in TrafficCenter.controls(small.get_tree()):
		if control != _control:
			var entry: Dictionary = control.entry_of(small)
			if not entry.is_empty() and (entry.has("order") or not control.rules is GateTraffic):
				return true
	for node: Node in small.get_tree().get_nodes_in_group(Station.GROUP):
		var station := node as Station
		if station != null:
			var off: Vector3 = small.global_position - station.global_position
			if off.length() < station.clear_reach(off) + LANES_M:
				return true
	return false


# Whether an enemy is near enough to `small` that it had better run than wait.
static func _in_danger(small: Ship) -> bool:
	var pool: ShipPool = ShipPool.for_tree(small.get_tree())
	var side: StringName = Targetable.of(small).faction if Targetable.of(small) != null else &""
	for c: Combatant in pool.alive() if pool != null else ([] as Array[Combatant]):
		if is_instance_valid(c.ship) and Factions.is_hostile(side, c.faction) \
				and TierDirector.flying_position(c.ship).distance_to(small.global_position) < DANGER_M:
			return true
	return false
