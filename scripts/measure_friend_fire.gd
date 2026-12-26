extends SceneTree
## Starts one of the friendly-fire measurements: scripts/measure_carrier_guns_node.gd or scripts/measure_fleet_guns_node.gd. A
## `-s` script cannot name autoloads, so the work is in a node loaded after they exist.
##
## <godot> --headless --audio-driver Dummy --path . -s res://scripts/measure_friend_fire.gd -- carrier|fleet [only=<fight>:<seed>]


func _initialize() -> void:
	var which: String = "fleet" if OS.get_cmdline_user_args().has("fleet") else "carrier"
	var node: Node = (load("res://scripts/measure_%s_guns_node.gd" % which) as GDScript).new() as Node
	root.add_child.call_deferred(node)
