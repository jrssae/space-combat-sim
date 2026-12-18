class_name CarrierBayDoors
extends Node
## The bay doors of a carrier whose own craft ride cradles outside its hull (the raiders' strike carrier): it holds every door
## open while the carrier has craft launching or coming home, and lets go a while after the last of them is away or docked.
## It asks the ship (`CapitalShip.set_bay_door`, as the holder `pads`), so a door a visiting craft passes stays open for that
## craft too (the hangar holds it), and shuts once neither needs it. The doors roll on the physics tick (`BayDoorNode`), so on
## the sim's clock at any sim speed.

## Seconds after its last craft is away or docked that it lets the doors shut.
const LINGER_S: float = 6.0
const NODE_NAME: StringName = &"PadDoors"
const HOLDER: StringName = &"pads"

var ship: CapitalShip = null
var _quiet_s: float = INF  # since it last had a craft launching or coming home
var _open: bool = false


## The holder of `p_ship`'s bay doors for its cradles' craft; null when the hull has no door or no cradle.
static func make(p_ship: CapitalShip) -> CarrierBayDoors:
	if p_ship.bay_doors.is_empty() or p_ship.pads == null:
		return null
	var made := CarrierBayDoors.new()
	made.name = NODE_NAME
	made.ship = p_ship
	return made


## Whether the doors stand open with `busy` craft launching or coming home, `quiet_s` after the last of them.
static func open_with(busy: int, quiet_s: float) -> bool:
	return busy > 0 or quiet_s < LINGER_S


## Whether it holds the doors open.
func is_open() -> bool:
	return _open


## How far the doors are open, 0 shut to 1 open (the first door's; they roll together).
func amount() -> float:
	for door: Variant in ship.bay_doors.values():
		return (door as BayDoorNode).amount
	return 0.0


## Lets go of every door at once: a carrier taken out of play comes back with them shut.
func reset() -> void:
	_quiet_s = INF
	_open = false


func _physics_process(delta: float) -> void:
	var dock: CarrierDock = ship.pads
	var busy: int = dock.busy_count() if dock != null and is_instance_valid(dock) and dock.has_power() else 0
	_quiet_s = 0.0 if busy > 0 else _quiet_s + delta
	var open: bool = open_with(busy, _quiet_s)
	if open == _open:
		return
	_open = open
	for bay: String in ship.bay_doors:
		ship.set_bay_door(bay, open, false, HOLDER)
