class_name CarrierBayDoors
extends Node
## The bay doors of a carrier whose own craft ride cradles outside its hull (the raiders' strike carrier): every door is open
## while the carrier has craft launching or coming home, and shuts a while after the last of them is away or docked. The doors
## roll on the physics tick (`BayDoorNode`), so on the sim's clock at any sim speed.

## Seconds after its last craft is away or docked that the doors start to shut.
const LINGER_S: float = 6.0

var doors: Array[BayDoorNode] = []
var dock: CarrierDock = null
var _quiet_s: float = INF  # since it last had a craft launching or coming home
var _open: bool = false


## The doors in `hardpoints`, shut, drawn under `hull` and opened for `p_dock`'s craft; null when the hull has no door.
static func make(hull: Node3D, hardpoints: Dictionary, p_dock: CarrierDock) -> CarrierBayDoors:
	var found: Array[Dictionary] = BayDoors.doors_of(hardpoints)
	if found.is_empty():
		return null
	var made := CarrierBayDoors.new()
	made.name = "BayDoors"
	made.dock = p_dock
	for door: Dictionary in found:
		var bay: String = BayDoors.bay_of(str(door.get("name", "")))
		var node: BayDoorNode = BayDoorNode.create(door, BayDoors.door_light_of(hardpoints, bay), BayDoors.is_steady(BayDoors.light_of(hardpoints, bay)),
				BayGlow.of(hardpoints, bay))
		made.doors.append(node)
		hull.add_child(node)
		if node.glow != null:
			hull.add_child(node.glow)
	return made


## Whether the doors stand open with `busy` craft launching or coming home, `quiet_s` after the last of them.
static func open_with(busy: int, quiet_s: float) -> bool:
	return busy > 0 or quiet_s < LINGER_S


## Whether the doors are open or opening.
func is_open() -> bool:
	return _open


## How far the doors are open, 0 shut to 1 open (the first door's; they roll together).
func amount() -> float:
	return doors[0].amount if not doors.is_empty() else 0.0


## Shuts every door at once: a carrier taken out of play comes back with them shut.
func reset() -> void:
	_quiet_s = INF
	_open = false
	for door: BayDoorNode in doors:
		door.snap(false)


func _physics_process(delta: float) -> void:
	var busy: int = dock.busy_count() if dock != null and is_instance_valid(dock) and dock.has_power() else 0
	_quiet_s = 0.0 if busy > 0 else _quiet_s + delta
	var open: bool = open_with(busy, _quiet_s)
	if open == _open:
		return
	_open = open
	for door: BayDoorNode in doors:
		door.set_open(open)
