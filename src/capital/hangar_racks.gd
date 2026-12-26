class_name HangarRacks
extends RefCounted
## The raiders' strike carrier as the player flies it: the fighters on the racks outside its hull are its hangar's, wings that take
## orders, instead of the complement its captain launches by himself (`CarrierComplement`). The racks are bays of that hangar, a ring
## each (`BayBerths.add_racks`); the craft waiting on them are drawn by `HangarStands`.


## Gives the racks of `ship` to its hangar. Call before the ship enters the tree; nothing for a hull without such racks.
static func take(ship: CapitalShip) -> void:
	if ship.pads == null:
		return
	for node: Node in [CarrierComplement.of(ship), ship.pad_doors, ship.pads, ship.hangar]:
		if node != null:
			ship.remove_child(node)
			node.free()
	ship.pads = null
	ship.pad_doors = null
	ship.hangar = CapitalHangar.make(ship, true)
	if ship.hangar != null:
		ship.add_child(ship.hangar)
		ship.section_changed.connect(ship.hangar.on_section_changed)


## How many craft of `type` a full hangar of `cradles` has: `listed` by its loadout, no more than there is room for; one on every rack
## for those that ride racks.
static func stock_of(cradles: CarrierCradles, type: StringName, listed: int) -> int:
	var room: int = roundi(BayLoss.room(cradles, type))
	for i: int in cradles.count():
		if cradles.outside[i] and cradles.takes(i, type):
			return room
	return mini(listed, room)
