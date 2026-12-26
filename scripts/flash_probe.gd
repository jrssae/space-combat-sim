extends SceneTree
## Runs the flash check's flight (scripts/flash_probe_node.gd) on the main scene.


func _initialize() -> void:
	root.add_child.call_deferred((load("res://scripts/flash_probe_node.gd") as GDScript).new())
