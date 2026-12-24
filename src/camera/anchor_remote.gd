class_name AnchorRemote
extends RemoteTransform3D
## Pushes the ship's cockpit anchor onto the cockpit camera, and says when the ship was teleported: whoever moves a ship resets
## its interpolation, which Godot tells every node under it.

signal teleported


func _notification(what: int) -> void:
	if what == NOTIFICATION_RESET_PHYSICS_INTERPOLATION:
		teleported.emit()
