extends SceneTree
## Runs the sparkle check's camera (scripts/sparkle_probe_node.gd) on the main scene.


func _initialize() -> void:
	root.add_child.call_deferred((load("res://scripts/sparkle_probe_node.gd") as GDScript).new())
