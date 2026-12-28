class_name CapitalOrderSet
extends RefCounted
## Which orders an allied capital's ring offers (M10-T77, Q171): each only when the ship can carry it out, from what its hull
## carries, never from a class list. Pure.
##
## - **Attack**: a gun, beam or missile mount in its hardpoints (interceptors and mines do not count), and not a civilian.
## - **Launch wing** and **recall**: a hangar whose bays take a fighter of its loadout's launches (a liner's shuttles are no
##   wing), or racks its warships hang on (`WarshipRacks`), and not a civilian.
## - **Escort**: something to screen the player with (guns or a wing), and not a civilian.
## - **Hold position** and **sitrep**: every capital (its helm and its captain).
## - **Jump out**: a hull that opens its own jump point (`ShipSpec.can_open_jump_point`; not the Nova or the Asimov), or that fades out
##   of normal space (`CapitalData.fades`).

## Every order a ring can offer, in ring order.
const ORDERS: Array[StringName] = [&"attack", &"launch", &"recall", &"escort", &"hold", &"jump", &"sitrep"]
## Hardpoint kinds that fight ships (`CapitalGunMounts`, `BeamMounts`).
const ARMED_KINDS: Array[String] = ["turret", "missile", "beam"]
## The captain's line (`orders.json`) refusing an order the ship cannot carry out.
const REFUSALS: Dictionary = {&"attack": "no_weapons", &"launch": "no_hangar", &"recall": "no_hangar", &"escort": "no_escort",
		&"jump": "jump_cannot"}


## The orders a ship with these traits can carry out, in ring order.
static func from_traits(civilian: bool, armed: bool, fighters: bool, can_jump: bool) -> Array[StringName]:
	var out: Array[StringName] = []
	if armed and not civilian:
		out.append(&"attack")
	if fighters and not civilian:
		out.append_array([&"launch", &"recall"] as Array[StringName])
	if (armed or fighters) and not civilian:
		out.append(&"escort")
	out.append(&"hold")
	if can_jump:
		out.append(&"jump")
	out.append(&"sitrep")
	return out


## The orders `cap` can carry out, in ring order.
static func of_ship(cap: CapitalShip) -> Array[StringName]:
	return from_traits(cap.civilian, is_armed(cap.hardpoints()), carries_fighters(cap),
			cap.can_open_jump_point() or CapitalData.fades(cap.type_id))


## Whether `hardpoints` (a capital's `hardpoints.json`) hold a mount that fights ships.
static func is_armed(hardpoints: Dictionary) -> bool:
	var weapons: Variant = hardpoints.get("weapons", [])
	if weapons is Array:
		for raw: Variant in weapons:
			if raw is Dictionary and ARMED_KINDS.has(str((raw as Dictionary).get("kind", ""))):
				return true
	return false


## Whether `cap`'s hangar takes a fighter its loadout launches, or warships hang on its racks.
static func carries_fighters(cap: CapitalShip) -> bool:
	if WarshipRacks.of(cap) != null:
		return true
	if cap.hangar == null:
		return false
	var launches: Variant = CapitalData.hull_entry(String(cap.type_id)).get("launches", {})
	if launches is Dictionary:
		for raw: Variant in launches:
			var type := StringName(str(raw))
			if HangarCraft.is_fighter(type) and cap.hangar.capacity_for(type) > 0:
				return true
	return false


## The captain's line key refusing `command`, "" when nothing refuses it.
static func refusal(command: StringName) -> String:
	return str(REFUSALS.get(command, ""))
