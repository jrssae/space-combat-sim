class_name CarrierReturn
extends RefCounted
## The fighters of a computer-flown carrier that withdrew and comes back (`CapitalComeback`): those that got away with it, no others.
## Each is aboard again as it crosses after its ship, and the pool has its body. The carrier comes out with them in its bays or on its
## cradles, and launches as in any fight once it is clear of its funnel. Static.


## `ship` is gone: the craft in a bay's hands went with it; one on its way home still follows it or stays.
static func close_bays(ship: CapitalShip) -> void:
	if ship.hangar == null:
		return
	for entry: Dictionary in ship.hangar.held_entries():
		if is_instance_valid(entry["ship"]):
			ship.hangar.turn_back((entry["ship"] as Ship).get_instance_id())
	ship.hangar.take_in_held()


## `craft` got away after `ship`: it is aboard. Nothing changes for one that is still counted among those out (a flown carrier's).
static func take_in(ship: CapitalShip, craft: Ship) -> void:
	var pool: ShipPool = ShipPool.for_tree(ship.get_tree()) if ship.is_inside_tree() else null
	var c: Combatant = pool.combatant_of(craft) if pool != null else null
	if c == null or ship.is_hulk() or JumpCapability.is_destroyed(ship):
		return
	var type: StringName = pool.type_of(c)
	var hangar: CapitalHangar = ship.hangar
	if hangar != null and hangar.capacity_for(type) > 0:
		if not hangar.craft_out().any(func(entry: Dictionary) -> bool: return entry["ship"] == craft):
			hangar.stock[type] = int(hangar.stock.get(type, 0)) + 1
	elif CarrierComplement.of(ship) != null:
		CarrierComplement.of(ship).followed(craft)


## `ship` comes out of `point` (null: none was free) with its fighters aboard; none leaves it in the funnel.
static func come_in(ship: CapitalShip, point: JumpVortex) -> void:
	if ship.hangar != null:
		ship.hangar.wings.restock()
		ship.hangar.form_to_jump(true)
	WarshipRacks.hold_launches(ship, true)
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement == null:
		return
	complement.jumping = true
	for c: Combatant in complement.back():
		if point != null:
			point.spare(c.ship)


## `ship` is through: it launches by its rules again.
static func let_launch(ship: CapitalShip) -> void:
	if ship.hangar != null:
		ship.hangar.wings.lent = false
		ship.hangar.form_to_jump(false)
		ship.hangar.on_threat(ship.hangar.threat_fighters, ship.hangar.threat_warships)  # it looks at once: the count may be as it was
	WarshipRacks.hold_launches(ship, false)
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement != null:
		complement.jumping = false
