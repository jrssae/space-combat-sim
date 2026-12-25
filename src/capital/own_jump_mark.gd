class_name OwnJumpMark
extends RefCounted
## The player's own jump point as a place to target (`OwnJumpPoint`): selected as it opens, so the HUD leads to it on the way in,
## and still there to pick once the pilot has called the way in off. Holding X on it then flies the ship in, as at a jumpgate.

const TITLE: String = "JUMP POINT"
const KIND: StringName = &"jump"


## Marks `point` for as long as it is in the pilot's hands: `go` flies the ship in, `offered` says when a hold of X may.
static func put_on(point: JumpVortex, go: Callable, offered: Callable) -> NavPoint:
	var mark: NavPoint = NavPoint.make(TITLE, TargetInteraction.new(KIND, GateJumpPrompt.LABEL, go, offered, point.hold_range_m), point.hold_range_m)
	mark.class_text = "Your jump point"
	point.add_child(mark)
	return mark


## The mark is what `ship`'s pilot has selected from now on.
static func select(mark: NavPoint, ship: Ship) -> void:
	ship.targeting.select_id(mark.targetable.get_instance_id())
