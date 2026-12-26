class_name BehaviourAttack
extends AiBehaviour
## Gun runs (architecture §16 D34) as the last think in control left them: a standard run or a slashing pass (M3-T18). The
## native brain chooses the target and flies the run (`native/src/brain_behaviours/attack.rs`).

## Whether the current run is a slashing pass, whether the trigger is held, and the passes begun this life.
var uses_slash: bool = false
var firing: bool = false
var passes: int = 0


func _init() -> void:
	super(&"attack")


func reset() -> void:
	uses_slash = false
	firing = false
	passes = 0
