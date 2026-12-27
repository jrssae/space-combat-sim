class_name FleetRelease
extends RefCounted
## Takes a fleet that is over out of the scene for good: its small craft go back to their pool, its warships that left or are too far
## off to matter are freed, and its minefields go. Its wrecks stay for whoever wants them (`hulks`).

## A ship out of play is freed this much later, s: longer than any jump point stays open.
const FREE_AFTER_S: float = 60.0
## A wreck this far from the player is freed, m.
const HULK_FAR_M: float = 20000.0


## Whether nothing of `group` flies any more: its warships left or were lost, its loose craft too.
static func is_gone(group: FleetGroup, transits: VortexTransits) -> bool:
	if group.state != FleetGroup.State.HERE or not group.live_craft().is_empty():
		return false
	return group.hulls().all(func(ship: CapitalShip) -> bool:
		return not FleetGroup.is_in_play(ship) and WarshipRacks.awaited(ship) == 0 and (transits == null or not transits.is_passing(ship)))


## The disabled warships of `group` still adrift.
static func hulks(group: FleetGroup) -> Array[CapitalShip]:
	return group.hulls().filter(func(ship: CapitalShip) -> bool:
		return ship.is_hulk() and ship.visible and not JumpCapability.is_destroyed(ship))


## Frees those of `wrecks` the player has left far behind, and takes them and the ones blown up since off the list.
static func drop_far_hulks(wrecks: Array[CapitalShip], services: GameServices) -> void:
	for i: int in range(wrecks.size() - 1, -1, -1):
		var hulk: Variant = wrecks[i]
		if not is_instance_valid(hulk) or JumpCapability.is_destroyed(hulk as Node):
			wrecks.remove_at(i)
		elif TierDirector.flying_position(hulk as CapitalShip).distance_to(services.ship.global_position) > HULK_FAR_M:
			free_ship(hulk as CapitalShip, services.ships)
			wrecks.remove_at(i)


## Takes back all of `group` but its wrecks, and forgets it.
static func take_back(spawner: FleetSpawner, group: FleetGroup) -> void:
	var pool: ShipPool = spawner.services.ships
	var left: Array[CapitalShip] = hulks(group)
	if group.state == FleetGroup.State.WAITING:
		spawner.wings().forgo(group)
	for c: Combatant in group.live_craft():
		pool.release(c)
	for ship: CapitalShip in group.hulls():
		if not left.has(ship):
			free_ship(ship, pool)
	for field: MineField in group.minefields:
		if is_instance_valid(field):
			field.queue_free()
	group.minefields.clear()
	spawner.groups.erase(group)


## Takes `ship` out of play, the craft it still has out back in their pool, and frees it once nobody can be on the way after it any more:
## fighters follow their carrier through its jump point for as long as that is open.
static func free_ship(ship: CapitalShip, pool: ShipPool) -> void:
	_take_in_craft(ship, pool)
	if not ship.is_inside_tree():
		ship.queue_free()
		return
	if FleetGroup.is_in_play(ship):
		FleetWings.stay_real(ship)  # a far one is hidden and flies on as a row
		ship.stow()
	ship.get_tree().create_timer(FREE_AFTER_S, false, true).timeout.connect(_free_now.bind(ship.get_instance_id()))


static func _free_now(id: int) -> void:
	var ship := instance_from_id(id) as CapitalShip  # null when its scene is gone already
	if ship != null and not ship.is_queued_for_deletion():
		_take_in_craft(ship, ShipPool.for_tree(ship.get_tree()))
		ship.queue_free()


static func _take_in_craft(ship: CapitalShip, pool: ShipPool) -> void:
	var out: Array[Combatant] = []
	if ship.hangar != null:
		for craft: Dictionary in ship.hangar.craft_out():
			out.append(craft["combatant"])
	var complement: CarrierComplement = CarrierComplement.of(ship)
	if complement != null:
		out.append_array(complement.craft_out())
		complement.stow_clamped()
	if WarshipRacks.of(ship) != null:
		WarshipRacks.of(ship).take_in_all()
	for c: Combatant in out:
		if is_instance_valid(c) and is_instance_valid(c.ship) and c.ship.is_inside_tree() and not c.damageable.hull.destroyed:
			pool.release(c)
