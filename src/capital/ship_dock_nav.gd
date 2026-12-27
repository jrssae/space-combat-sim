class_name ShipDockNav
extends RefCounted
## The places of a ship's dock the player targets and holds X on: its collars (`ShipDock.nav`) and its bay for visitors
## (`bay_nav`, called by the hull's `bay_name`), each a `NavPoint` of kind `dock` that runs the dock's player action. A dock that
## does not take every side shows them to a player it would take and to nobody else (`show_to`): hidden, a point cannot be selected.


## Adds `dock`'s nav points as its children: `action(place)` starts the player's docking (-1: the nearest free collar, `bay`:
## the berth that takes the player's craft).
static func add_points(dock: ShipDock, action: Callable) -> void:
	var ports: ShipDockPorts = dock.ports
	var middle := Vector3.ZERO
	for i: int in ports.collar_count():
		middle += (ports.positions[i] + ports.outs[i] * 20.0) / float(ports.collar_count())
	if ports.collar_count() > 0:
		dock.nav = _point(dock, "DOCKING COLLARS", "Docking collars", DockWires.COLLAR, middle, action.bind(-1))
	if ports.bay_count() > 0:
		var called: String = dock.options["bay_name"]
		dock.bay_nav = _point(dock, called.to_upper(), called, DockWires.key(dock.ship.spec.asset_id, ports.bay_name()), ports.bay_at,
				action.bind(ShipDockPorts.BAY))


# A place of the dock the player can target and hold X on.
static func _point(dock: ShipDock, title: String, class_text: String, wire: String, at: Vector3, action: Callable) -> NavPoint:
	var ship: CapitalShip = dock.ship
	var act := TargetInteraction.new(NavPoint.KIND_DOCK, ShipDock.LABEL_DOCK, action, Callable(), float(dock.options["range_m"]))
	var point: NavPoint = NavPoint.make("%s %s" % [ship.targetable.display_name, title], act,
			CapitalData.broadcast_range_m(ship.capital_class))
	point.class_text = class_text
	point.wire = wire
	point.home_id = StringName(ship.targetable.display_name)
	point.position = at
	point.visible = String(dock.options["accepts"]) == ShipDockRules.ACCEPTS_ANY  # hidden until it knows the player's side
	dock.add_child(point)
	return point


## Shows `dock`'s nav points to a player flying for `faction`, or hides them when the dock would refuse that side.
static func show_to(dock: ShipDock, faction: StringName) -> void:
	for point: NavPoint in [dock.nav, dock.bay_nav]:
		if point != null and is_instance_valid(point):
			point.visible = dock.accepts(faction)
