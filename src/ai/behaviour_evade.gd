class_name BehaviourEvade
extends AiBehaviour
## Getting out of the line of fire (architecture §16 D34) as the last think in control left it. The native brain finds the
## threat and flies the jinks (`native/src/brain_behaviours/evade.rs`).

## How many jinks so far this evasion, and the seconds left of the current one.
var jinks: int = 0
var jink_left_s: float = 0.0
## A hit reaction keeps the evasion in control until `jinks` reaches this (0: no hold).
var lock_until_jinks: int = 0


func _init() -> void:
	super(&"evade")


func reset() -> void:
	jinks = 0
	jink_left_s = 0.0
	lock_until_jinks = 0


## Whether a hit reaction still holds control here.
func locked() -> bool:
	return jinks < lock_until_jinks
