class_name VortexFit
extends RefCounted
## The size and place of a jump vortex (M6-T19): its mouth's semi-axes, how deep the funnel goes behind the mouth, and where the
## mouth lies along its opener's axis. Pure.
##
## At a jumpgate (from its markers): the four arms run parallel to the vortex's axis at its top, bottom and sides, the side arms
## further out; the mouth lies at their front ends, an ellipse wider than tall whose rim comes within a metre of the arms, and
## the funnel runs back to their back ends (as deep as an arm is long). At a ship-made point: round (no arms shape it), sized
## for the ship that comes through (`for_ship`), and widened when more ships of the same group
## come out of it (`widen_for`).

## A ship-made point: the mouth is `POINT_WIDTH` times as wide as the larger of the ship's width and height, never narrower than
## `MIN_POINT_RADIUS_M` allows. A widest mouth, if it needs one, goes beside that minimum in `for_ship`. The funnel is `POINT_DEPTH_RATIO` mouth radii deep, about a gate's 1 200 m to 754 m, and at
## least as deep as the ship is long: in a shallower one the bow would be out of its base before the stern is in.
const POINT_WIDTH: float = 4.0
const MIN_POINT_RADIUS_M: float = 60.0
const POINT_DEPTH_RATIO: float = 1.6
## Where a gate's markers are missing: the generator's 1 200 m arms 800 m from the axis (the sides 1 240 m).
const FALLBACK_RIM_M: float = 753.9
const FALLBACK_HALF_WIDTH_M: float = 1198.0
const FALLBACK_ARM_M: float = 1200.0

## The rim's half height, metres: the radius of a round mouth, and of the largest circle inside an elliptical one.
var mouth_radius_m: float = 0.0
## The rim's half width, metres (the mouth's local x); the same as the radius for a round mouth.
var mouth_half_width_m: float = 0.0
## From the mouth to the funnel's narrow end, metres.
var depth_m: float = 0.0
## Where the mouth lies along the opener's axis, metres (gate-local z; 0 for a ship-made point).
var mouth_z_m: float = 0.0


func _init(p_mouth_radius_m: float = MIN_POINT_RADIUS_M, p_depth_m: float = MIN_POINT_RADIUS_M * POINT_DEPTH_RATIO,
		p_mouth_z_m: float = 0.0, p_half_width_m: float = 0.0) -> void:
	mouth_radius_m = maxf(p_mouth_radius_m, 1.0)
	mouth_half_width_m = p_half_width_m if p_half_width_m > 0.0 else mouth_radius_m
	depth_m = maxf(p_depth_m, 1.0)
	mouth_z_m = p_mouth_z_m


## A gate's vortex from its `hardpoints.json`: the `vortex` marker's semi-axes (across, up; the generator measures them off the
## arms), depth and centre, else its radius for a round mouth, the arm length for the depth and the arms' front ends for the mouth.
static func for_gate(hardpoints: Dictionary) -> VortexFit:
	var v: Dictionary = hardpoints.get("vortex", {}) if hardpoints.get("vortex") is Dictionary else {}
	var marked: bool = v.has("radius_m") or v.has("semi_axes_m")
	var rim: float = float(v.get("radius_m", FALLBACK_RIM_M))
	var half_width: float = rim if marked else FALLBACK_HALF_WIDTH_M
	var axes: Variant = v.get("semi_axes_m")
	if axes is Array and (axes as Array).size() == 2:
		half_width = float(axes[0])
		rim = float(axes[1])
	var depth: float = float(v.get("depth_m", hardpoints.get("arm_length_m", FALLBACK_ARM_M)))
	var mouth: float = 0.0
	var centre: Variant = v.get("center")
	if centre is Array and (centre as Array).size() == 3:
		mouth = float(centre[2])
	return VortexFit.new(rim, depth, mouth, half_width)


## A ship-made point for a ship `widest_m` across (the larger of its width and height) and `length_m` long.
static func for_ship(widest_m: float, length_m: float = 0.0) -> VortexFit:
	var r: float = maxf(0.5 * POINT_WIDTH * widest_m, MIN_POINT_RADIUS_M)
	return VortexFit.new(r, maxf(r * POINT_DEPTH_RATIO, length_m))


## Takes `other`'s size and place (a pooled point keeps its own fit).
func take(other: VortexFit) -> void:
	mouth_radius_m = other.mouth_radius_m
	mouth_half_width_m = other.mouth_half_width_m
	depth_m = other.depth_m
	mouth_z_m = other.mouth_z_m


## The mouth's half width and half height, metres.
func semi_axes() -> Vector2:
	return Vector2(mouth_half_width_m, mouth_radius_m)


## The mouth's width over its height: 1 for a round one.
func aspect() -> float:
	return mouth_half_width_m / mouth_radius_m


## Whether a point `lateral` off the axis (the mouth's local x and y, metres) lies inside the rim grown by `margin` (a share).
func contains(lateral: Vector2, margin: float = 1.0) -> bool:
	return (lateral / (semi_axes() * margin)).length_squared() <= 1.0


## The mouth wide enough for another ship of the group, `lateral_m` off the axis, with as much room to the rim as its hull is wide: the
## opener's own width is what makes the mouth large.
func widen_for(lateral_m: float, widest_m: float) -> void:
	var need: float = lateral_m + maxf(widest_m, MIN_POINT_RADIUS_M)
	if need > mouth_radius_m:
		mouth_half_width_m *= need / mouth_radius_m
		mouth_radius_m = need
		depth_m = maxf(depth_m, need * POINT_DEPTH_RATIO)
