extends SceneTree
## Runs the broken-pixel check (scripts/pixel_probe_node.gd) on the main scene.


func _initialize() -> void:
	root.add_child.call_deferred((load("res://scripts/pixel_probe_node.gd") as GDScript).new())
