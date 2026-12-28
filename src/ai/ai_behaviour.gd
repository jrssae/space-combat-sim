class_name AiBehaviour
extends RefCounted
## One thing an `AiPilot` can do (architecture §16 D34), as the game names and reads it. The native brain scores and flies all
## nine (`native/src/brain_behaviours`); this object is the pilot's handle on one: its `id`, and in the subclasses what a
## think leaves for the game to read (a route's progress, a ram's commitment) and how the game sets it up (`attach`). A
## behaviour with nothing to read is a plain `AiBehaviour`.

## The behaviour's name, also its key in `AiProfile.weights` and its place in `AiPilot.TIE_ORDER`.
var id: StringName = &""


func _init(p_id: StringName = &"") -> void:
	id = p_id


## Back to the starting state (a ship acquired again).
func reset() -> void:
	pass
