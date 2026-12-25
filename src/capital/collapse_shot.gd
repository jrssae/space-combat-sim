class_name CollapseShot
extends RefCounted
## One ball of a battlecrab's jump point collapser, from its first glow to the collapse (`JumpCollapser` runs it).

## The ball grows before the ship; flies; sinks down the funnel it hit; goes out with nothing hit.
enum Stage { CHARGE, FLIGHT, SINK, FIZZLE }
const STAGE_NAMES: Array[String] = ["charging", "flying", "in the funnel", "going out"]

var ship: CapitalShip = null
var vortex: JumpVortex = null
var gate: Jumpgate = null  # the vortex is its
var opening: int = 0  # the vortex's, by number: a pooled one opens again elsewhere
var stage: Stage = Stage.CHARGE
## Seconds in the stage, and how long it lasts.
var stage_s: float = 0.0
var lasts_s: float = 0.0
var path: BallPath = null
var ball: CollapseBall = null


func _init(p_ship: CapitalShip, p_vortex: JumpVortex, charge_s: float) -> void:
	ship = p_ship
	vortex = p_vortex
	gate = p_vortex.frame_owner as Jumpgate
	opening = p_vortex.openings
	lasts_s = charge_s


func enter(next: Stage, seconds: float) -> void:
	stage = next
	stage_s = 0.0
	lasts_s = seconds


## How far through its stage it is, 0 to 1.
func share() -> float:
	return clampf(stage_s / maxf(lasts_s, 1.0e-3), 0.0, 1.0)


func left_s() -> float:
	return maxf(lasts_s - stage_s, 0.0)


## Whether the opening it was fired at still runs, collapsed or not.
func is_opening_there() -> bool:
	return is_instance_valid(vortex) and vortex.is_inside_tree() and vortex.is_active() and vortex.openings == opening


## Whether the ball can still hit that opening: it has not begun to close.
func can_hit() -> bool:
	return is_opening_there() and vortex.timing.phase(vortex.age_s) < VortexTiming.Phase.CLOSING and not vortex.timing.is_doomed()


func describe() -> String:
	return "%s: %s, %.1f s left" % [ship.targetable.display_name if is_instance_valid(ship) else "?", STAGE_NAMES[stage], left_s()]
