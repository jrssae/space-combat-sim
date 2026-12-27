class_name TrafficCenter
extends Node
## The traffic controls' one link to the native brains and the console: every physics tick it gathers the orders
## each control's ships fly (`TrafficControl`, an entry's `order`) and hands them to the brains in one call, and it owns the
## `atc` command and provider (`TrafficControlConsole`). It also tells the core of the gates themselves (`GateArms`), which each have a
## control, so every gate has a center. One per World (or per tree outside one), made on first use.

const NODE_NAME: StringName = &"TrafficCenter"
const PROVIDER: StringName = &"atc"
## After the controls (`TrafficControl.PRIORITY`), before the brains' launch.
const PRIORITY: int = -105

## Orders sent the last time, and how many times they were sent (readouts).
var orders: int = 0
var sends: int = 0
## The gates' arms as the core knows them.
var arms := GateArms.new()

var _host: Object = null


## The center the control `node` reports to, made on first use (under its World, else under the tree's root).
static func wake(node: Node) -> TrafficCenter:
	var at: Node = node
	while at != null and not (at is WorldFrame):
		at = at.get_parent()
	if at == null:
		if not node.is_inside_tree():
			return null
		at = node.get_tree().root
	var found := at.get_node_or_null(NodePath(NODE_NAME)) as TrafficCenter
	var pending: Variant = at.get_meta(NODE_NAME) if at.has_meta(NODE_NAME) else null
	if found == null and is_instance_valid(pending):  # made this frame, still on its way in
		found = pending as TrafficCenter
	if found == null:
		found = TrafficCenter.new()
		found.name = NODE_NAME
		at.set_meta(NODE_NAME, found)
		at.add_child.call_deferred(found)
	return found


## Every control in `tree`.
static func controls(tree: SceneTree) -> Array[TrafficControl]:
	var out: Array[TrafficControl] = []
	for node: Node in tree.get_nodes_in_group(TrafficControl.GROUP):
		if node is TrafficControl and node.is_inside_tree():
			out.append(node as TrafficControl)
	return out


func _ready() -> void:
	process_physics_priority = PRIORITY
	if get_parent().has_meta(NODE_NAME):
		get_parent().remove_meta(NODE_NAME)
	TrafficControlConsole.register(self)


func _exit_tree() -> void:
	DebugConsole.registry.unregister_owner(self)
	if _host != null and is_instance_valid(_host) and orders > 0:
		_host.set_lane_orders(PackedFloat64Array(), PackedInt64Array())


func _physics_process(_delta: float) -> void:
	var sim: SimCore = SimCore.for_tree(get_tree())
	arms.tell(get_tree(), sim.core if sim != null else null)
	var floats := PackedFloat64Array()
	var ids := PackedInt64Array()
	for control: TrafficControl in controls(get_tree()):
		for entry: Dictionary in control.departures():
			var order: PackedFloat64Array = entry.get("order", PackedFloat64Array())
			var body: Node = entry.get("body") as Node if is_instance_valid(entry.get("body")) else null
			if order.size() == LaneOrder.FLOATS and is_instance_valid(body):
				floats.append_array(order)
				ids.append(body.get_instance_id())
	if ids.is_empty() and orders == 0:
		return
	var host: Object = NativeBrains.host(get_tree())
	orders = ids.size()
	sends += 1
	_host = host
	if host != null:
		host.set_lane_orders(floats, ids)
