extends SceneTree
## Runs the missile check's camera (scripts/missile_view_node.gd) on the main scene.


func _initialize() -> void:
	root.add_child.call_deferred((load("res://scripts/missile_view_node.gd") as GDScript).new())
