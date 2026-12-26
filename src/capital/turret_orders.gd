class_name TurretOrders
extends RefCounted
## What the player tells a capital's turrets (Q204, Q207): every gun and beam that fires by itself, as one group. A ship with no
## order fires at will. The interceptors and what is on the pilot's trigger never take part.
##
## - **On my target**: the hostile the player has selected and the part picked on it, followed live, through the ship's own brain
##   as an allied capital's attack order goes. A weapon it does not bear on picks its own; with no hostile selected all do.
## - **Cease fire**: no new shot, the turrets still tracking (`FireOrder` in `native/src/on_trigger.rs`).
##
## An order ends with another, or when its ship leaves the world; `forget` ends it for a respawn.

enum Order { AT_WILL = 0, MY_TARGET = 1, CEASE_FIRE = 2 }

const NAMES: Dictionary[Order, String] = {Order.AT_WILL: "at will", Order.MY_TARGET: "on my target", Order.CEASE_FIRE: "cease fire"}

var _orders: Dictionary[int, Order] = {}  # by the ship's instance id


## How many of `ship`'s weapons take these orders: all that fire by themselves, on a pilot's ship those off the trigger. The mounts of
## a weapon that is one gun count once.
static func weapons_of(ship: CapitalShip) -> int:
	return _own_weapons(ship).size()


## What the pilot reads for `ship`'s weapons that take these orders when they are one gun (`CapitalData.one_weapon`), else "".
static func one_weapon(ship: CapitalShip) -> String:
	var weapons: PackedStringArray = _own_weapons(ship)
	return CapitalData.one_weapon(weapons[0]) if weapons.size() == 1 else ""


# The weapon id of each.
static func _own_weapons(ship: CapitalShip) -> PackedStringArray:
	var hardpoints: Dictionary = ship.hardpoints()
	var out := PackedStringArray()
	for m: Dictionary in CapitalGunMounts.of_hardpoints(hardpoints, ship.type_id):
		var id: String = str(m["weapon"])
		if (ship.pilot == null or FlownWeapons.mode_of_gun(m) == FlownWeapons.Mode.OWN) and not (CapitalData.one_weapon(id) != "" and out.has(id)):
			out.append(id)
	for m: Dictionary in BeamMounts.of_hardpoints(hardpoints, ship.type_id):
		if ship.pilot == null or FlownWeapons.mode_of_beam(m) == FlownWeapons.Mode.OWN:
			out.append(str(m["weapon"]))
	return out


func order_of(ship: CapitalShip) -> Order:
	return _orders.get(ship.get_instance_id(), Order.AT_WILL)


## Orders `ship`'s turrets, `target` being what the player has selected (`CapitalOrders.player_target`).
func give(ship: CapitalShip, order: Order, target: Dictionary) -> void:
	if order == Order.AT_WILL:
		forget(ship)
		return
	_orders[ship.get_instance_id()] = order
	_push(ship, order, target)


## `ship`'s turrets fire at will again.
func forget(ship: CapitalShip) -> void:
	if _orders.erase(ship.get_instance_id()) and ship.is_inside_tree():
		_push(ship, Order.AT_WILL, {})


## Once a tick: the orders follow the player's selection. The rows are told each time, since a ship back from a jump joins them anew.
func step(target: Dictionary) -> void:
	for id: int in _orders.keys():
		var ship := instance_from_id(id) as CapitalShip if is_instance_id_valid(id) else null
		if ship == null or not ship.is_inside_tree():
			_orders.erase(id)
		else:
			_push(ship, _orders[id], target)


static func _push(ship: CapitalShip, order: Order, target: Dictionary) -> void:
	var follows: bool = order == Order.MY_TARGET and not target.is_empty()
	var part: int = int(target["part"]) if follows else 0
	var sim: SimCore = SimCore.for_tree(ship.get_tree())
	if sim != null and sim.core != null:
		sim.core.capital_set_orders(ship.get_instance_id(), int(target["body"]) if follows else 0, part, false, false)
	var guns: CapitalGuns = CapitalGuns.of(ship.get_parent())
	if guns != null:
		guns.set_fire_order(ship, order == Order.CEASE_FIRE, follows, part > 0)
	var beams: CapitalBeams = CapitalBeams.of(ship.get_parent())
	if beams != null:
		beams.set_fire_order(ship, order == Order.CEASE_FIRE, follows, part > 0)
