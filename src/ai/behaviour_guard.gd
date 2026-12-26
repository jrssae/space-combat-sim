class_name BehaviourGuard
extends AiBehaviour
## Hold a post (architecture §16 D34, M3-T10): a fixed point (`AiContext.guard_post`) or a ship's slot (`guard_name` plus
## `guard_offset` in its body frame). While a pilot guards, it attacks only hostiles inside `guard_radius_m` of the post or
## attacking the guarded ship, and flies back to the post otherwise (`native/src/brain_behaviours/guard.rs`). Only pilots
## given a post have this behaviour.

const DEFAULT_RADIUS_M: float = 1500.0


func _init() -> void:
	super(&"guard")


## Gives `pilot` a fixed post or a ship to guard, `radius_m` round it, and adds this behaviour once.
static func attach(pilot: AiPilot, post: UniversePos, ship_name: String = "", offset: Vector3 = Vector3.ZERO,
		radius_m: float = DEFAULT_RADIUS_M) -> BehaviourGuard:
	pilot.context.guard_post = post
	pilot.context.guard_name = ship_name
	pilot.context.guard_offset = offset
	pilot.context.guard_radius_m = radius_m
	var b := pilot.behaviour(&"guard") as BehaviourGuard
	if b == null:
		b = BehaviourGuard.new()
		pilot.add_behaviour(b)
	return b
