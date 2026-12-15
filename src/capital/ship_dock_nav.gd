class_name ShipDockNav
extends RefCounted
## The places of a ship's dock the player targets and holds X on: its collars (`ShipDock.nav`) and its shuttle bay
## (`bay_nav`), each a `NavPoint` of kind `dock` that runs the dock's player action.


## Adds `dock`'s nav points as its children: `action(place)` starts the player's docking (-1: the nearest free collar, `bay`:
## the berth that takes the player's craft).
static func add_points(dock: ShipDock, action: Callable) -> void:
	var ports: ShipDockPorts = dock.ports
	var middle := Vector3.ZERO
	for i: int in ports.collar_count():
		middle += (ports.positions[i] + ports.outs[i] * 20.0) / float(ports.collar_count())
	if ports.collar_count() > 0:
		dock.nav = _point(dock, "DOCKING COLLARS", "Docking collars", middle, action.bind(-1))
	if ports.bay_count() > 0:
		dock.bay_nav = _point(dock, "SHUTTLE BAY", "Shuttle bay", ports.bay_mouth + ports.bay_out * 30.0,
				action.bind(ShipDockPorts.BAY))


# A place of the dock the player can target and hold X on.
static func _point(dock: ShipDock, title: String, class_text: String, at: Vector3, action: Callable) -> NavPoint:
	var ship: CapitalShip = dock.ship
	var act := TargetInteraction.new(NavPoint.KIND_DOCK, ShipDock.LABEL_DOCK, action, Callable(), float(dock.options["range_m"]))
	var point: NavPoint = NavPoint.make("%s %s" % [ship.targetable.display_name, title], act,
			CapitalData.broadcast_range_m(ship.capital_class))
	point.class_text = class_text
	point.home_id = StringName(ship.targetable.display_name)
	point.position = at
	dock.add_child(point)
	return point
