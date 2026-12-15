extends SceneTree
## Starts scripts/station_light_shots_node.gd. A `-s` script cannot name autoloads, so the work is in a node loaded after they exist.


func _initialize() -> void:
	var node: Node = (load("res://scripts/station_light_shots_node.gd") as GDScript).new() as Node
	root.add_child.call_deferred(node)
